# Calendar mockup frames

Rendered at 2× from the approved mockup. `docs/design/calendar.md` says what each page holds.

| Frame | What it shows | Built in |
| --- | --- | --- |
| `calendar-week.png` | The week: the CO's visit across the top, meetings, a family study, field service, an event, my times with done boxes, Daniel's shared time; Show checkboxes on the left | CAL-01 |
| `calendar-month.png` | The month: household items as chips, "N of my times", the circuit assembly | CAL-01 |
| `calendar-new-event.png` | Add a household event: kind, title, all day, dates, repeats, where, note | CAL-01 |
| `calendar-new-time.png` | Add my time: what for, title, days, time and length, what it opens | CAL-01 |
| `calendar-child.png` | A child's week: no "Add household event", their own reading time, Mom's shared time | CAL-01 |
| `calendar-dark.png` | The week in dark mode | CAL-01 |
| `home-today.png` | Home with Today at the top of the Mine column | CAL-01 |
| `settings-calendar.png` | Settings → Calendar: share my times, and the phone calendar link | CAL-01 |
| `phone-calendar.png` | The calendar on a phone, day by day | CAL-01 |

The days are drawn as toggle buttons in `calendar-new-time.png`; build them as a Primer check box group. `home-today.png` uses the older Home with "Coming up"; only the Today box is new.

**Changed since the frames (Casey, 21 Nov):** `calendar-week.png`, `calendar-dark.png`, `calendar-month.png`, `calendar-child.png` and `phone-calendar.png` show "Add my time" and "Add household event" (or the phone's "Add" menu) in the header. It's now one "New" menu with My time and Household event (`docs/design/calendar.md`, The page). The dialogs keep their titles, "Add my time" and "Add household event". The design doc wins.

**Home cleanup (26 Dec):** `home-today.png` still shows the "Mine · follows you to every household" heading, "since <date>" on a family goal and the repeat Label in Next family study. Home no longer shows them (`docs/design/app-shell/README.md`, Home cleanup), and Today's title is an `h2`.
