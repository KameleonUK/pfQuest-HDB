# Compatibility

| Component | In this edition |
| --- | --- |
| **ClassicAPI** | **Required.** Without it, pfQuest and pfQuest-turtle stay off and print a message at login. |
| **HearthDB** | **Required.** It opens the quest database. |
| pfQuest-turtle | Part of the same download. It holds the quest database and adds Turtle WoW's quests and maps. Keep both addons on the same release. |
| Other editions of pfQuest | Don't mix them with this one. Replace both folders together. |

If the installed ClassicAPI is too old, the login message lists the functions that are missing. Updating the DLL fixes it. Type `/db api` in the game to see what pfQuest detected.

The [original edition](https://github.com/rivi-s/pfQuest-HDB) works without ClassicAPI.
