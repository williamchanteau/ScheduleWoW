# Changelog

## 1.2.0

- **Organizer-validated roster (opt-in per event):** check **Organizer validates roster** when creating or editing an event to pick who gets in instead of first-come, first-served.
  - Guildmates who sign up start as **Pending** (cyan status & pocketwatch icon). Only the event creator can click **Confirm** (or move a player back to **Pending**). The creator is auto-confirmed when signing up.
  - A confirmed player who switches to **Absent** gives the spot back: signing up again goes through **Pending**.
  - **Invite confirmed** invites only confirmed players.
  - Local alerts let you know when the organizer confirms you (or moves you back to pending), and the 15-minute reminder only triggers for confirmed players.
- **Wanted classes:** pick wanted faction classes in the event modal (optional). They appear in class colors on the event header, tooltips, **Announce /g** and **Discord** export. Signing up with another class asks for a confirmation without blocking.
- **Wire protocol v2:** fully backward-compatible with guildmates on v0.4–v1.1 (zero extra bytes on open events). They see validated events as open until they update.

## 1.1.0

- **Level range on events:** the event detail, the week list and the tooltips show the level range of the chosen dungeons or raids, and whether your level fits: green (fits), red (too low) or yellow (above). With several dungeons, one that fits is enough; hover the line to see the range of each.
- **Signing up below the range asks for a confirmation.** You can still sign up, for example if you will have leveled up by then.
- **Roster:** the level of players outside the range is marked, `[12-]` below and `[60+]` above. It follows the guild roster, so it updates when they level up.
- **Announce /g** and the **Discord** copy include the level range.

## 1.0.0

- **Reminders and alerts for your events**, only visible to you:
  - a message and a sound 15 minutes before an event you signed up for;
  - a message when the organizer moves or cancels an event you signed up for, even if it happened while you were offline;
  - one line at login: how many events are planned in the next 7 days, and how many still wait for your answer (`/sw recap` hides it).
  - Two checkboxes in Settings: one for the reminders and alerts, one for the login line.
- **Duplicate to next week:** new entry in the right-click menu of your availability slots.
- **Smarter dungeon invites:** when more players signed up than a 5-player dungeon can take, "Invite all signed up" now builds a tank + healer + 3 DPS group, taking the first sign-ups for each role and counting the players already in your group. It used to take the first names in alphabetical order.
- **Upper Blackrock Spire now counts as a 10-player instance:** invites no longer stop at 5 and the group is converted to a raid.
- **Fixed Announce /g** for events with a note: the message contained a character that the chat refuses.
- **Fixed role checkboxes** going back to your last used role before you had time to sign up.
- **Fixed missing data right after login:** guildmates whose roster still listed you as offline did not answer your sync request. The guild roster is also no longer cleared on loading screens, only when you change guild.
- **Less sync traffic:** an expired entry no longer makes guildmates re-send everything its author shared, and entries restored after a reinstall are no longer sent back to you at every sync. Works best once the whole guild has updated.
- **`/sw relay none`:** guildmates on 1.0.0 or later no longer send you the relayed data you refuse.
- Messages still waiting to be sent when you change guild are now dropped.

## 0.7.1

- **Fixed chat spam:** the "X entries in your name were received via ..." message no longer shows up in chat after every sync (another PC, reinstall, guildmates resending your own entries). It now only appears with `/sw debug` on. Your entries are still restored from guildmates as before.

## 0.7.0

- **Security & sync hardening:**
  - Relays now verify the record owner is in the guild roster, cap relayed authors per guild (1000), whitelist class tokens, and strictly reject `NaN`/float/malformed wire numbers (protecting `SavedVariables`).
  - Direct records from their owner now evict oldest relayed tombstones when at quota, preventing targeted tombstone quota-poisoning.
  - Blocked silent same-revision `extraInstances` relay injection against direct records.
  - Added backward-compatible per-owner `2D` digests to eliminate `(maxRev, count)` reconciliation blind spots (v0.4–v0.6 clients still interoperate seamlessly).
  - Split outbound traffic into priority queues (`GUILD` live broadcasts ahead of `WHISPER` sync dumps), armed `SYNC_WINDOW` on actual `2E` transmit (combat-safe), refreshed summary TTL on incoming frames, skipped whispers to offline peers, and stopped retrying permanent send errors.
  - Scoped Forever `ResolveMe()` migration to the active guild store only, included realm in `GuildKey()` (with transparent migration from v0.6 keys), cleared cached roster immediately on `PLAYER_GUILD_UPDATE`, and kept check-ins whose event has not arrived yet for 120 s after they are received before pruning them as orphans.
- **Gameplay, sharing & online status:**
  - 1-click **Announce /g** (byte-safe, 10 s anti double-click cooldown) and **Discord** copy modal (with native `<t:unix:F>` timestamps, `@everyone`/`@here` neutralized) on event details and quick menus.
  - Live **Online / Offline** dots and **In group** badges on Guild Availability and Event Roster rows; "Invite all signed up" skips offline players and never converts 5-player dungeons to raids when more than 5 sign up.
- **Smart heatmap & Availability upgrades:**
  - Filter both the guild heatmap and side list by **Role**, **Type**, **Level** (`All / My lvl / 60`), and **Group target** (`5p / 10p / 20p`), with clickable gold edge markers showing scheduled events on the Availability grid.
  - Events no longer force a specific instance: **Any raid / Any dungeon (decide later)** is the default and the last pick can be unchecked (shown as a plain "Raid" / "Dungeon" event, compatible with older versions).
  - Fast searchable instance picker with **Dungeons / Raids** sub-tabs and a **"My level"** toggle in both the Slot Editor and Create Event modal.
  - Added **+ Add Slot** button and a safe right-click context menu on availability slots (Edit / Duplicate to tomorrow / Delete).
- **Visual identity & UI/UX polish:**
  - Recolored the ScheduleWoW crest to an Azeroth midnight-blue & gold palette, used it in the main window portrait, and masked the minimap button cleanly with a right-click quick menu (`/sw minimap` and Settings toggle).
  - Clean matte dialog backgrounds (fixing speckled stone textures), offset modal close buttons, distinct Cancel/Delete/Save button hierarchy, deeper contrast over event artwork, compact abbreviations on narrow overlapping event cards, dimmed ended events, live duration readout, visible **[DEMO]** header banner, WoW Key Binding (`Bindings.xml`), UI scale & language options in Settings, and fixes for past-day clicks, last-role uncheck, `XX:55` clock label overlap, and tooltip caps.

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
