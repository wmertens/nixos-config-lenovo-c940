import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The borg backup (backup.nix, systemd unit borgbackup-job-home): while it runs, a cloud and the GB uploaded so far;
// when the last complete backup is over two days old (or there is none), a warning cloud. Otherwise hidden.
// Woken by the unit's journal (every start, stop, and the hourly skips), polled only while a backup runs.
// A failed run sends a notification, once until the next complete backup (stops for battery or a metered network
// end the run cleanly, not as failed).
BarWidget {
  id: root
  moduleName: "wmertens.backup"
  readonly property bool shown: running || stale
  visible: shown
  implicitWidth: shown ? button.implicitWidth : 0
  implicitHeight: button.implicitHeight

  property bool running: false
  property string lastResult: ""
  property real startedAt: 0 // unix seconds
  property real uploaded: 0 // bytes
  property real read: 0
  property real lastSuccess: 0 // unix seconds, 0 = never
  property real now: Date.now() / 1000
  // the lastSuccess a failure was reported under; ponytail: in memory, so a shell restart may report it once more
  property real failureReportedFor: -1
  readonly property bool stale: !running && (lastSuccess === 0 || now - lastSuccess > 2 * 86400)

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function gb(bytes) { return Commons.I18n.formatNumber(bytes / 1e9, 1) }
  function ago(t) {
    if (!t) return strings.t("never")
    var s = Math.max(0, now - t)
    if (s < 3600) return strings.tn("ago.minutes", Math.floor(s / 60)).arg(Commons.I18n.formatNumber(Math.floor(s / 60)))
    if (s < 2 * 86400) return strings.tn("ago.hours", Math.floor(s / 3600)).arg(Commons.I18n.formatNumber(Math.floor(s / 3600)))
    return strings.tn("ago.days", Math.floor(s / 86400)).arg(Commons.I18n.formatNumber(Math.floor(s / 86400)))
  }
  function clock(t) { return new Date(t * 1000).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat) }

  function parse(text) {
    var v = {}
    text.split("\n").forEach(function(line) {
      var i = line.indexOf("=")
      if (i > 0) v[line.slice(0, i)] = line.slice(i + 1)
    })
    // timestamps come as "@<unix seconds>"; counters as bytes, or a huge number / "[not set]" when unknown
    function num(s) { var n = parseFloat(String(s || "").replace(/^@/, "")); return isFinite(n) && n < 1e15 ? n : 0 }
    root.running = v.ActiveState === "active" || v.ActiveState === "activating"
    // a systemd enum (success, exit-code, timeout, …), shown in the tooltip: anything else is dropped
    root.lastResult = /^[a-z-]{1,32}$/.test(v.Result || "") ? v.Result : ""
    root.startedAt = num(v.ExecMainStartTimestamp)
    root.uploaded = num(v.IPEgressBytes)
    root.read = num(v.IOReadBytes)
    root.lastSuccess = num(v.LastSuccess)
    root.now = Date.now() / 1000
    if (v.ActiveState === "failed" && root.failureReportedFor !== root.lastSuccess) {
      root.failureReportedFor = root.lastSuccess
      notify.command = ["omarchy-notification-send", "-u", "normal", "-g", "\u{F09E0}",
        strings.t("notify.title"), strings.t("notify.body").arg(root.lastResult || "?").arg(root.ago(root.lastSuccess)),
        "--exec", "omarchy-launch-floating-terminal-with-presentation", "journalctl", "-u", "borgbackup-job-home", "-n", "50", "-f"]
      notify.running = true
    }
  }
  Process { id: notify }

  Process {
    id: status
    command: ["sh", "-c", "systemctl show borgbackup-job-home --timestamp=unix -p ActiveState,Result,ExecMainStartTimestamp,IPEgressBytes,IOReadBytes; echo LastSuccess=$(stat -c %Y /var/lib/borgbackup/last-success 2>/dev/null)"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.parse(text) }
  }
  function refresh() { if (!status.running) status.running = true }
  Component.onCompleted: refresh()

  Process {
    id: journal
    command: ["journalctl", "-f", "-n", "0", "-o", "cat", "-u", "borgbackup-job-home"]
    running: true
    // a burst of lines (start, the borg output, stop) becomes one refresh
    stdout: SplitParser { onRead: function(line) { settle.restart() } }
    onExited: rejoin.start()
  }
  Timer { id: settle; interval: 1000; onTriggered: root.refresh() }
  Timer { id: rejoin; interval: 10000; onTriggered: journal.running = true }
  // only while a backup runs; idle, the hourly timer's skips in the journal keep "stale" current
  Timer { interval: 10000; repeat: true; running: root.running; onTriggered: root.refresh() }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.running ? "\u{F0167} " + root.gb(root.uploaded) + " GB" : "\u{F09E0}"
    active: root.stale
    tooltipText: root.running
      ? strings.t("tooltip.running").arg(root.clock(root.startedAt)).arg(root.gb(root.uploaded)).arg(root.gb(root.read)).arg(root.ago(root.lastSuccess))
      : strings.t("tooltip.stale").arg(root.ago(root.lastSuccess)).arg(root.lastResult || "–")
    onPressed: function(mouseButton) {
      root.bar.run("omarchy-launch-floating-terminal-with-presentation journalctl -u borgbackup-job-home -n 50 -f")
    }
  }
}
