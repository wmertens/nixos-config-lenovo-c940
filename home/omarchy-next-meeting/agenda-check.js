// node agenda-check.js
const vm = require("vm"), fs = require("fs")
const ctx = {}
vm.runInNewContext(fs.readFileSync(__dirname + "/Agenda.js", "utf8").replace(/^\.pragma.*$/m, ""), ctx)
const at = (d, h, m = 0) => new Date(2026, 11, d, h, m).getTime()
const ev = (t, d, h1, m1, h2, m2) => ({ title: t, start: at(d, h1, m1), end: at(d, h2, m2) })
const now = at(22, 10, 30)
const show = r => r.day || (r.event ? r.event.title : "free " + new Date(r.free[0]).toTimeString().slice(0, 5) + "-" + new Date(r.free[1]).toTimeString().slice(0, 5))
const got = ctx.rows([
  ev("ongoing", 22, 10, 0, 10, 45),
  ev("bugs", 22, 11, 0, 12, 0),
  ev("overlap", 22, 11, 30, 12, 50),
  ev("1:1", 22, 15, 0, 15, 30),
  ev("team", 23, 10, 30, 11, 15),
  ev("lunch", 23, 12, 0, 12, 10),
  ev("later", 24, 9, 0, 10, 0),
], now).map(show)
const want = ["next", "ongoing", "free 10:45-11:00", "bugs", "overlap", "free 12:50-15:00", "1:1", "tomorrow", "team", "free 11:15-12:00", "lunch"]
if (JSON.stringify(got) !== JSON.stringify(want)) throw new Error(JSON.stringify(got))
console.log("ok")
