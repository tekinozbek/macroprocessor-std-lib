#!/usr/bin/env python3
"""Builds the in-game test board: a blueprint you paste into a game to check a build before a
release. Needs only Python 3.

    python tests/ingame/make_board.py      # writes blueprint.txt and blueprint_planets.txt

blueprint.txt has one column for each test program in this folder (01_*.py, 02_*.py, ...). On the
left is the processor with the test, with a lamp above it. Next to it are its helpers (helpers/*.py),
and below them two radars, so the messages go by radar. A lamp is yellow while its test runs, then
green when it passed or red when it failed. If it stays yellow, the test stopped with an error or a
helper doesn't answer: open the processors to see why. The processor on the far right is the summary:
its lamp is green when all tests passed.

blueprint_planets.txt is one processor with a radar. Paste it on two planets: both lamps turn green
when the two hear each other.

To use one: import it as a blueprint, paste it, and connect one of its poles to power. The radars of
the big board need about 5 MW. The programs are in the blueprint and start as soon as the processors
are built. They import std.network from the mod in the game, so they test the build that is installed.

The radars are in Universe mode, and every test has its own channel: a weapon or an armor. Those are
normal channels, so a radar of the player on one of them hears the tests, and can disturb them. Use a save
of its own for the board. Paste each board only once on a map (the one for planets twice), because two
copies would disturb each other.

Lines that start with "#@" in a test say what it needs:
    #@ channel ITEM                     the channel of its radars
    #@ helper NAME [KEY=text] [left] [both-wires]
                                        a helper. {KEY} in its program becomes the text. It is on the
                                        right radar, or on the test's own (left). With both-wires, its
                                        green input and output are on the radar too.
    #@ red SIGNAL COUNT                 a constant combinator on the network, at the right radar
    #@ green SIGNAL COUNT               ... on the test's green input
tests/run.lua reads them as well, and runs the same tests outside the game. tests/game.sh builds the
blueprints in the real game.

The blueprints are built files, so git ignores them: run this script to make them.
"""
import base64
import glob
import json
import os
import re
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
COLUMN = 8  # tiles for each test: four processors, and two radars below them

# defines.wire_connector_id
INPUT_RED, INPUT_GREEN, OUTPUT_RED, OUTPUT_GREEN = 1, 2, 3, 4
CIRCUIT_RED, CIRCUIT_GREEN, POLE_COPPER = 1, 2, 5
UNIVERSE = 2  # defines.control_behavior.radar.mode.universe
EACH = {"type": "virtual", "name": "signal-each"}
FACTORIO_VERSION = (2, 1, 28, 0)


def read(*path):
    with open(os.path.join(HERE, *path), encoding="utf-8-sig") as f:
        return f.read()


def directives(source):
    return [line.split() for line in re.findall(r"(?m)^#@ (.*)$", source)]


class Board:
    def __init__(self):
        self.entities, self.wires, self.poles = [], [], []

    def add(self, name, x, y, **fields):
        n = len(self.entities) + 1
        self.entities.append({"entity_number": n, "name": name, "position": {"x": x, "y": y}, **fields})
        return n

    def wire(self, *ends):
        self.wires.append(list(ends))

    def pole(self, x, y):
        n = self.add("medium-electric-pole", x, y)
        if self.poles:
            self.wire(self.poles[-1], POLE_COPPER, n, POLE_COPPER)
        self.poles.append(n)

    def processor(self, x, title, source):
        return self.add("macroprocessor", x, 0, tags={"macroprocessor_source": source}, player_description=title)

    def lamp(self, x, processor):
        n = self.add("small-lamp", x, -1.5, control_behavior={
            "circuit_enabled": True,
            "circuit_condition": {"first_signal": {"type": "virtual", "name": "signal-anything"},
                                  "comparator": ">", "constant": 0},
            "use_colors": True,
            "color_mode": 0,  # color_mapping: the lamp takes the colour of a colour signal
        })
        self.wire(n, CIRCUIT_GREEN, processor, OUTPUT_GREEN)

    def radar(self, x, y, channel):
        return self.add("radar", x, y, control_behavior={
            "mode": UNIVERSE, "universe_channel": {"name": channel}})

    def station(self, processor, radar, both=False):
        self.wire(processor, INPUT_RED, radar, CIRCUIT_RED)
        self.wire(processor, OUTPUT_RED, radar, CIRCUIT_RED)
        if both:
            self.wire(processor, INPUT_GREEN, radar, CIRCUIT_GREEN)
            self.wire(processor, OUTPUT_GREEN, radar, CIRCUIT_GREEN)

    def constant(self, x, y, signals):
        filters = [{"index": i + 1, "type": "virtual" if name.startswith("signal-") else "item", "name": name,
                    "quality": "normal", "comparator": "=", "count": int(count)}
                   for i, (name, count) in enumerate(signals)]
        return self.add("constant-combinator", x, y, control_behavior={
            "sections": {"sections": [{"index": 1, "filters": filters}]}})

    def blueprint(self, label, description):
        major, minor, patch, dev = FACTORIO_VERSION
        return {"blueprint": {
            "item": "blueprint", "label": label, "description": description,
            "icons": [{"index": 1, "signal": {"type": "item", "name": "macroprocessor"}},
                      {"index": 2, "signal": {"type": "item", "name": "radar"}}],
            "entities": self.entities, "wires": self.wires,
            "version": (major << 48) | (minor << 32) | (patch << 16) | dev,
        }}


def build_tests():
    board, previous = Board(), None
    tests = sorted(glob.glob(os.path.join(HERE, "[0-9][0-9]_*.py")))
    for i, path in enumerate(tests):
        name, x = os.path.splitext(os.path.basename(path))[0], COLUMN * i
        source = read(path)
        what = directives(source)
        channel = next(d[1] for d in what if d[0] == "channel")
        left, right = board.radar(x + 1.5, 3.5, channel), board.radar(x + 5.5, 3.5, channel)
        test = board.processor(x + 0.5, "Test " + name, source)
        board.station(test, left)
        board.lamp(x + 0.5, test)
        for n, d in enumerate(d for d in what if d[0] == "helper"):
            assert n < 3, name + " has more than three helpers"
            program, title = read("helpers", d[1] + ".py"), d[1]
            for option in d[2:]:
                if "=" in option:
                    key, text = option.split("=", 1)
                    program, title = program.replace("{" + key + "}", text), title + " " + text
            helper = board.processor(x + 2.5 + 2 * n, "Helper " + title + " of " + name, program)
            board.station(helper, left if "left" in d else right, "both-wires" in d)
        red = [d[1:] for d in what if d[0] == "red"]
        green = [d[1:] for d in what if d[0] == "green"]
        if red:
            board.wire(board.constant(x + 3.5, 0.5, red), CIRCUIT_RED, right, CIRCUIT_RED)
        if green:
            board.wire(board.constant(x + 3.5, -0.5, green), CIRCUIT_GREEN, test, INPUT_GREEN)
        board.pole(x + 3.5, 1.5)
        # passes the result on to the summary, without the other results coming back to the lamp
        copy = board.add("arithmetic-combinator", x + 1.5, 0, control_behavior={"arithmetic_conditions": {
            "first_signal": EACH, "second_constant": 0, "operation": "+", "output_signal": EACH}})
        board.wire(test, OUTPUT_GREEN, copy, INPUT_GREEN)
        if previous:
            board.wire(previous, OUTPUT_GREEN, copy, OUTPUT_GREEN)
        previous = copy
    x = COLUMN * len(tests)
    summary = board.processor(x + 0.5, "Test board summary", read("summary.py").replace("{tests}", str(len(tests))))
    board.lamp(x + 0.5, summary)
    board.wire(previous, OUTPUT_GREEN, summary, INPUT_GREEN)
    board.pole(x + 3.5, 1.5)
    return board.blueprint("Macroprocessor Standard Library test board",
                           "Only for a test save: it sends on Universe channels that your radars may use (weapons and armor). "
                           "Paste, connect power, wait for the right-hand lamp. Green: all tests passed.")


def build_planets():
    board, source = Board(), read("planets.py")
    p = board.processor(0.5, "Test between planets", source)
    board.station(p, board.radar(1.5, 3.5, directives(source)[0][1]))
    board.lamp(0.5, p)
    board.pole(2.5, 0.5)
    return board.blueprint("Macroprocessor Standard Library test between planets",
                           "Only for a test save: it sends on the Universe channel modular-armor. "
                           "Paste on two planets and connect power. Green: they hear each other.")


def main():
    for file, blueprint in (("blueprint.txt", build_tests()), ("blueprint_planets.txt", build_planets())):
        data = json.dumps(blueprint, separators=(",", ":")).encode("utf-8")
        text = "0" + base64.b64encode(zlib.compress(data, 9)).decode("ascii")
        with open(os.path.join(HERE, file), "w", encoding="ascii", newline="\n") as f:
            f.write(text + "\n")
        print("Wrote tests/ingame/" + file, "(" + str(len(text)), "characters)")


if __name__ == "__main__":
    main()
