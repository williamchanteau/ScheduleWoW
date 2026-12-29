<p align="center"><img src="docs/logo.png" width="128" alt="ScheduleWoW logo"></p>

<h1 align="center">ScheduleWoW</h1>

<p align="center">
  <b>Guild availability planner and event sign-ups for World of Warcraft: Forever.</b><br>
  <a href="https://www.curseforge.com/wow/addons/schedulewow"><img src="https://img.shields.io/badge/CurseForge-ScheduleWoW-F16436?logo=curseforge&logoColor=white" alt="CurseForge"></a>
  <a href="../../releases/latest"><img src="https://img.shields.io/badge/version-1.2.0-2f6fb5" alt="Version 1.2.0"></a>
</p>

Stop asking "who's on tonight?" in guild chat. Everyone paints the hours they can play on a shared week grid, so you see at a glance when a full group is around. Organizers post a dungeon, a raid or any custom event, guildmates sign up with their role, and the organizer invites everyone in one click.

Everything syncs between guildmates through the addon channel: **no website, no Discord bot, no account.**

![Availability tab](docs/screenshots/availability.png)

> **New here?** Click the **?** button (bottom-right) or type `/sw help` for a five-step guide.
> **Try it solo:** `/sw demo` fills the planner with a sample guild. Nothing is saved or sent; type `/sw demo` again to leave.

## Features

### 📅 Availability
- **Week grid** (Monday to Sunday, 15-minute steps): drag to add a slot, drag it to move it (even to another day), drag its edges to resize. Or click **+ Add Slot**.
- Each slot says **who you can play** (Tank / Heal / DPS), **what you want to do** (leveling, dungeons, raids, specific instances) and a short note.
- **Guild heatmap**: shaded columns show when guildmates are available. A teal outline appears when a **full group** can be formed (5, 10 or 20 players). Filter by role, activity and level.
- Click a shaded area to list those players, see who is **online** or **already in your group**, and invite or whisper them straight away.
- Right-click your slots to edit, **duplicate to tomorrow or to next week**, or delete (with Undo).

### ⚔️ Events
- Create an event for **one or several dungeons or raids** (up to 4, decided on the spot), **any raid / any dungeon** (decide later), or a custom title. Several events can run at the same time.
- Guildmates sign up as **Signed up / Maybe / Absent** with their role(s). Live role counts, a fill bar, and online / in-group badges on the roster.
- **Level range** of the chosen dungeons on every event, with a clear sign of whether your level fits. Signing up below it asks for a confirmation, and the roster marks players outside the range.
- **Organizer validation & wanted classes (optional):** enable **Organizer validates roster** so sign-ups start as **Pending** until the creator confirms them (no more first-come, first-served), and tag wanted faction classes for the run.
- **Invite all signed up** (or **Invite confirmed** on validated events) in one click: offline players are skipped, a 5-player dungeon is never turned into a raid, raids are converted automatically when needed.
- **Announce in /g** in one click, or **copy for Discord** with timestamps that show in each reader's own timezone.
- **Reminders and alerts**, only visible to you: a message and a sound 15 minutes before an event you signed up for, a message when the organizer moves or cancels it, and one line at login with the events ahead and those waiting for your answer (`/sw recap` hides that line). Each has its checkbox in Settings.
- The event detail shows the instance's artwork (Forever loading screens, classic Encounter Journal paintings).

### ✨ Comfort
- English and French (follows your game, or pick it in Settings), 24h or 12h clock, window scale, optional animations.
- Minimap button (right-click for a quick menu), a key binding, and a **Planner** button on the Group Finder and Guild windows.
- Gold markers on the availability grid show already scheduled events.

## Screenshots

| Availability | Events & sign-ups |
| --- | --- |
| ![Availability](docs/screenshots/availability.png) | ![Events](docs/screenshots/events.png) |
| **Slot editor** | **Create an event** |
| ![Slot editor](docs/screenshots/editor.png) | ![Create event](docs/screenshots/create-event.png) |

## Installation

**CurseForge (recommended):** install [ScheduleWoW](https://www.curseforge.com/wow/addons/schedulewow) from the CurseForge app; updates come automatically.

**Manual:**
1. Download the latest `ScheduleWoW-vX.Y.Z.zip` from [Releases](../../releases/latest) (not the green "Code" button).
2. Extract it into `World of Warcraft\_forever_\Interface\AddOns\` so that you get `...\AddOns\ScheduleWoW\ScheduleWoW.toc`.
3. Restart the game and check that ScheduleWoW is enabled in the AddOns list.

Your guildmates need the addon too: data is shared only between players who have it.

## Commands

| Command | Effect |
| --- | --- |
| `/sw` or `/schedulewow` | Open / close the planner |
| `/sw help` | Quick guide |
| `/sw demo` | Demo mode with a sample guild (nothing saved or sent) |
| `/sw sync` | Sync with the guild now |
| `/sw minimap` | Show / hide the minimap button |
| `/sw recap` | Show / hide the events line at login |
| `/sw lang en` \| `fr` \| `auto` | Addon language (`auto` follows your game) |
| `/sw relay` | Relay trust settings (see below) |
| `/sw status` | What the sync relies on (name, guild, roster, records) |
| `/sw debug` | Sync diagnostics in chat |

The ⚙ gear button (bottom-right) gathers the same settings: relay trust, animations, event alerts, minimap button, window scale, language, Sync now and demo mode.

## How sync works (and why it is safe)

- Each player's slots, events and sign-ups are sent to the guild through WoW's addon channel. Players who were offline catch up from whoever is online when they log in.
- Data received **directly from its author** is always accepted; nobody can edit or delete someone else's slots, events or sign-ups.
- A **relay** is a guildmate forwarding someone else's data while that person is offline. Only guild members can be relayed, with strict size and validity checks. Restrict relays to officers with `/sw relay rank 2`, or turn them off with `/sw relay none`.
- Messages stay under WoW's 255-byte limit, are throttled and pause during combat, so the addon is safe in large guilds.

See [SECURITY.md](SECURITY.md) for the trust model and how to report a vulnerability.

## Compatibility

- **World of Warcraft: Forever** (Interface `16001`).
- Saved account-wide in `ScheduleWoWDB`, kept separate for each guild.
- Works with guildmates still on older versions (0.4 and later).

## Development

Plain Lua 5.1, no external libraries. An out-of-game test suite simulates several clients exchanging real addon messages (sync, permissions, packet limits, security, UI smoke tests):

```sh
lua5.1 tests/test_sync.lua    # test suite
python3 tools/package.py      # builds dist/ScheduleWoW-<version>.zip
```

Bug reports and ideas are welcome in [Issues](../../issues). For a Lua error, run `/console scriptErrors 1` and paste the full error text. See [CHANGELOG.md](CHANGELOG.md) for what's new.

## License

[MIT](LICENSE)

---

## 🇫🇷 En français

**ScheduleWoW** est un planning de disponibilités et d'événements de guilde pour **World of Warcraft: Forever**. Fini les « qui est là ce soir ? » en canal de guilde.

- **Dispos** : chacun peint ses créneaux sur une grille de la semaine (glisser pour créer, déplacer, redimensionner) avec ses rôles, ce qu'il veut faire (XP, donjons, raids) et une note. La heatmap montre quand la guilde est là, et un contour cyan signale qu'un groupe complet (5, 10 ou 20 joueurs) est possible.
- **Événements** : un ou plusieurs donjons ou raids, « n'importe quel raid / donjon » (à définir), ou un titre libre. Inscription Inscrit / Peut-être / Absent avec son rôle, option **Validation par l'organisateur** (Confirmé / En attente) et **classes recherchées**, et invitation en un clic (un donjon à 5 n'est jamais passé en raid).
- **Rappels et alertes**, visibles par toi seul : un message et un son 15 minutes avant un événement où tu es inscrit, un message s'il est déplacé ou annulé, et une ligne à la connexion avec les événements à venir (`/sw recap` la masque). Chacun a sa case dans les réglages.
- **Partage** : annonce en `/g` en un clic, ou copie pour Discord avec des heures adaptées au fuseau de chacun.
- **Synchro** entre membres de la guilde via le canal d'addon : pas de site, pas de bot, pas de compte.

**Installation :** via [CurseForge](https://www.curseforge.com/wow/addons/schedulewow) (recommandé), ou télécharge le zip dans [Releases](../../releases/latest) et extrais-le dans `World of Warcraft\_forever_\Interface\AddOns\`. Tes coéquipiers doivent aussi avoir l'addon.

**Commandes :** `/sw` ouvre le planning, `/sw help` affiche le guide rapide, `/sw demo` montre une guilde fictive (rien n'est sauvegardé ni envoyé), `/sw sync` force la synchro, `/sw minimap` affiche/masque le bouton minimap, `/sw recap` affiche/masque la ligne de connexion, `/sw relay` règle la confiance accordée aux relais, `/sw lang fr` | `en` | `auto` choisit la langue.
