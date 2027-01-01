# PrestigeUI

> [!IMPORTANT]
> **Requirements**
> - **Client:** Ashita v4 (built against 4.16's libraries; also runs on VanaCore through its Ashita add-on support)
> - **Server:** the **Prestige** mod is required — [redhairss/xi-prestige](https://github.com/redhairss/xi-prestige) 0.9.0 or newer installed and enabled on your server (0.7.0+ works without the job-group cards). This add-on is only a GUI for that mod; it does nothing without it.
> - **Install:** copy the `PrestigeUI` folder into `Ashita\addons\PrestigeUI`, then `/addon load PrestigeUI`. Keep it loaded in your boot script to keep it between sessions.
> - **Optional:** none. Mistglass is **not** required.

A compact, non-interactive page for the Prestige server mod, drawn in the glass style of Mistglass.

## What it does

- **Shows itself when you talk to Emeritus**, the Prestige NPC (the add-on watches for his dialogue/menu and also opens on the server's own "My progress" page). It closes again 20 seconds after your last talk packet.
- **A compact card**, not a full-screen overlay: every job's level, rank stars and bonus, the job-group steps (Prestige 0.9.0), your stars, Battle Marks, your record and what the next rank needs, plus your chosen job's bonus ladder and capstone.
- **Close it any way you like:** **Escape**, the small **x** button at the top-right of the card, or `/pui`.
- **Banners** for a new rank, a finished run and a new group step.
- **No interaction needed:** no clicking, no keys captured, no mouse blocking. It asks the Prestige mod the same way Mistglass does (`!prestige mg` / `mgfull`, answered with hidden `[MG:P]` lines) and keeps those lines out of your chat.

## Commands

| Command | Does |
|---|---|
| `/pui` or `/prestigeui` | open / close the page yourself |
| `/pui refresh` | ask the server again |
| `/pui close` | close it |

## Install

1. Copy the `PrestigeUI` folder to `Ashita\addons\PrestigeUI` (it contains `PrestigeUI.lua`, `ui.lua`, `art\`, `fonts\`).
2. In game: `/addon load PrestigeUI`.
3. To load it automatically, add `/addon load PrestigeUI` to your Ashita boot script (load it before any chat-replacing add-on so the hidden `[MG:P]` lines stay hidden there too).

## Notes on the hidden protocol

Prestige answers `!prestige mg` with `[MG:P]` chat lines. With 22+ jobs (optional jobs, or the Altonis Time Mage) the
single `R` status line is longer than FFXI's 129-byte chat text, so its tail (main job, marks, run rates) gets cut off.
This add-on covers that: it takes the main job from the client, fills the defaults, and if the server has the split
(`R` + `R2` line) uses the extra line for exact marks and rates. On a stock server Battle Marks and exact EXP-rate text
may therefore be hidden; everything else works from the stock mod.

## Credits

- **Prestige** — the mod this add-on is a GUI for, its protocol, text and numbers: [redhairss/xi-prestige](https://github.com/redhairss/xi-prestige) by redhairss (GPL-3.0). All credit for the game system belongs there.
- **Mistglass** — the original Prestige page design, glass pictures (`art/glass/*.png`), Mistglass Sans lettering (`fonts/MistglassSans-*.ttf`) and the approach of reading `[MG:P]` lines: [redhairss/mistglass](https://github.com/redhairss/mistglass) by redhairss and Mistglass contributors (GPL-3.0; fonts under SIL OFL 1.1, see `fonts/OFL.txt`). This add-on is a compact standalone fork of that page, not the full Mistglass interface.
- **This add-on**: KoikazeJunsei. GPL-3.0 (see `LICENSE`). Not affiliated with or endorsed by redhairss or Square Enix.

FINAL FANTASY is a trademark of Square Enix Holdings Co., Ltd. This is a fan project.
