# Security

ScheduleWoW exchanges data with guildmates through WoW addon messages. If you find a way for another player to crash the addon, corrupt or spoof someone else's slots, events or check-ins, or make it send excessive traffic, please report it privately:

- Use **GitHub → Security → Report a vulnerability** on this repository (private advisory), or
- open an issue that only says you have a security report, without details, and you will be contacted.

Please include the addon version, the steps or messages involved, and the Lua error text if any. Normal bugs can go straight to [Issues](../../issues).

## Trust model

- **Direct messages (`GUILD` / `WHISPER`)** are server-authenticated by WoW: the sender must match the record's author, and whispers are accepted only from members listed in your loaded guild roster.
- **Relays (`WHISPER` during sync)** carry offline guildmates' records without cryptographic signatures (WoW Lua provides none). Relayed records are restricted to guild members, bounded by per-author/guild quotas and a 5-minute future revision cap, and relay trust can be restricted to officers (`/sw relay rank <N>`) or disabled (`/sw relay none`).
