# Hero Quick Switch

A mod for [Dungeon Rampage Haxe](https://github.com/Tutez64/Dungeon-Rampage-Haxe), made from [DRH-Mods-Template](https://github.com/Tutez64/DRH-Mods-Template).

<!-- drh:show -->
Two presets, each a hero and a friend, on a small board you can move and hide:

- **Carry** (key 5) and **Switch** (key 6): each switches to its hero, then joins its friend's dungeon. In town and on a dungeon's results screen it goes straight there. On a dungeon floor it leaves first, then switches and joins, in about a second.
- From floor 2 of an Ultimate Rampage both keys do nothing, so a slip of the finger never loses your run.
- Click a hero to choose among the game's heroes, with their level and ascension (locked ones are gray).
- Click a friend to choose among your online friends: Steam picture and current hero, where they are, a search box, A-Z or Z-A, a scroll bar.
- Key 4 or the red X hides the board; drag its title to move it. Keys can be changed on the CONTROLS page, and the board shows them.

Only what you could click yourself, one step at a time: the Tavern's hero switch, the dungeon's exit button and the friend list's join. A full dungeon refuses the join, as it does by hand.
<!-- /drh:show -->

## Changelog

### 1.1.1

- Fixed: switching from a dungeon could leave the game stuck on its loading screen, often after a few switches.
- A key held or pressed again while busy no longer fills the game log with the same message.

### 1.1.0

- Carry now also works on a dungeon floor: it leaves, switches and joins, like Switch.
- Both keys do nothing from floor 2 of an Ultimate Rampage, so the run is never lost by mistake.
- From the town, the join waits for the game's maintenance check, like the friend list's Join (at most 3 seconds).
- The board follows the mouse exactly when you drag it, on any screen size.

### 1.0.0

- First release.
