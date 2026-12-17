import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.services
import qs.Commons
import "DockModel.js" as DockModel

// An app dock: pinned apps, running apps, and a grid of every app. A floating
// workspace has no tiles to hand the apps out, so the dock is a place to find
// them there. Tiled workspaces get it too, unless turned off. It stays out
// on an empty workspace and hides once there is a window, and it is where
// minimized windows wait.
Item {
  id: root

  property var shell: null
  property var manifest: null

  // wmertens: the shell hands its app library only to menu plugins, so this
  // service clone keeps its own, or pinned apps and the app grid cannot launch.
  readonly property var appLibrary: shell && shell.appLibrary ? shell.appLibrary : ownAppLibrary
  AppLibrary { id: ownAppLibrary }
  readonly property var dockConfig: shell && shell.shellConfig && shell.shellConfig.dock ? shell.shellConfig.dock : fileDockConfig
  // wmertens: a third-party plugin's shell carries no shellConfig (only the
  // bar's and idle's), so this clone reads the dock section of shell.json itself.
  property var fileDockConfig: ({})
  FileView {
    id: shellJson
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/shell.json"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      try {
        var config = JSON.parse(text())
        root.fileDockConfig = config && config.dock && typeof config.dock === "object" ? config.dock : ({})
      } catch (e) {
        console.warn("wmertens.dock: cannot parse shell.json: " + e)
      }
    }
  }
  readonly property var defaultDockConfig: shell && shell.defaultsConfig && shell.defaultsConfig.dock ? shell.defaultsConfig.dock : ({})
  readonly property string position: DockModel.normalizePosition(dockConfig.position)
  readonly property bool vertical: DockModel.isVertical(position)
  readonly property string visibility: DockModel.normalizeVisibility(dockConfig.visibility, dockConfig.autohide)
  // Auto unless set to glassy or none, or turned on or off as the
  // backdrop it used to be.
  readonly property string background: dockConfig.background || (dockConfig.backdrop === false ? "none" : dockConfig.backdrop === true ? "glassy" : "auto")
  // Hyprland blurs behind the dock only while its toggle follows a dock that is
  // turned on and may show its shelf, so whatever wrote shell.json, the shell
  // brings it along, from its first start onwards.
  readonly property bool blurred: background !== "none" && visibility !== "off"
  onBlurredChanged: Util.execDetached("omarchy-dock sync-glass")

  // A dock being dragged by its apps button: the screen it is on, the edge it
  // would land on, and its size, for the outline that previews the move.
  property var moveScreen: null
  property string moveEdge: ""
  property real moveLength: 0
  property real moveThickness: 0

  // The dock's order for the session, as desktop ids, set when the user moves
  // an app: a drag moves it, and keeping it in the dock puts it at the end. An
  // app the order does not know yet goes at the end. Pins are saved in this
  // order.
  property var order: []

  // A reorder shows at once rather than when the saved config comes back.
  // Pins saved from outside the dock in another order, such as a reset to the
  // defaults, take over from the session's order.
  property var pendingPins: null
  onDockConfigChanged: {
    if (!pendingPins && !DockModel.orderKeepsPins(order, DockModel.pinnedIds(dockConfig, defaultDockConfig))) order = []
    pendingPins = null
  }

  // Entries that can claim a terminal app's window: those run in a terminal,
  // and those that hand the terminal an app id of their own.
  readonly property var terminalEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (entry.runInTerminal || String(entry.execString || "").indexOf("--app-id=") >= 0)
        out.push({ id: entry.id, execString: entry.execString, command: entry.command, runInTerminal: entry.runInTerminal })
    }
    return out
  }

  // Entries that name a web app's window, which can claim that app's other
  // windows.
  readonly property var webAppEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (String(entry.startupClass || "").indexOf("chrome-") === 0)
        out.push({ id: entry.id, startupClass: entry.startupClass })
    }
    return out
  }

  function entryForAppId(appId) {
    var entry = DesktopEntries.heuristicLookup(appId)
    if (entry) return entry
    var id = DockModel.claimingEntryId(appId, root.terminalEntries) || DockModel.webAppEntryId(appId, root.webAppEntries)
    return id ? DesktopEntries.byId(id) : null
  }

  // A pinned app that is not installed has nothing to launch, so it is left
  // out until it is. Windows are matched to the desktop entry that claims them.
  readonly property var items: {
    var appsRevision = DesktopEntries.applications.values.length
    var pinned = (root.pendingPins || DockModel.pinnedIds(dockConfig, defaultDockConfig)).filter(function(id) {
      return !!DesktopEntries.byId(id)
    })

    var windows = []
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i].wayland
      if (!toplevel || !toplevel.appId) continue
      var workspace = toplevels[i].workspace
      var minimized = !!workspace && DockModel.isMinimizedWorkspace(workspace.name)
      // A dialog belongs to its parent's window and has no place of its own,
      // unless it is minimized: the dock is then the only way back to it.
      if (toplevel.parent && !minimized) continue
      var entry = root.entryForAppId(toplevel.appId)
      windows.push({
        key: entry ? DockModel.standInKey(entry.id, entry.categories, pinned) : toplevel.appId,
        hasEntry: !!entry && !entry.noDisplay,
        workspaceId: workspace ? workspace.id : -1,
        minimized: minimized,
        address: toplevels[i].address,
        toplevel: toplevel
      })
    }

    return DockModel.orderItems(DockModel.buildItems(pinned, windows), root.order)
  }

  readonly property var itemsByKey: {
    var byKey = {}
    for (var i = 0; i < root.items.length; i++) byKey[root.items[i].key] = root.items[i]
    return byKey
  }

  function itemFor(key) {
    return root.itemsByKey[key] || null
  }

  // The dock's slots follow this model rather than the items list itself, so
  // a slot survives a window opening or closing instead of being rebuilt
  // under the pointer, and a reorder moves slots rather than replacing them.
  property alias itemModel: itemModel

  ListModel { id: itemModel }

  onItemsChanged: syncItemModel()

  function shownKeys() {
    return root.items.map(function(item) { return item.key })
  }

  function syncItemModel() {
    var keys = root.items.map(function(item) { return item.key })
    for (var i = 0; i < keys.length; i++) {
      if (i < itemModel.count && itemModel.get(i).key === keys[i]) continue
      var found = -1
      for (var j = i + 1; j < itemModel.count; j++) {
        if (itemModel.get(j).key === keys[i]) { found = j; break }
      }
      if (found >= 0) itemModel.move(found, i, 1)
      else itemModel.insert(i, { key: keys[i] })
    }
    if (itemModel.count > keys.length) itemModel.remove(keys.length, itemModel.count - keys.length)
    root.settleLaunches()
  }

  // An app launched from the dock pulses its dot until a new window of it
  // shows up, a bar panel opens, or ten seconds pass.
  property var launches: ({})
  readonly property int launchTimeout: 10000

  function isLaunching(key) {
    return root.launches[key] !== undefined
  }

  function settleLaunches() {
    var next = {}
    var changed = false
    var now = Date.now()
    for (var key in root.launches) {
      var launch = root.launches[key]
      var item = root.itemsByKey[key]
      var windows = item ? item.windows.length : 0
      if (windows > launch.windows || now - launch.at > root.launchTimeout) changed = true
      else next[key] = launch
    }
    if (changed) root.launches = next
  }

  Timer {
    interval: 1000
    repeat: true
    running: Object.keys(root.launches).length > 0
    onTriggered: root.settleLaunches()
  }

  Connections {
    target: root.shell ? root.shell.bar : null
    ignoreUnknownSignals: true
    function onActivePopoutChanged() {
      if (root.shell.bar.activePopout && Object.keys(root.launches).length > 0) root.launches = ({})
    }
  }

  function entryFor(item) {
    return item ? DesktopEntries.byId(item.key) : null
  }

  // wmertens: minimized windows get a tile of their own after the apps, as on
  // macOS. The repeater follows a string so it is only rebuilt (and the
  // previews recaptured) when the set of minimized windows really changes.
  readonly property string minimizedKey: {
    var out = []
    for (var i = 0; i < root.items.length; i++) {
      var windows = root.items[i].windows
      for (var j = 0; j < windows.length; j++) if (windows[j].minimized) out.push(String(windows[j].address))
    }
    return out.join(",")
  }
  readonly property var minimizedAddresses: minimizedKey ? minimizedKey.split(",") : []

  // Newest last, as on macOS: the order windows were minimized in, as far as
  // this shell has seen it. The tiles follow it, and restoreLast takes the end.
  property var minimizeOrder: []
  readonly property string tilesKey: {
    var order = root.minimizeOrder
    return root.minimizedAddresses.slice().sort(function(a, b) {
      var ia = order.indexOf(a), ib = order.indexOf(b)
      return (ia < 0 ? -1 : ia) - (ib < 0 ? -1 : ib)
    }).join(",")
  }
  readonly property var minimizedTiles: tilesKey ? tilesKey.split(",") : []

  onMinimizedKeyChanged: {
    // From the key itself: minimizedAddresses may not have caught up yet.
    var now = root.minimizedKey ? root.minimizedKey.split(",") : []
    var order = root.minimizeOrder.filter(function(a) { return now.indexOf(a) >= 0 })
    var added = now.filter(function(a) { return order.indexOf(a) < 0 })
    root.minimizeOrder = order.concat(added)
    // Windows minimized before the shell started have no cached place, so
    // flyToDock leaves them be.
    // Not Qt.callLater: that waited for the next change. A tile not made yet is retried.
    for (var i = 0; i < added.length; i++) root.flyToDock(added[i])
  }

  function restoreLast() {
    var order = root.minimizeOrder
    for (var i = order.length - 1; i >= 0; i--) {
      var found = root.minimizedWindow(order[i])
      if (found) {
        root.bringForward(found.window)
        return
      }
    }
  }

  // wmertens: where each window last was on a regular workspace, in global
  // layout coordinates, so a minimized one can fly from there and back.
  // ponytail: polls once a second besides the window events, since dragging a
  // floating window emits none; per-move tracking if that ever lags visibly.
  property var windowRects: ({})

  function cacheRects() {
    // Kept for windows that still exist; minimized ones keep their last place.
    var next = {}
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var address = String(toplevels[i].address)
      var ipc = toplevels[i].lastIpcObject
      if (ipc && ipc.at && ipc.size && ipc.workspace && ipc.workspace.id >= 1)
        next[address] = { x: ipc.at[0], y: ipc.at[1], width: ipc.size[0], height: ipc.size[1] }
      else if (root.windowRects[address])
        next[address] = root.windowRects[address]
    }
    root.windowRects = next
  }

  Timer {
    id: rectPoll
    interval: 1000
    repeat: true
    running: Hyprland.toplevels.values.length > 0
    onTriggered: {
      Hyprland.refreshToplevels()
      rectCache.restart()
    }
  }

  Timer {
    id: rectCache
    interval: 100
    onTriggered: root.cacheRects()
  }

  function screenAt(x, y) {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) {
      var s = screens[i]
      if (x >= s.x && x < s.x + s.width && y >= s.y && y < s.y + s.height) return s
    }
    return screens.length ? screens[0] : null
  }

  // wmertens: docking and undocking fly a still of the window between where it
  // is on screen and its tile. flight: { toplevel, screen, from, to, land }, with
  // the rects local to the screen.
  property var flight: null
  // Kept apart from flight, so updating them leaves the still in place.
  property var flightTo: null
  property string flightPending: ""

  // A window can show up as newly minimized more than once while Hyprland's
  // lists settle; it flies once.
  property var flownAt: ({})

  function flyToDock(address, tries) {
    tries = tries || 0
    var found = root.minimizedWindow(address)
    var rect = root.windowRects[address]
    if (!found || !rect || Style.reduceMotion) return
    if (tries === 0) {
      if (Date.now() - (root.flownAt[address] || 0) < 1500) return
      root.flownAt[address] = Date.now()
    }
    // Minimized through the dock: its still is already up, waiting for the tile.
    var waiting = root.flight && root.flight.toplevel === found.window.toplevel
    // Already headed for where its tile was going to be.
    if (waiting && root.flightTo) return
    var screen = waiting ? root.flight.screen : root.screenAt(rect.x + rect.width / 2, rect.y + rect.height / 2)
    var dock = screen ? root.dockOn(screen) : null
    var tile = dock ? dock.tileRect(address) : null
    // The tile is made a moment after the window is seen minimized.
    if (!tile) {
      if (tries < 10) {
        flyRetry.address = address
        flyRetry.tries = tries + 1
        flyRetry.restart()
      }
      return
    }
    var to = root.fitInto(rect, tile)
    dock.holdOpenBriefly()
    if (waiting) {
      root.flightTo = to
      return
    }
    root.landFlight()
    root.flightTo = to
    root.flight = {
      toplevel: found.window.toplevel, screen: screen, land: null,
      from: { x: rect.x - screen.x, y: rect.y - screen.y, width: rect.width, height: rect.height }
    }
  }

  // The tile shows the window aspect-fitted into a square; so does the flight.
  function fitInto(shape, box) {
    var k = Math.min(box.width / shape.width, box.height / shape.height)
    var w = shape.width * k, h = shape.height * k
    return { x: box.x + (box.width - w) / 2, y: box.y + (box.height - h) / 2, width: w, height: h }
  }

  Timer {
    id: flyRetry
    property string address
    property int tries
    interval: 30
    onTriggered: root.flyToDock(address, tries)
  }

  function landFlight() {
    var done = root.flight
    if (!done) return
    var pending = root.flightPending
    root.flight = null
    root.flightTo = null
    root.flightPending = ""
    if (pending) root.runMinimize(pending)
    if (done.land) done.land()
  }

  // wmertens: minimizing through the dock (every minimize, via the wrapper in home/default.nix) takes the
  // still while the window is still on screen, then minimizes it; the still
  // waits over the window's place until its tile is there. A capture of a
  // window that has just been minimized only comes a quarter second late.
  function minimizeWindow(address, rect) {
    address = String(address || "").replace(/^0x/, "")
    var toplevel = null
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++)
      if (String(toplevels[i].address) === address) toplevel = toplevels[i].wayland
    var screen = rect ? root.screenAt(rect.x + rect.width / 2, rect.y + rect.height / 2) : null
    if (!toplevel || !screen || Style.reduceMotion || root.visibility === "off") {
      root.runMinimize(address)
      return
    }
    var rects = Object.assign({}, root.windowRects)
    rects[address] = rect
    root.windowRects = rects
    // This flight is the one: the minimize seen a moment later must not start another.
    root.flownAt[address] = Date.now()
    root.landFlight()
    // Where its tile will be, so it can fly the moment the window goes.
    var dock = root.dockOn(screen)
    var tile = dock ? dock.nextTileRect() : null
    if (dock) dock.holdOpenBriefly()
    root.flightTo = tile ? root.fitInto(rect, tile) : null
    root.flightPending = address
    root.flight = {
      toplevel: toplevel, screen: screen, land: null,
      from: { x: rect.x - screen.x, y: rect.y - screen.y, width: rect.width, height: rect.height }
    }
  }

  // Omarchy's own script by path: the name on PATH is the wrapper that calls back here.
  // Without animating: Hyprland would first grow it to fill the hidden workspace.
  function runMinimize(address) {
    Hyprland.dispatch("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"1\", window = \"address:0x" + address + "\" })")
    root.scheduleNoAnimUnset("0x" + address)
    Util.execArgv([Quickshell.env("OMARCHY_PATH") + "/bin/omarchy-hyprland-window-minimize", "0x" + address])
  }

  LazyLoader {
    active: !!root.flight

    PanelWindow {
      screen: root.flight ? root.flight.screen : null
      color: "transparent"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "wmertens-dock-flight"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore
      anchors { top: true; bottom: true; left: true; right: true }
      mask: Region {}

      WindowStill {
        id: flyer
        readonly property var from: root.flight ? root.flight.from : ({ x: 0, y: 0, width: 0, height: 0 })
        readonly property var to: root.flightTo ? root.flightTo : from
        property real t: 0
        toplevel: root.flight ? root.flight.toplevel : null
        visible: hasContent
        x: from.x + (to.x - from.x) * t
        y: from.y + (to.y - from.y) * t
        width: from.width + (to.width - from.width) * t
        height: from.height + (to.height - from.height) * t

        NumberAnimation on t {
          from: 0
          to: 1
          running: flyer.hasContent && !!root.flight && !!root.flightTo && !root.flightPending
          duration: Style.duration(280)
          easing.type: Easing.OutCubic
          onFinished: root.landFlight()
        }
        // The overlay is new for each flight, and its first frame can come well
        // after the capture: the window goes a refresh after the overlay has
        // drawn the still, so it is never missing for a moment.
        function release() {
          var address = root.flightPending
          root.flightPending = ""
          if (address) root.runMinimize(address)
        }
        Connections {
          target: flyer.Window.window
          function onFrameSwapped() { if (flyer.hasContent && root.flightPending && !afterFrame.running) afterFrame.start() }
        }
        Timer { id: afterFrame; interval: 17; onTriggered: flyer.release() }
        // In case no frame is reported.
        Timer { interval: 250; running: flyer.hasContent && !!root.flightPending; onTriggered: flyer.release() }

        // A capture that never comes must not hold the window back.
        Timer { interval: 1500; running: true; onTriggered: root.landFlight() }
      }
    }
  }

  function minimizedWindow(address) {
    for (var i = 0; i < root.items.length; i++) {
      var windows = root.items[i].windows
      for (var j = 0; j < windows.length; j++)
        if (String(windows[j].address) === address) return { window: windows[j], item: root.items[i] }
    }
    return null
  }

  // wmertens: the name shown above a hovered app
  function nameFor(item) {
    var entry = entryFor(item)
    if (!entry) return item ? item.key : ""
    return root.appLibrary ? root.appLibrary.entryName(entry) : entry.name
  }

  function iconFor(item) {
    var entry = entryFor(item)
    var candidates = DockModel.iconCandidates(entry ? entry.icon : "", item ? item.key : "")
    if (root.appLibrary) return root.appLibrary.iconSource(candidates)
    for (var i = 0; i < candidates.length; i++) {
      var themed = Quickshell.iconPath(candidates[i], true)
      if (themed.length > 0) return themed
    }
    return Quickshell.iconPath("application-x-executable", true)
  }

  function launch(item) {
    var entry = entryFor(item)
    if (!entry) return
    var next = Object.assign({}, root.launches)
    next[item.key] = { at: Date.now(), windows: item.windows.length }
    root.launches = next
    root.launchEntry(entry)
  }

  function launchEntry(entry) {
    if (entry && root.appLibrary) root.appLibrary.launch(entry.id, entry.name)
  }

  function activate(item) {
    if (!item) return
    var monitor = Hyprland.focusedMonitor
    var workspaceId = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    var mode = root.appLibrary ? root.appLibrary.dockClickMode(item.key) : ""
    var index = DockModel.pickClickWindow(mode, item.windows.map(function(window) {
      return { workspaceId: window.workspaceId, minimized: window.minimized, activated: window.toplevel.activated }
    }), workspaceId)
    if (index < 0) {
      root.launch(item)
      return
    }
    root.bringForward(item.windows[index])
  }

  property var pendingNoAnimUnsets: []

  function scheduleNoAnimUnset(address) {
    if (pendingNoAnimUnsets.indexOf(address) < 0)
      pendingNoAnimUnsets = pendingNoAnimUnsets.concat([address])
    noAnimUnsetTimer.restart()
  }

  function flushNoAnimUnsets() {
    noAnimUnsetTimer.stop()
    var addresses = pendingNoAnimUnsets
    pendingNoAnimUnsets = []
    for (var i = 0; i < addresses.length; i++)
      Hyprland.dispatch("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"unset\", window = \"address:" + addresses[i] + "\" })")
  }

  // If the dock is disabled or reloaded within 400ms of restoring a minimized
  // window, flush pending resets immediately so no_anim isn't left stuck on.
  Component.onDestruction: flushNoAnimUnsets()

  Timer {
    id: noAnimUnsetTimer
    interval: 400
    repeat: false
    onTriggered: root.flushNoAnimUnsets()
  }

  // A window the dock brings forward lands on top of the others, focused; a
  // minimized one first comes back to the workspace in front of the user.
  function bringForward(window) {
    if (window.minimized && !Style.reduceMotion && (root.genieRestore(window) || root.flyFromDock(window))) return
    root.bringForwardNow(window)
  }

  function focusedScreen() {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++)
      if (Hyprland.focusedMonitor && screens[i].name === Hyprland.focusedMonitor.name) return screens[i]
    return null
  }

  // wmertens: with hypr-genie loaded, Hyprland itself pours a minimized window
  // out of its tile (no capture, no resizing) and puts it back; without it, the
  // overlay flight. Asked first, since only hyprctl knows whether it is loaded.
  function genieRestore(window) {
    var screen = root.focusedScreen()
    var dock = screen ? root.dockOn(screen) : null
    var tile = dock ? dock.tileRect(String(window.address)) : null
    if (!tile || genieProc.running) return false
    dock.holdOpenBriefly()
    genieProc.window = window
    genieProc.command = ["hyprctl", "genie", "restore", "0x" + String(window.address),
      String(Math.round(screen.x + tile.x)), String(Math.round(screen.y + tile.y)), String(tile.width), String(tile.height)]
    genieProc.running = true
    return true
  }

  Process {
    id: genieProc
    property var window: null
    stdout: StdioCollector {
      onStreamFinished: {
        var window = genieProc.window
        genieProc.window = null
        if (!window) return
        // the genie only focuses it; a floating window has to be raised too, or it lands behind other floats
        if (text.indexOf("ok") === 0) {
          Hyprland.dispatch("hl.dsp.window.alter_zorder({ mode = \"top\", window = \"address:0x" + String(window.address).replace(/^0x/, "") + "\" })")
          return
        }
        if (!root.flyFromDock(window)) root.bringForwardNow(window)
      }
    }
  }

  // wmertens: the minimize wrapper, before `hyprctl genie minimize`: where the
  // window's tile will be, in layout coordinates ("x y w h", or "" for none),
  // with the dock held out for it and no overlay flight of its own.
  function claimTile(address, rect) {
    address = String(address || "").replace(/^0x/, "")
    var screen = root.screenAt(rect.x + rect.width / 2, rect.y + rect.height / 2)
    var dock = screen ? root.dockOn(screen) : null
    var tile = dock ? dock.nextTileRect() : null
    if (!tile) return ""
    var rects = Object.assign({}, root.windowRects)
    rects[address] = rect
    root.windowRects = rects
    root.flownAt[address] = Date.now()
    dock.holdOpenBriefly()
    return [Math.round(screen.x + tile.x), Math.round(screen.y + tile.y), tile.width, tile.height].join(" ")
  }

  function flyFromDock(window) {
    var screen = root.focusedScreen()
    var dock = screen ? root.dockOn(screen) : null
    var from = dock ? dock.tileRect(String(window.address)) : null
    var rect = root.windowRects[String(window.address)]
    var ipc = null
    var toplevels = Hyprland.toplevels.values
    for (var j = 0; j < toplevels.length; j++)
      if (String(toplevels[j].address) === String(window.address)) ipc = toplevels[j].lastIpcObject
    // Back where it was; one minimized before the shell started lands where the
    // hidden workspace laid it out.
    var to = rect && root.screenAt(rect.x + rect.width / 2, rect.y + rect.height / 2) === screen
      ? { x: rect.x - screen.x, y: rect.y - screen.y, width: rect.width, height: rect.height }
      : ipc && ipc.at && ipc.size ? { x: ipc.at[0] - screen.x, y: ipc.at[1] - screen.y, width: ipc.size[0], height: ipc.size[1] }
      : null
    if (!from || !to) return false
    from = root.fitInto(to, from)
    dock.holdOpenBriefly()
    root.landFlight()
    root.flightTo = to
    root.flightPending = ""
    root.flight = { toplevel: window.toplevel, screen: screen, from: from, land: function() { root.bringForwardNow(window) } }
    return true
  }

  function bringForwardNow(window) {
    var address = String(window.address || "").trim()
    if (address && address.indexOf("0x") !== 0) address = "0x" + address
    if (!/^0x[0-9a-f]+$/i.test(address)) {
      window.toplevel.activate()
      return
    }
    var target = "window = \"address:" + address + "\""
    if (window.minimized) {
      var monitor = Hyprland.focusedMonitor
      var workspace = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
      if (!(workspace >= 1)) return
      // A restored window is simply there again, without animating in.
      Hyprland.dispatch("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"1\", " + target + " })")
      Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + workspace + "\", " + target + " })")
      scheduleNoAnimUnset(address)
    }
    Hyprland.dispatch("hl.dsp.focus({ " + target + " })")
    Hyprland.dispatch("hl.dsp.window.alter_zorder({ mode = \"top\", " + target + " })")
  }

  function quit(item) {
    if (!item) return
    var windows = item.windows.slice()
    for (var i = 0; i < windows.length; i++) windows[i].toplevel.close()
  }

  function openApps() {
    appGrid.open()
  }

  readonly property var pinnedKeys: root.pendingPins || DockModel.pinnedIds(root.dockConfig, root.defaultDockConfig)

  function isPinned(key) {
    return root.pinnedKeys.indexOf(key) >= 0
  }

  // Moves an app to a slot in the dock's order, pinning it there; the pins are
  // saved in the new order. The index counts the slots once the app has left
  // its own.
  function placeAt(key, index) {
    if (!key) return
    root.order = DockModel.orderWithKeyAt(root.shownKeys(), key, index)
    var pinned = {}
    root.pinnedKeys.forEach(function(other) { pinned[other] = true })
    pinned[key] = true
    root.savePins(DockModel.pinsInOrder(root.order, pinned, root.pinnedKeys))
  }

  // A reorder shows at once; the saved config catches up after.
  function savePins(pins) {
    root.pendingPins = pins
    Util.execDetached("omarchy-dock pinned " + pins.map(function(id) { return Util.shellQuote(id) }).join(" "))
  }

  function moveItem(fromIndex, toIndex) {
    if (fromIndex !== toIndex) root.placeAt(root.shownKeys()[fromIndex], toIndex)
  }

  // An app dropped before the slot at index, counted as the slots stand.
  function pinAt(key, index) {
    var from = root.shownKeys().indexOf(key)
    root.placeAt(key, from >= 0 && from < index ? index - 1 : index)
  }

  // Keeping an app in the dock puts it at the end; taking one out leaves it in
  // its slot while it still runs.
  function setPinned(key, pinned) {
    if (!key) return
    if (pinned) {
      root.placeAt(key, root.shownKeys().length)
    } else {
      root.pendingPins = root.pinnedKeys.filter(function(other) { return other !== key })
      Util.execDetached("omarchy-dock unpin " + Util.shellQuote(key))
    }
  }

  // Each workspace's layout is read once and cached. It only changes through
  // the layout commands, which ask the dock to refresh, or a config reload.
  // A refresh reads every layout again but keeps the old ones until the new
  // ones arrive: a theme switch reloads the config, and clearing them would
  // hide the dock in the middle of the switch.
  property var modes: ({})
  property var readModes: ({})
  property var pendingModes: []
  property int modeGeneration: 0
  property int modeProcWorkspace: -1
  property int modeProcGeneration: 0

  function isFloating(workspaceId) {
    return root.modes[workspaceId] === "floating"
  }

  function readMode(workspaceId) {
    if (!(workspaceId >= 1) || root.readModes[workspaceId]) return
    root.readModes[workspaceId] = true
    root.pendingModes.push(workspaceId)
    root.readNextMode()
  }

  function readNextMode() {
    if (modeProc.running || root.pendingModes.length === 0) return
    root.modeProcWorkspace = root.pendingModes.shift()
    root.modeProcGeneration = root.modeGeneration
    modeProc.command = ["omarchy-hyprland-workspace-layout-current", String(root.modeProcWorkspace)]
    modeProc.running = true
  }

  function refresh() {
    root.readModes = ({})
    root.pendingModes = []
    root.modeGeneration++
    var monitors = Hyprland.monitors.values
    for (var i = 0; i < monitors.length; i++) {
      if (monitors[i].activeWorkspace) root.readMode(monitors[i].activeWorkspace.id)
    }
    // Read the rest ahead of time, so the dock shows or hides the moment the
    // user switches to one.
    var workspaces = Hyprland.workspaces.values
    for (var j = 0; j < workspaces.length; j++) root.readMode(workspaces[j].id)
  }

  Component.onCompleted: {
    // wmertens: windows already minimized when the dock starts, in list order;
    // minimizedKey may already hold them, so no change handler would see them.
    root.minimizeOrder = root.minimizedAddresses.slice()
    refresh()
    syncItemModel()
    Util.execDetached("omarchy-dock sync-glass")
  }

  Process {
    id: modeProc
    stdout: StdioCollector {
      onStreamFinished: {
        var mode = text.trim()
        // A read that started before a refresh may predate the change.
        if (root.modeProcGeneration !== root.modeGeneration) return
        // A failed read is tried again the next time it is asked for.
        if (!mode) {
          delete root.readModes[root.modeProcWorkspace]
          return
        }
        var next = Object.assign({}, root.modes)
        next[root.modeProcWorkspace] = mode
        root.modes = next
      }
    }
    // Deferred: the process still reports running while it signals exit.
    onExited: Qt.callLater(root.readNextMode)
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "configreloaded") root.refresh()
      // Hyprland's window and workspace lists do not follow fullscreen on
      // their own.
      else if (name === "fullscreen") {
        Hyprland.refreshWorkspaces()
        Hyprland.refreshToplevels()
      }
      if (name === "activewindowv2" || name === "openwindow" || name === "changefloatingmode" || name === "fullscreen") {
        if (name !== "fullscreen") Hyprland.refreshToplevels()
        rectCache.restart()
      }
    }
  }

  ShellIpc {
    target: "omarchy.dock"

    // The layout commands call this after changing a workspace's mode.
    function refresh(): void { root.refresh() }
    function apps(): void { appGrid.toggle() }
    // wmertens: the 4-finger swipe up on an empty desktop.
    function restoreLast(): void { root.restoreLast() }
    // wmertens: every minimize, from the omarchy-hyprland-window-minimize wrapper, with the window's layout rect.
    function claimTile(address: string, x: string, y: string, width: string, height: string): string {
      return root.claimTile(address, { x: Number(x), y: Number(y), width: Number(width), height: Number(height) })
    }
    function minimize(address: string, x: string, y: string, width: string, height: string): void {
      root.minimizeWindow(address, { x: Number(x), y: Number(y), width: Number(width), height: Number(height) })
    }
  }

  // An app dragged out of the app grid: the grid holds the pointer and
  // reports where it is, and the dock on that screen shows where it would land.
  function dockOn(screen) {
    var windows = docks.instances
    for (var i = 0; i < windows.length; i++) {
      if (windows[i].screen === screen) return windows[i]
    }
    return null
  }

  function moveExternalDrag(screen, x, y) {
    var windows = docks.instances
    for (var i = 0; i < windows.length; i++) {
      if (windows[i].screen === screen) windows[i].moveExternalDrag(x, y)
      else windows[i].endExternalDrag()
    }
  }

  function dropExternalDrag(screen, x, y, key) {
    var target = root.dockOn(screen)
    if (target) target.dropExternalDrag(x, y, key)
    root.endExternalDrag()
  }

  function endExternalDrag() {
    var windows = docks.instances
    for (var i = 0; i < windows.length; i++) windows[i].endExternalDrag()
  }

  Variants {
    id: docks
    model: Quickshell.screens

    delegate: Component {
      DockWindow {
        required property var modelData

        screen: modelData
        dock: root
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      DockMovePreview {
        required property var modelData

        screen: modelData
        showOn: modelData
        dock: root
      }
    }
  }

  AppGrid {
    id: appGrid
    appLibrary: root.appLibrary
    dock: root
  }
}
