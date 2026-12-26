# App shell mockup frames

The approved mockup, one PNG per frame, rendered at 2× (desktop 1440 px wide, phone 390 × 844). `docs/design/app-shell.md` says what each frame is and which story builds it.

When you compare your screenshots with these frames, match the layout, the order of things, the spacing rhythm and which parts appear for each role and state. Three things in the frames are placeholders, not targets:

- **Icons** are hand-drawn stand-ins. Build with the Octicons listed in the design doc.
- **Names, dates, studies, goals and notes** are sample data.
- **Colours** approximate Primer's light and dark themes. Use Primer's components and primitives, not the exact pixels.

**Changed since the frames (Casey, 21 Nov):** `desktop-switcher.png` still shows "New household" in the switcher; it's now in Settings → My households. `phone-home.png`, `phone-dark.png` and `phone-menu.png` show the switcher in the top bar; the top bar now holds the menu button with the mark alone right after it on the left, and the bell on the right, and the switcher is at the top of the menu. `docs/design/app-shell.md` wins where they differ.

**Home's header (Casey, 21 Nov):** `desktop-light.png`, `desktop-dark.png`, `desktop-child.png` and the phone frames show "Schedule a study" in Home's header. It's now the New menu (`docs/design/app-shell.md`, Home's New menu). The design doc wins.

**Home cleanup (26 Dec):** the Home frames here, `docs/design/meeting-helper/adult-home-meeting.png` and `child-home.png` still draw things Home no longer shows: the small "Mine · follows you to every household" heading over the Mine column (its boxes are `h2`s beside Family goals now), "since <date>" after "Set by" on a family goal, the repeat Label and calendar icon in Next family study, and the light bulb on the Get ready button. Build without them.
