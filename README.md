# pfQuest-HDB

> **ClassicAPI edition.** This is a fork of [rivi-s/pfQuest-HDB](https://github.com/rivi-s/pfQuest-HDB) that requires the [ClassicAPI](https://github.com/brues-code/ClassicAPI) DLL as well as HearthDB. `main` mirrors upstream; the changes are on the `classicapi` branch. Please report problems with this edition here, not to the original author.

pfQuest maps, tracker, journal, browser, and gathering tracking with an English SQLite database supplied through HearthDB.

HDB requests data as needed instead of loading the full gameplay database into Lua at login. Queries run asynchronously, but result decoding, map work, and garbage collection can still cause pauses. First-time results may arrive after a short delay and are cached for the session.

## Install

You need a 1.12.1 client with the [ClassicAPI](https://github.com/brues-code/ClassicAPI) and [HearthDB](https://github.com/rivi-s/HearthDB) DLLs. Neither is included.

1. Download the zip from the **[latest release of this edition](https://github.com/KameleonUK/pfQuest-turtle-HDB/releases)**. It contains both addons and the ready-made SQLite database. GitHub's own source archives don't contain the database.
2. Close the game. Delete the old `pfQuest` and `pfQuest-turtle` folders from `Interface/AddOns` and extract the zip there. Your settings in `WTF` are kept.
3. Start the game and type `/pfqhdb` to check that the database opened.

Don't install the original edition's packages over this one.

Read the [setup, updating, troubleshooting, and hitch-capture guide](https://github.com/rivi-s/pfQuest-HDB/blob/main/SUPPORT.md). The [regular edition](https://github.com/rivi-s/pfQuest) uses Lua data and needs no HearthDB DLL.

## Features and reports

Quest objectives and turn-ins appear on the world map and minimap. Settings are under Game Menu > AddOn Options > pfQuest (or `/db config`). Use `/way 45 62` or Ctrl+click on the map to set a waypoint, `/db show` for the browser, `/db journal` for the journal, and `/pfqhdb` for provider status.

[Report an issue](https://github.com/rivi-s/pfQuest-HDB/issues) with addon/DLL versions, quest or entity ID, character level/faction, map name, coordinates, and whether the problem affects an offer, objective, or turn-in. Use the [report checklist](https://github.com/rivi-s/pfQuest-HDB/blob/main/SUPPORT.md#report-a-problem) for details.

## Project status

Maintenance focuses on occasional database corrections and reported bugs. Updates have no fixed schedule. Compatibility with Raven's Classic Era 1.14 client is unverified; work on that port is paused. These packages target the existing 1.12 client.

## Build from source

Generated SQLite files belong in install bundles, not source history. See [HDB.md](HDB.md) and [provider build details](provider/README.md) for database generation and layout.

## Credits

Original pfQuest authors: Shagu and txtsd. Original Turtle extension: Shagu, with contributors listed in the addon TOC. Rivi maintains these forks and contributes features, database corrections, and HearthDB integration.
