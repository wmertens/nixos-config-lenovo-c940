.pragma library

// The tooltip's rows: today's remaining meetings, then tomorrow's, with the free time between them.
// { day: "next" | "tomorrow" } starts a day, { event } is a meeting, { free: [start, end] } a gap.
var minFree = 15 * 60000

function rows(events, now) {
  var midnight = new Date(now)
  midnight.setHours(24, 0, 0, 0)
  var tomorrowEnd = new Date(midnight)
  tomorrowEnd.setDate(tomorrowEnd.getDate() + 1)
  var days = [
    // today: also the meeting under way, and the free time until the first one
    { day: "next", from: now, to: midnight.getTime(), busyUntil: now },
    { day: "tomorrow", from: midnight.getTime(), to: tomorrowEnd.getTime(), busyUntil: null }
  ]
  var out = []
  days.forEach(function(d) {
    var list = events.filter(function(e) {
      return e.start < d.to && (d.busyUntil === null ? e.start >= d.from : e.end > d.from)
    })
    if (!list.length) return
    out.push({ day: d.day })
    var busy = d.busyUntil
    list.forEach(function(e) {
      if (busy !== null && e.start - busy >= minFree) out.push({ free: [busy, e.start] })
      out.push({ event: e })
      busy = busy === null ? e.end : Math.max(busy, e.end)
    })
  })
  return out
}
