# Macroprocessor Standard Library

A Factorio mod with ready-made functions for your [Macroprocessor](https://github.com/tekinozbek/macroprocessor)
programs. They are in the Library of every Macroprocessor, in all your saves, and you use them with `import`.

- Open a Macroprocessor. The programs are in the Library on the left, under **Library mods**.
- Click a program to read its code.
- Type `help(std)` in the console to see all programs, `help(std.network)` to see how one works, and
  `help(std.network.send)` for one of its functions.
- The programs are read-only. To change one, press the copy button. It puts a copy in your own list and opens it.

## std.network

Talk to other Macroprocessors by radar, on the same planet or on all planets. Everyone on a channel can send
and receive, and it takes only one wire.

```python
from std.network import send, on_receive

on_receive(lambda msg: print(msg))
send("Hello from Vulcanus")
send({"iron-plate": 500, "note": "please hurry"})
```

| Function | What it does |
|---|---|
| `send(msg, to=None, wire="red")` | Sends a message to everyone without a name, or only to the processors with the name `to`. |
| `on_receive(f, name=None, wire="red")` | Calls `f(msg)` for each message to everyone. With a `name`, only for each message to that name. |
| `wait_receive(name=None, timeout=None, wire="red")` | Waits for the next message to everyone, or with a `name` only for one to that name, and gives it back. After `timeout` ticks it gives `None`. |
| `use_signals(signals, wire="red")` | The network uses only these signals, so the rest of the wire is free. See below. |

### Connect the radar

1. Build a radar next to the Macroprocessor. It needs power.
2. Connect the **input and the output** of the Macroprocessor to the radar, all with the same red wire.
3. Do the same for the other processors.

The mode of the radar says who can hear you:

- **Surface:** everyone with a Surface radar on the same planet. This is how a new radar is set.
- **Universe:** everyone with a Universe radar and the same channel, on every planet.

A radar has one mode, so a processor that needs both uses two radars: one on the red wire, and one on the green
wire with `wire="green"`. Without radars, a plain wire between the processors works too.

### Send to one processor

Give the receiver a name. It then gets only the messages to that name, and nobody else gets those. Several
processors can have the same name.

```python
from std.network import send, on_receive

# The mall: answers questions about its stock on the green wire.
def asked(msg):
    send([msg["item"], input.green[msg["item"]]], to=msg["from"])

on_receive(asked, name="mall")
```

```python
from std.network import send, on_receive

on_receive(lambda msg: print("The mall has", msg), name="train")
send({"from": "train", "item": "iron-plate"}, to="mall")
```

To get the messages to everyone too, use both:

```python
from std.network import on_receive

on_receive(lambda msg: print("to me:", msg), name="mall")
on_receive(lambda msg: print("to everyone:", msg))
```

### Wait for a message

`on_receive` calls a function whenever a message comes in. `wait_receive` stops the program at that line until there
is one. That is handy for a question that needs an answer:

```python
from std.network import send, wait_receive

send({"from": "train", "item": "iron-plate"}, to="mall")
answer = wait_receive("train", timeout=600)     # wait 10 seconds
if answer is None:
    print("The mall doesn't answer")
else:
    print("The mall has", answer)
```

- It starts to listen at the first call. From then on, messages that come in between two calls wait in a queue. At
  most 50 can wait, then the oldest one is lost. Each name on each wire has its own queue, which stays until the
  program restarts. Messages only come in while the program waits, see [Good to know](#good-to-know).
- When the time is up, a handler that is running or a message that is being read is finished first. So
  `wait_receive` can take longer than `timeout`, and can still give you that message. A long message can take
  seconds.
- An answer that comes after the timeout is not lost either: the next `wait_receive` gives it back. If you ask many
  questions, send a number with each one, and let the answer repeat it. Then you know which question it is for.
  Don't use a new name for each question: a program keeps every name it has listened to until it restarts.
- `timeout=0` doesn't wait: it gives a message that is there already, or `None`. A loop that only does this can miss
  all messages, because the program never waits. Put a `wait(1)` in the loop, or use `timeout=1`.
- `None` always means that the time is up, because nobody can send it as a message.
- You can't use it in a function that you give to `on_receive`, `on_timer` or another `on_` function, because those
  can't wait.
- You can use both in one program. Then each of them gets every message.

### Share the radar with other signals

Normally the network needs the whole wire. If you choose its signals, you can use the same radar for other signals
too:

```python
from std.network import send, on_receive, use_signals

use_signals("ABCDEFGHIJ")               # first, before the other functions
on_receive(lambda msg: print(msg))
send("hello")
output.red["iron-plate"] = 250          # not part of the network: everyone can read it as usual
```

- Use the same signals in all processors that talk to each other. The order doesn't matter.
- Processors with **other** signals are a network of their own. So several groups can share one Surface radar
  network, without channels: one uses `"ABCDEFGHIJ"`, the other one `"KLMNOPQRST"`. No signal can be in both.
- Nothing else can use the signals you choose. Write your own outputs one by one, as above:
  `output.red = ...` and `clear(output.red)` also remove the message.
- You can also give a list of names: `use_signals(["signal-red", "A", "B", "C", "D", "E"])`.
- Use 1 signal, or 6 or more. More signals are faster. Long messages still get faster above 20 signals, but more
  than 124 don't help:

| Signals | `"hello"` | `{"iron-plate": 500, "note": "please hurry"}` |
|---|---|---|
| 1 | 3.1 seconds | 7.3 seconds |
| 6 | 1.9 seconds | 8.1 seconds |
| 10 | 0.7 seconds | 2.5 seconds |
| 20 or more | 0.7 seconds | 1.3 seconds |

**With one signal**, such as `use_signals("A")`, a message goes piece by piece, and every receiver confirms each
piece. The first piece says how many follow. The sender then waits for the receivers that confirmed the first piece. If
one of them calculates for a long time, the others wait and it doesn't lose a piece. But a processor that is calculating
when a message starts can miss that message, although the others get it. If a receiver stops in the middle, the sender goes on without it after 20 seconds. Up to 60
processors can listen on one signal.

### What you can send

- Numbers, text, `True`, `False`, and lists, tuples and dicts of them. `None` can be in a list or dict, but not a
  message of its own. There can be 100 lists, tuples and dicts inside each other. To read such a message, a
  processor needs about 100 of the 200 function calls that can be inside each other. A program that waits more than
  80 calls deep can stop with an error then.
- Long messages are sent in parts, one after the other. One text can have 100,000 bytes. Letters such as `é` take 2
  bytes, and `矿` takes 3. A whole message can have almost 50,000 whole numbers, or 400,000 bytes in several texts.
  With one signal, it can have about 16,000 whole numbers, or 130,000 bytes in several texts.
- All signals of another wire: `send(input.green)`. They arrive as a dict, such as `{"iron-plate": 500}`. Use
  `msg.get("iron-plate", 0)` for a signal that may not be there. This is the fastest way to send many amounts.
  After `use_signals` it is slower, because the signals are then sent in parts too. It is also slower if the wire
  has one of the network's own signals: `signal-clock`, `signal-number-sign`, `signal-map-marker` or
  `signal-hourglass`.

### Good to know

- **Keep messages short.** `send` first packs the message, and your program and the others on the channel wait meanwhile.
  With 32 steps per tick, a second is enough for about 200 letters (a to z) or 80 numbers in a list. A text of 2,000
  letters takes 9 seconds. If it takes more than 20 seconds, the others stop waiting, and your processor can miss their
  messages. A whole wire (`send(input.green)`) is much faster.
- **You can send at any time.** A message waits until the wire is free. If two processors start together, both
  try again a moment later. At most 50 messages can wait in a processor for each wire, with the one that is being
  sent. Then the oldest one that isn't being sent is lost.
- **A channel carries about one message a second**, for all its processors together. Long messages and slow
  receivers take more time. Use more channels if you need more.
- **Nothing else can be on the network wire**, unless you choose the signals with `use_signals`. `send` also
  replaces everything your program wrote on that output wire.
- **The network needs free time.** It works while your program waits, or after its last line. A processor that
  calculates for more than half a second without a `wait()` can miss a message.
- **Damaged messages are left out.** Every message has a check number, so the receiver notices when two messages mix
  or a part is missing. It doesn't notice every change that other signals on the same wire can make, so keep those off
  it.
- **Use names that are easy to tell apart.** Only a number made from the name is sent. Two names can have the same
  number, but by chance that is about 1 in a million for 100 names.
- **A message is only heard by those who listen.** A processor that is off, or that you build later, doesn't get
  it.
- **Don't pause a program while it sends.** Its message stays on the wire, and nobody else can send. This also happens
  after `halt()` and after an error. Press Stop or Reset on that processor to free the wire. A program that reaches its
  last line is fine: it keeps sending.
- **Your function must take the message**, also if it doesn't use it: `on_receive(lambda msg: print("hi"))`.
- **`unhook()` without a handle** also stops the network, because it removes all handlers of the program. Give it the
  handle of the one you want to remove.

## Updates

A processor keeps its own copy of the functions it uses. An update of this mod never changes a running
program. It gets the new version when you edit the program and press Run. If you remove the mod, your
programs keep running.

If you have a program of your own called `std`, then `from std import network` looks in that one. Write
`import std.network` or `from std.network import send` instead.

## License

MIT. See [`LICENSE`](LICENSE).
