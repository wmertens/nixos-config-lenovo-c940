import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Agenda.js" as Agenda

// "󰃰 25m · Standup"; hidden when nothing starts in the next 24h. Service.qml does the fetching and the alert.
BarWidget {
  id: root
  moduleName: "wmertens.next-meeting"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight
  visible: button.text !== ""

  property var service: bar?.shell?.serviceFor("wmertens.next-meeting") ?? null
  readonly property var event: service ? service.due || service.next : null
  readonly property int minutes: event ? Math.ceil((event.start - service.now) / 60000) : 0
  readonly property string problem: !service ? ""
    : service.broken ? strings.t("broken")
    : !service.configured ? strings.t("setup")
    : service.failed.length ? strings.t("failed").arg(service.failed.join(", ")) : ""

  function countdown(m) {
    if (m <= 0) return strings.t("now")
    if (m < 60) return strings.t("minutes").arg(m)
    return strings.t("hours").arg(Math.floor(m / 60)).arg(String(m % 60).padStart(2, "0"))
  }
  function time(ms) { return new Date(ms).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm") }
  function shorten(s) { return s.length > 28 ? s.slice(0, 27) + "…" : s }
  function span(a, b) { return time(a) + " - " + time(b) }
  function row(r) {
    if (r.day) return strings.t("day." + r.day)
    if (r.free) return strings.t("agenda.free").arg(span(r.free[0], r.free[1])).arg(countdown(Math.round((r.free[1] - r.free[0]) / 60000)))
    var e = r.event, title = e.title || strings.t("untitled")
    var line = strings.t("agenda.event").arg(title).arg(span(e.start, e.end))
    if (e.start - service.now >= 86400000 || new Date(e.start).getDate() !== new Date(service.now).getDate()) return line
    return strings.t("agenda.in").arg(e.start <= service.now ? strings.t("now") : "+" + Math.ceil((e.start - service.now) / 60000) + "m").arg(line)
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.event
      ? strings.t("label").arg(root.countdown(root.minutes)).arg(root.shorten(root.event.title || strings.t("untitled"))) + (root.problem ? " 󰨱" : "")
      : root.problem ? "󰨱" : ""
    active: root.problem !== "" || (root.event !== null && root.minutes <= 5)
    tooltipText: [
      root.service ? Agenda.rows(root.service.events, root.service.now).map(root.row).join("\n") : "",
      root.event ? strings.t(root.event.url ? "tooltip.join" : "tooltip.nolink") : "",
      root.problem
    ].filter(function(s) { return s }).join("\n")
    onPressed: function(mouseButton) {
      if (!root.service) return
      if (mouseButton === Qt.RightButton) root.service.refresh()
      else if (root.event && root.event.url) root.service.join(root.event)
    }
  }
}
