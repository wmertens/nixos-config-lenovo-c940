import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// One fetch and one "acknowledged" state for the widgets of every screen, and the alert: from 2 minutes before an
// online meeting until it is joined, dismissed or over, every screen blinks.
Item {
  id: root

  readonly property int alertBefore: 2 * 60000
  readonly property int refreshEvery: 5 * 60000

  property var events: []
  property var failed: []
  property bool configured: true
  property bool broken: false
  // ponytail: in memory, so a shell restart during a meeting alerts for it once more
  property var acknowledged: ({})
  property double now: Date.now()
  property double fetchedAt: 0

  readonly property var next: events.find(function(e) { return e.start > now && e.start - now < 86400000 }) || null
  readonly property var due: events.find(function(e) {
    return e.url && e.start - now <= alertBefore && e.end > now && !acknowledged[e.id]
  }) || null

  function acknowledge(event) {
    var a = Object.assign({}, acknowledged)
    a[event.id] = true
    acknowledged = a
  }
  function join(event) {
    acknowledge(event)
    if (event.url) Quickshell.execDetached(["next-meeting", "join", event.url, event.account])
  }
  function refresh() { fetchedAt = Date.now(); fetcher.running = true }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: fetcher
    command: ["next-meeting"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var r = JSON.parse(text)
          root.events = r.events
          root.failed = r.failed
          root.configured = r.configured
          root.broken = false
        } catch (e) { root.broken = true }
      }
    }
  }

  // wall clock rather than a 5 minute timer, so it refreshes right after a suspend
  Timer {
    interval: root.due ? 500 : 5000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      root.now = Date.now()
      if (Math.abs(root.now - root.fetchedAt) > root.refreshEvery) root.refresh()
    }
  }

  // omarchy-shell next-meeting test: what the alert looks like
  IpcHandler {
    target: "next-meeting"
    function test(): void {
      var t = Date.now()
      root.events = [{ id: "test" + t, title: "Test meeting", start: t + 65000, end: t + 180000, url: "https://meet.google.com/", account: "" }].concat(root.events)
      root.now = t
    }
    function dismiss(): void { if (root.due) root.acknowledge(root.due) }
    function refresh(): void { root.refresh() }
  }

  Variants {
    model: root.due ? Quickshell.screens : []

    PanelWindow {
      id: panel
      required property var modelData
      readonly property bool lit: Math.floor(root.now / 500) % 2 === 0
      readonly property int seconds: root.due ? Math.round((root.due.start - root.now) / 1000) : 0

      function clock(s) { return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }

      screen: modelData
      anchors { top: true; bottom: true; left: true; right: true }
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "wmertens-next-meeting"
      WlrLayershell.layer: WlrLayer.Overlay
      // no keyboard focus: typing on must not join or dismiss. Only the card takes clicks.
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      mask: Region { item: card }

      Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Commons.Color.urgent, panel.lit ? 0.25 : 0)
        border.color: Commons.Color.urgent
        border.width: panel.lit ? Style.space(24) : 0
      }

      Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width * 0.8, column.implicitWidth + Style.space(120))
        height: column.implicitHeight + Style.space(80)
        radius: Style.space(16)
        color: panel.lit ? Commons.Color.urgent : Commons.Color.background
        border.color: Commons.Color.urgent
        border.width: Style.space(6)
        readonly property color ink: panel.lit ? Commons.Color.background : Commons.Color.urgent

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: if (root.due) root.join(root.due)
        }

        Column {
          id: column
          anchors.centerIn: parent
          spacing: Style.space(20)

          component Line: Text {
            textFormat: Text.PlainText
            anchors.horizontalCenter: parent.horizontalCenter
            horizontalAlignment: Text.AlignHCenter
            color: card.ink
            font.family: Style.font.family
            font.bold: true
          }

          Line {
            width: Math.min(implicitWidth, panel.width * 0.7)
            elide: Text.ElideRight
            font.pixelSize: Style.space(48)
            text: root.due ? root.due.title || strings.t("untitled") : ""
          }
          Line {
            font.pixelSize: Style.space(36)
            text: panel.seconds > 0 ? strings.t("alert.in").arg(panel.clock(panel.seconds))
              : strings.t("alert.started").arg(panel.clock(-panel.seconds))
          }
          Line {
            font.pixelSize: Style.space(64)
            text: "󰕧 " + strings.t("alert.join")
          }
          Line {
            font.pixelSize: Style.space(18)
            font.underline: true
            text: strings.t("alert.dismiss")
            MouseArea {
              anchors { fill: parent; margins: -Style.space(12) }
              cursorShape: Qt.PointingHandCursor
              onClicked: if (root.due) root.acknowledge(root.due)
            }
          }
        }
      }
    }
  }
}
