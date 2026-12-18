import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Ui

// keyd's state from `keyd listen` ("/layout", "+layer", "-layer"; the current state on connect):
// ⇪ when caps is on, QW when the qwerty layer undoes Colemak, the active non-modifier layer, "keyd off" when it isn't running.
BarWidget {
  id: root
  moduleName: "wmertens.keyd"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool on: false
  property var layers: ({})
  // layers that are modifiers (shown by the apps themselves) or shown as their own flag
  readonly property var quiet: /^(shift|control|alt|meta|altgr|caps|qwerty)$|control|alt|meta/

  readonly property string activeLayer: Object.keys(layers).filter(function(l) { return !quiet.test(l) }).join(" ")
  readonly property string label: !on ? strings.t("off")
    : [layers.caps ? "⇪" : "", layers.qwerty ? "QW" : "", activeLayer].filter(function(s) { return s }).join(" ") || "󰌌"

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: listen
    // sg: the keyd group without logging out and back in after it was added
    command: ["sg", "keyd", "-c", "keyd listen"]
    running: true
    stdout: SplitParser {
      onRead: function(line) {
        root.on = true
        var l = root.layers
        if (line[0] === "+") l[line.slice(1)] = true
        else if (line[0] === "-") delete l[line.slice(1)]
        else return
        root.layers = Object.assign({}, l)
      }
    }
    // keyd prints nothing on connect until a key was pressed since it started; still running after 300ms = connected
    onStarted: connected.start()
    onExited: { connected.stop(); root.on = false; root.layers = {}; retry.start() }
  }
  Timer { id: connected; interval: 300; onTriggered: root.on = true }
  // ponytail: polls every 2s while keyd is off; a socket watch if that ever matters
  Timer { id: retry; interval: 2000; onTriggered: listen.running = true }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.label
    active: !root.on
    tooltipText: strings.t("tooltip").arg(root.on ? strings.t("state.on").arg(root.layers.qwerty ? "qwerty" : "Colemak") : strings.t("state.off"))
    onPressed: function(mouseButton) { root.bar.run("keyd-toggle") }
  }
}
