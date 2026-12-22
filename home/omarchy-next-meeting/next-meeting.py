"""Upcoming meetings from Google Calendar's secret iCal links, for the wmertens.next-meeting bar widget.

next-meeting                      print the next 48h as JSON
next-meeting join URL [ACCOUNT]   open a meeting in the Chrome profile signed in as ACCOUNT
next-meeting check                self-test

Links go in ~/.config/next-meeting/urls, one per line, # for comments. They are secrets: keep them out of the repo.
"""
import hashlib
import html
import json
import os
import re
import subprocess
import sys
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

import icalendar
import recurring_ical_events

HOME = Path.home()
URLS = HOME / ".config/next-meeting/urls"
CACHE = HOME / ".cache/next-meeting"
MAX_BYTES = 50_000_000
JOIN = re.compile(
    r"https://(?:meet\.google\.com/[a-z]"
    r"|(?:[\w-]+\.)*zoom\.us/(?:j|my|s|w|wc)/"
    r"|teams\.microsoft\.com/(?:l/meetup-join|meet)/"
    r"|teams\.live\.com/meet/"
    r"|(?:[\w-]+\.)+webex\.com/"
    r"|whereby\.com/"
    r"|meet\.jit\.si/)[^\s<>\"']*"
)


def account_of(url):
    """https://calendar.google.com/calendar/ical/ACCOUNT/private-…/basic.ics"""
    m = re.search(r"/ical/([^/]+)/", url)
    return urllib.parse.unquote(m[1]).lower() if m else "calendar"


def fetch(url):
    """(ics, fresh): the last good copy when the feed can't be reached, so a network blip doesn't lose a meeting."""
    cached = CACHE / (hashlib.sha256(url.encode()).hexdigest() + ".ics")
    try:
        if not url.startswith("https://"):
            raise ValueError("not https")
        with urllib.request.urlopen(url, timeout=20) as r:
            data = r.read(MAX_BYTES + 1)
        if len(data) > MAX_BYTES or not data.lstrip().startswith(b"BEGIN:VCALENDAR"):
            raise ValueError("not a calendar")
        CACHE.mkdir(parents=True, exist_ok=True, mode=0o700)
        tmp = cached.with_suffix(f".{os.getpid()}")
        with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb") as f:
            f.write(data)
        tmp.replace(cached)
        return data.decode("utf-8", "replace"), True
    except (OSError, ValueError):
        return (cached.read_text("utf-8", "replace") if cached.exists() else None), False


def prune(ics, since):
    """Drop one-off events from before `since`: parsing years of history takes seconds, every few minutes."""
    def keep(m):
        event = m[0]
        start = re.search(r"^DTSTART[^:\r\n]*:(\d{8})", event, re.M)
        return event if (
            not start or start[1] >= since or re.search(r"^(RRULE|RDATE|RECURRENCE-ID)", event, re.M)
        ) else ""
    return re.sub(r"^BEGIN:VEVENT\r?\n.*?^END:VEVENT\r?\n", keep, ics, flags=re.M | re.S)


def join_url(event):
    for key in ("X-GOOGLE-CONFERENCE", "LOCATION", "URL", "DESCRIPTION"):
        m = JOIN.search(html.unescape(str(event.get(key, ""))))
        if m:
            return m[0].rstrip(".,;)")
    return ""


def declined(event, account):
    attendees = event.get("ATTENDEE", [])
    for a in attendees if isinstance(attendees, list) else [attendees]:
        if str(a).lower() == "mailto:" + account:
            return str(a.params.get("PARTSTAT", "")).upper() == "DECLINED"
    return False


def meetings(ics, account, now):
    ics = prune(ics, (now - timedelta(days=2)).strftime("%Y%m%d"))
    calendar = icalendar.Calendar.from_ical(ics)
    for e in recurring_ical_events.of(calendar, skip_bad_series=True).between(now, now + timedelta(hours=48)):  # through tomorrow
        start = e["DTSTART"].dt
        if not isinstance(start, datetime):
            continue  # all day
        if str(e.get("STATUS", "")).upper() == "CANCELLED" or declined(e, account):
            continue
        end = e["DTEND"].dt if "DTEND" in e else start
        ms = int(start.timestamp() * 1000)
        yield {
            "id": f"{e.get('UID', '')}@{ms}",
            "title": " ".join(str(e.get("SUMMARY", "")).split())[:200],
            "start": ms,
            "end": int(end.timestamp() * 1000),
            "url": join_url(e),
            "account": account,
        }


def main():
    try:
        urls = [s for s in map(str.strip, URLS.read_text().splitlines()) if s and not s.startswith("#")]
    except OSError:
        urls = []
    now = datetime.now(timezone.utc)
    events, failed = {}, []
    for url in urls:
        account = account_of(url)
        ics, fresh = fetch(url)
        if not fresh:
            failed.append(account)
        try:
            for m in meetings(ics or "", account, now) if ics else ():
                events.setdefault(m["id"], m)  # the same invite in two calendars
        except Exception as e:  # one odd calendar must not hide the others
            print(f"{account}: {e!r}", file=sys.stderr)
            failed.append(account)
    print(json.dumps({
        "configured": bool(urls),
        "failed": sorted(set(failed)),
        "events": sorted(events.values(), key=lambda m: m["start"]),
    }))


def join(url, account=""):
    if not url.startswith("https://"):
        sys.exit("not an https link")
    try:
        state = json.loads((HOME / ".config/google-chrome/Local State").read_text())
        profiles = state["profile"]["info_cache"]
    except (OSError, ValueError, KeyError):
        profiles = {}
    if url.startswith("https://meet.google.com/") and "@" in account:
        url += ("&" if "?" in url else "?") + urllib.parse.urlencode({"authuser": account})
    for directory, p in profiles.items():
        if account and p.get("user_name", "").lower() == account.lower():
            command = ["google-chrome-stable", f"--profile-directory={directory}", url]
            break
    else:
        command = ["xdg-open", url]
    subprocess.Popen(command, start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def check():
    now = datetime(2026, 3, 30, 7, 0, tzinfo=timezone.utc)  # the Monday after the switch to summer time

    def event(uid, *lines):
        return "\r\n".join(["BEGIN:VEVENT", f"UID:{uid}", f"SUMMARY:{uid}", *lines, "END:VEVENT", ""])
    brussels = "DTSTART;TZID=Europe/Brussels:"
    me = "wout@example.com"
    ics = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:x\r\n" + "".join([
        event("weekly", brussels + "20260105T100000", "DTEND;TZID=Europe/Brussels:20260105T103000",
              "RRULE:FREQ=WEEKLY", "X-GOOGLE-CONFERENCE:https://meet.google.com/abc-defg-hij"),
        event("moved", brussels + "20260105T110000", "RRULE:FREQ=WEEKLY"),
        event("moved", brussels + "20260330T150000", "RECURRENCE-ID;TZID=Europe/Brussels:20260330T110000",
              "DESCRIPTION:Dial in: <a href=\"https://us02web.zoom.us/j/1?pwd=a&amp;x=1\">Zoom</a>"),
        event("skipped", brussels + "20260105T120000", "RRULE:FREQ=WEEKLY",
              "EXDATE;TZID=Europe/Brussels:20260330T120000"),
        event("old", "DTSTART:20200101T100000Z"),
        event("allday", "DTSTART;VALUE=DATE:20260330"),
        event("cancelled", "DTSTART:20260330T100000Z", "STATUS:CANCELLED"),
        event("declined", "DTSTART:20260330T100000Z", f"ATTENDEE;PARTSTAT=DECLINED:mailto:{me}"),
        event("accepted", "DTSTART:20260330T160000Z", f"ATTENDEE;PARTSTAT=ACCEPTED:mailto:{me}",
              "LOCATION:https://support.zoom.us/hc"),
    ]) + "END:VCALENDAR\r\n"
    assert "UID:old" not in prune(ics, "20260328")
    got = sorted(
        (m["start"], m["title"], m["url"]) for m in meetings(ics, me, now)
    )
    assert got == [
        (int(datetime(2026, 3, 30, 8, 0, tzinfo=timezone.utc).timestamp() * 1000), "weekly",
         "https://meet.google.com/abc-defg-hij"),
        (int(datetime(2026, 3, 30, 13, 0, tzinfo=timezone.utc).timestamp() * 1000), "moved",
         "https://us02web.zoom.us/j/1?pwd=a&x=1"),
        (int(datetime(2026, 3, 30, 16, 0, tzinfo=timezone.utc).timestamp() * 1000), "accepted", ""),
    ], got
    assert account_of("https://calendar.google.com/calendar/ical/a%40b.be/private-1/basic.ics") == "a@b.be"
    print("ok")


if __name__ == "__main__":
    {"join": join, "check": check}.get(sys.argv[1], sys.exit)(*sys.argv[2:]) if len(sys.argv) > 1 else main()
