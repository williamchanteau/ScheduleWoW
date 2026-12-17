# Changelog

## 0.6.0

- **Dungeon artwork:** the event detail shows the instance in the background: the loading screen of each Forever dungeon and raid, the Encounter Journal painting of the classic ones, framed to keep the subject in view. For an event with several instances, the first one is shown; custom events keep a plain header. The images come from the game client, so the addon does not grow.
- **Events tab first:** the Events tab now comes before Availability, and the planner opens on it.
- Screenshots retaken.

## 0.5.0

- **Several instances per event:** tick up to 4 dungeons (or raids) in the event dialog ("we pick on the spot"). The title lists them all and hovering it in the detail panel shows the full list. Guildmates still on 0.4.x see the event with its first instance; check-ins keep working both ways.
- **Overlapping events:** drag on the grid even over an existing event to schedule another one at the same time (a plain click still opens the event). Overlapping events are shown side by side.
- **"Signed up" instead of "Present":** check-in answers are now Signed up / Maybe / Absent, and the organizer button is "Invite all signed up". Only the wording changes; saved answers are kept.
- **Quick guide:** a "?" button in the footer (or `/sw help`) explains the planner in five steps, with a shortcut to the demo. It opens once on the first launch.

## 0.4.3

- `/sw lang en | fr | auto`: force the addon language regardless of the game client (saved per account; `/reload` refreshes windows already open).
- Screenshots retaken with the English interface.

## 0.4.2

- **Fix: live sync between guildmates on Forever.** `UnitName("player")` only returns the first name there, while addon messages and the guild roster use the full name, so every live update was rejected and data only arrived through the login sync after a `/reload`. Your full name now comes from the guild roster (matched by GUID), and sync waits until it is known. Records saved under a first name by older versions are renamed to the full name, never deleted.

## 0.4.1

- Sync diagnostics: `/sw status` (name, guild, roster, records seen) and `/sw debug` (logs every frame sent or received and why a record is ignored).

## 0.4.0 — first public release

- **Demo mode** (`/sw demo`): fills the planner with a sample guild (availability, events, check-ins) to try the addon solo or take screenshots. Nothing is saved or sent to the guild; real data resyncs when the demo ends.
- Guild availability redesign: soft blue-grey shading in a few steps instead of the gold strip and per-block counts, plus a green outline where a full group (tank, healer, 3 DPS) can be formed.
- Sync hardening: whispers refused until the guild roster is known, your own records received through a relay are never re-sent as authentic, per-author storage quotas, rate-limited sync replies and bounded reassembly buffers.
- Fix: the Events tab now keeps the hours in view the first time it is opened.
- Public repository: README, MIT license, security policy, automated release packaging.

## 0.3.0

- UI/UX rework: shared week grid for both tabs, guild availability heatmap with per-day counts.
- Drag to move or resize slots, undo after delete, inline validation errors, toasts.
- Quick check-in from the event card's right-click menu; raid fill bar on cards.
- Esc closes dialogs one at a time; optional animations; 12h/24h clock.
- Relay trust setting (`/sw relay`, gear menu): any member, ranks up to N, or nobody.
- Review fixes and extended test suite.

## 0.2.0

- Guild events with check-in (Present / Maybe / Absent) and roles; "Invite all present" with automatic raid conversion.
- Slots carry roles, categories, specific instances and a note; identical overlapping slots merge.
- Built-in instance list (Forever and classic dungeons/raids, EN/FR).
- Minimap button and "Planner" button on the Group Finder and Guild windows.
- Strict 250-byte addon messages with chunking, rate limiting and combat-safe queue.

## 0.1.0

- First version: shared weekly availability between guild members.
