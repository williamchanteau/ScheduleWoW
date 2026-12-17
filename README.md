<p align="center"><img src="docs/logo.png" width="128" alt="ScheduleWoW logo"></p>

# ScheduleWoW

**Guild availability planner and event sign-ups for World of Warcraft: Forever.**

Everyone in the guild paints the hours they can play on a shared week grid, so you can see at a glance when a full group is online. Organizers post dungeons, raids or custom events, members sign up with their role, and the organizer invites everyone in one click. Everything syncs between guildmates through the addon channel: no website, no Discord bot, no account.

![Availability tab](docs/screenshots/availability.png)

> **New here?** Click the **?** button in the bottom-right corner (or type `/sw help`) for a five-step guide.
>
> **Try it solo:** type `/sw demo` to fill the planner with a sample guild (fake guildmates, events and sign-ups). Nothing is saved or sent to your guild; type `/sw demo` again or `/reload` to go back.

## Features

**Availability**
- Week grid (Monday to Sunday) with 15-minute precision. Drag on the grid to add a slot; drag a slot to move it (even to another day) or its edges to resize it.
- Each slot carries your roles (Tank / Heal / DPS), what you want to do (leveling, dungeons, raids), optional specific instances and a short note.
- Guild availability: columns are softly shaded where guildmates are available, and a green outline marks the times when a full group (tank, healer, 3 DPS) can be formed. Hover for who is there and in which roles; each day header shows how many players are available.
- Click a shaded area to filter the side list to that time; invite or whisper players straight from the list.
- Undo after deleting a slot; adjacent slots with the same settings merge automatically.

**Events**
- The planner opens on the Events tab. Create dungeon, raid or custom events from a button or by dragging on the grid; guild availability is shown in the background to pick a good time.
- Offer several dungeons (or raids) in one event, up to 4, and pick on the spot.
- Several events can run at the same time: drag even over an existing event; overlapping events are shown side by side.
- Built-in instance list (Forever dungeons and raids plus the classic ones), in English and French.
- The event detail shows the instance's artwork in the background (the loading screen of each Forever dungeon and raid, the Encounter Journal painting of the classic ones).
- Sign up as Signed up / Maybe / Absent with your role(s); live role counts and a fill bar for raids.
- Right-click an event card to sign up quickly; organizers can edit or delete their events.
- "Invite all signed up": invites every signed-up player, converting to a raid when needed.

**Sync & quality of life**
- Peer-to-peer sync over the guild addon channel; members who were offline catch up from whoever is online (relay trust configurable).
- Rate-limited, combat-safe sending; past slots and events are cleaned up automatically.
- Minimap button and a "Planner" button on the Group Finder and Guild windows.
- English and French (follows your client, or force it with `/sw lang`), 24h or 12h clock (follows your game setting), optional animations, Esc closes dialogs in order.

## Screenshots

| Availability | Events & sign-ups |
| --- | --- |
| ![Availability](docs/screenshots/availability.png) | ![Events](docs/screenshots/events.png) |
| **Slot editor** | **Create an event** |
| ![Slot editor](docs/screenshots/editor.png) | ![Create event](docs/screenshots/create-event.png) |

## Installation

1. Download `ScheduleWoW-x.y.z.zip` from the [Releases](../../releases) page (not the green "Code" button).
2. Extract it into `World of Warcraft\_forever_\Interface\AddOns\`. You should end up with `...\AddOns\ScheduleWoW\ScheduleWoW.toc`.
3. Restart the game (or `/reload`) and make sure ScheduleWoW is enabled in the AddOns list on the character screen.

Your guildmates need the addon too: sync only happens between players who have it installed.

## Usage

| Command | Effect |
| --- | --- |
| `/sw` or `/schedulewow` | Open / close the planner |
| `/sw help` | Open the quick guide |
| `/sw demo` | Toggle demo mode (sample guild, nothing saved or sent) |
| `/sw sync` | Force a sync with the guild |
| `/sw status` | Show what the sync relies on (your name, guild, roster, records) |
| `/sw lang en` \| `fr` \| `auto` | Force the addon language (auto follows your game client); `/reload` to apply everywhere |
| `/sw debug` | Toggle sync diagnostics in chat (every frame sent/received, and why a record is ignored) |
| `/sw relay` | Show the relay trust setting and guild ranks |
| `/sw relay guild` \| `rank <N>` \| `none` | Accept relayed data from any member, ranks 1..N only, or nobody |

The gear button in the bottom-right corner of the window opens the same relay settings and the animations toggle.

**Relay trust, in short:** data you receive directly from its author is always accepted. "Relay" means a guildmate forwarding someone else's slots or events (useful when the author is offline). By default any guild member can relay; restrict it to officers with `/sw relay rank 2`, for example.

## Compatibility

- **World of Warcraft: Forever** (Interface `16001`).
- Data is saved account-wide in the `ScheduleWoWDB` saved variable, kept separate for each guild.
- Addon messages stay under the 255-byte limit and are throttled, so the addon is safe to use in large guilds.

## Development

The addon is plain Lua with no external libraries. An out-of-game test suite simulates several clients exchanging real addon messages (sync, merge, permissions, packet size limits, UI smoke tests):

```sh
lua tests/test_sync.lua   # Lua 5.1, LuaJIT or Lua 5.3/5.4
```

Bug reports and suggestions are welcome in [Issues](../../issues). For a Lua error, please run `/console scriptErrors 1` and paste the full error text.

## License

[MIT](LICENSE)

---

## En français

**ScheduleWoW** est un planning de disponibilités et d'événements de guilde pour **World of Warcraft: Forever**.

- Chacun indique ses créneaux sur une grille de la semaine (glisser pour créer, déplacer, redimensionner), avec ses rôles, ce qu'il veut faire (XP, donjons, raids) et une note.
- Un léger fond montre quand les membres de la guilde sont dispos, et un cadre vert signale les moments où un groupe complet (tank, heal, 3 DPS) est possible ; un clic filtre la liste et permet d'inviter ou d'envoyer un MP.
- Les organisateurs créent des événements (un ou plusieurs donjons ou raids au choix, ou un titre libre), et plusieurs événements peuvent avoir lieu en même temps ; les membres s'inscrivent (Inscrit / Peut-être / Absent) avec leur rôle, et l'organisateur invite tous les inscrits en un clic (passage en raid automatique).
- Tout se synchronise entre membres de la guilde via le canal d'addon : pas de site, pas de bot.

**Installation :** télécharge le zip dans [Releases](../../releases), extrais-le dans `World of Warcraft\_forever_\Interface\AddOns\` (tu dois avoir `AddOns\ScheduleWoW\ScheduleWoW.toc`), puis relance le jeu. Tes coéquipiers doivent aussi avoir l'addon.

**Commandes :** `/sw` ouvre le planning, `/sw help` (ou le bouton **?**) affiche le guide rapide, `/sw demo` affiche une guilde fictive pour tester seul (rien n'est sauvegardé ni envoyé), `/sw sync` force la synchro, `/sw relay` règle la confiance accordée aux relais.

L'addon est entièrement traduit en français et suit la langue de ton client ; `/sw lang fr` ou `/sw lang en` force la langue (`/sw lang auto` pour revenir à celle du jeu).
