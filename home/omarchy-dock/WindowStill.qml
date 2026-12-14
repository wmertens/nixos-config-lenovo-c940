import QtQuick
import Quickshell.Wayland

// wmertens: a still of a window. Capturing a window that has just been
// minimized fails, and a failed capture stays failed, so a fresh one is
// started until one takes. refresh() captures anew.
Item {
  id: root

  property var toplevel: null
  property int retries: 15
  property int attempt: 0
  property var current: null

  readonly property bool hasContent: !!current && current.hasContent
  readonly property size sourceSize: current ? current.sourceSize : Qt.size(0, 0)

  // A working capture refreshes in place, so the old still stays until the new one is in.
  function refresh() {
    if (hasContent) current.captureFrame()
    else attempt++
  }

  Repeater {
    model: root.toplevel ? [root.attempt] : []
    onItemAdded: function(index, item) { root.current = item }

    ScreencopyView {
      anchors.fill: parent
      captureSource: root.toplevel
      live: false
      paintCursor: false
    }
  }

  Timer {
    interval: 80
    repeat: true
    running: !!root.toplevel && !root.hasContent && root.attempt < root.retries
    onTriggered: root.attempt++
  }
}
