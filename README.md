# pfQuest, ClassicAPI edition

A quest helper for World of Warcraft 1.12.1: quest markers on the map and minimap, routes with a direction arrow, a quest tracker, a journal and a searchable database.

This is the base addon. It works together with **[pfQuest-turtle](https://github.com/KameleonUK/pfQuest-turtle-HDB)**, which comes in the same download and holds the quest database. It is a fork of [rivi-s/pfQuest-HDB](https://github.com/rivi-s/pfQuest-HDB), rebuilt on the ClassicAPI DLL.

## Requirements

**This edition does not work without ClassicAPI.** You need:

| Requirement | Notes |
| --- | --- |
| World of Warcraft 1.12.1 client | Made for Turtle WoW |
| **[ClassicAPI](https://github.com/brues-code/ClassicAPI)** DLL | Use a recent version. If a function is missing, the addon stays off and lists what it needs at login. |
| [HearthDB](https://github.com/rivi-s/HearthDB) DLL | Opens the quest database |

Neither DLL is included. If you don't want to use ClassicAPI, use the original edition: [pfQuest-HDB](https://github.com/rivi-s/pfQuest-HDB) and [pfQuest-turtle-HDB](https://github.com/rivi-s/pfQuest-turtle-HDB).

## Install

1. Download the zip from the **[latest release](https://github.com/KameleonUK/pfQuest-turtle-HDB/releases)**. It contains pfQuest, pfQuest-turtle and the ready-made database. GitHub's "Download ZIP" button and source archives don't contain the database.
2. Close the game. Delete the old `pfQuest` and `pfQuest-turtle` folders from `Interface/AddOns` and extract the zip there. Your settings in `WTF` are kept.
3. Start the game and type `/pfqhdb` to check that the database opened.

Don't install the original edition's packages over this one. If something doesn't work, see the [troubleshooting guide](https://github.com/KameleonUK/pfQuest-HDB/blob/classicapi/SUPPORT.md).

## What this edition adds and improves

### Waypoints and the arrow
- Set a waypoint with `/way 45 62`, `/way Duskwood 45 62`, Ctrl+click on the map, or by clicking a map link in chat.
- The arrow leads to it, shows the distance in yards, and also works from a neighboring zone.
- Share a waypoint in chat with `/way share`.
- Ask a city guard for directions and the arrow leads you there.
- The arrow and the minimap markers keep working while you browse another map.

### Quests and objectives
- Quests, objectives, creatures and objects are recognized by ID. This fixes mix-ups between quests, creatures or objects that share a name.
- On Turtle WoW, the server's list of completed quests is added to your history. Nothing is removed from it.
- The quest log's Show button opens the zone with the quest's objectives and briefly highlights its markers.
- Tooltips on the tracker and map icons show which nearby group members are on the same quest, even if they don't use pfQuest.

### Settings and interface
- All settings are in **Game Menu > AddOn Options > pfQuest**. They apply as you change them and can be found with the window's search.
- Explored areas and visited cities are remembered between sessions.
- Missing item names and colors in the database browser are requested from the server.
- Right-click the minimap button to open the settings.

For automatic questing, nameplate icons and party features, see [pfQuest-turtle](https://github.com/KameleonUK/pfQuest-turtle-HDB#what-this-edition-adds-and-improves).

## Commands

| Command | What it does |
| --- | --- |
| `/db config` | Opens the settings |
| `/db show` | Opens the database browser |
| `/db journal` | Opens the quest journal |
| `/db query` | Adds the server's completed quests to your history (Turtle WoW) |
| `/way` | Lists the waypoint commands |
| `/db` | Lists all commands |
| `/db debug` | Lists the troubleshooting commands |

## Report a problem

[Open an issue](https://github.com/KameleonUK/pfQuest-HDB/issues) and say what you expected and what happened. Include the quest or creature name, the map and coordinates, and any error text. The [support guide](https://github.com/KameleonUK/pfQuest-HDB/blob/classicapi/SUPPORT.md#report-a-problem) lists what else helps.

## Development

The `classicapi` branch holds this edition, and `main` mirrors the original project. The database file isn't in the source; see [HDB.md](HDB.md) and the [provider notes](provider/README.md) for how it is built.

## Credits

pfQuest was created by Shagu and txtsd, and the Turtle extension by Shagu and the contributors listed in its TOC file. Rivi maintains the [HearthDB edition](https://github.com/rivi-s/pfQuest-HDB) this one is based on, including its database. Heallios maintains the ClassicAPI edition. Please don't report problems with this edition to the original authors.

Released under the [MIT License](LICENSE).
