# Macroprocessor Standard Library

A Factorio mod: programs for the Library of [Macroprocessor](https://github.com/tekinozbek/macroprocessor).

The rules, Factorio notes and release steps shared by all mods are in `../AGENTS.md`. Read that file too.

## Golden Rule

**Never break players' programs.** Once a version is released, we have to live with it: a program that works
today must work the same with every later version.

- Players get the newest version when they edit their code and press Run. So don't rename or remove a program,
  function or parameter, and don't change a default, a result, an error or what a function does. New parameters
  go at the end and have a default that keeps the old behavior.
- **Never change what `std.network` puts on the wire.** A processor keeps its own copy of the program, so old and
  new versions talk to each other. Tests pin it, and the comment at the top of the program says how it can grow.
- **Add tests to the in-game test board, to make sure existing programs don't break.** Do this for every new
  function, changed behavior or bug fix that a program can notice. The test programs are in `tests/ingame/`: add
  to the one that fits, or make a new one. `tests/ingame/make_board.py` explains how the board works. Don't change
  what the tests already there expect, unless the user agrees.
- Think hard before you add something for players, because it stays forever. When in doubt, leave it out: it
  can be added later, but not taken away.
- If a change might break a program, say so and ask the user first. When a test that pins names or the wire fails,
  don't change what it expects without asking.

## Rules for the programs

- A function has to save real work. Don't add one that only gives a builtin another name.
- Keep them fast: a processor runs 32 steps per tick by default. Use whole wires and builtins such as
  `sum(...)`, not loops, where you can.
- Names that start with `_` are not for players.
- The comments are the help. `help(std.network)` shows the one at the top of the program, with an example, and
  `help(std.network.send)` the one right above `def send`. The first line of each is also in a list, so it says
  what the program or function does. Every function for players needs one.

## Code

- `programs/*.lua`: the programs. Each file returns the text of one.
- `data.lua`: gives them to Macroprocessor. `docs/library-mods.md` in its repo explains how.
- `locale/`: the name and the texts of the mod.

## Testing

Both need the `macroprocessor` repo next to this one. Run them after every change:

- `lua tests/run.lua` tests the programs on Macroprocessor's own code, outside the game. It takes half a minute.
  `tests/receive.lua` is a part of it: everything about receiving messages. `tests/help.lua` tests the
  help, and `tests/board.lua` runs the programs of the in-game test board.
  `lua tests/run.lua ../macroprocessor 1 6` runs only part 1 of 6, so that the parts can run at the same time.
- `bash tests/game.sh` tests the mod in the real game, without a window and without touching your own saves,
  mods or settings. One run builds processors with radars in both modes, saves the map and checks them after
  loading. The second opens the editor as a player would, on `tests/player.zip`, an empty map that has one. The
  third pastes the in-game test board and waits until all lamps are green. It needs Python 3.

GitHub runs both on every push, with the `experimental` branch of Macroprocessor.

## Code reviews

Compare each change with the comments in the program, the tables in `README.md` and the texts
in `locale/`. They all describe the same functions.

## Releasing

Before the shared release steps, run `python tests/ingame/make_board.py`, then ask the user to run the in-game test
board on the build, in a save made for testing. The board sends on Universe channels (weapons and armor), which
the radars in a normal save may use too.

1. Paste `tests/ingame/blueprint.txt`, connect power (about 5 MW) and wait for the right-hand lamp to turn green.
2. Paste `tests/ingame/blueprint_planets.txt` on two planets. Both lamps must turn green.
3. Save, load and check that the lamps are still green.

The blueprints are built files and not in git.
