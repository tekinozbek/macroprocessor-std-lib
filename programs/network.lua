return [==[
# send, on_receive, wait_receive, use_signals: talk to others by radar.
#
#   from std.network import send, on_receive
#   on_receive(lambda msg: print(msg))
#   send("hello")
#
# Connect the input and the output of the processor to a radar, all with one
# red wire. The radar's mode says who is on the channel:
#   Surface    all Surface radars on the same planet
#   Universe   all Universe radars with the same channel, on every planet
#
# Everyone can send and receive on the one wire. With wire="green" a function
# uses the green wire. Nothing else can be on the network wire, unless you
# choose the signals with use_signals.
#
# The network works while your program waits and after its last line. If it
# calculates for more than half a second without a wait(), it can miss a
# message. If it is paused, fails or calls halt() while it sends, its message
# stays on the wire and nobody else can send. Press Stop or Reset to free it.

# A message is on the wire as one or more frames, one after the other:
#   signal-clock         a random number for each message + the number of the
#                        frame (from 0), the same when it is sent again.
#                        Negative: the other signals are the message (a whole
#                        wire, always one frame)
#   signal-number-sign   a check of all the others, see _check
#   signal-map-marker    who it is for, see _address. 0: everyone
#   signal-A             the number of words in this frame, + 128 in the last
#                        one, + 256 * the number of the frame. The words are
#                        in the next _SLOTS
# signal-hourglass is not in the frame: a processor sets it to 1 while it is
# busy with a message. The sender keeps the frame until nobody is busy.
# After use_signals, the sorted signals are these four and the slots, in this
# order, and a whole wire is sent as a dict. One signal works in another way,
# see _START.
# Older programs must understand it, so never change it or these two lists.
# _HOLD, _SEEN_AFTER, _BUSY_LIMIT and when a processor is busy belong to it too.
# There is room for new things, because programs leave out what they don't know:
#   - words after the value of a message are ignored
#   - a message with another check or a new kind of value is left out
#   - so is a frame whose signal-A is negative
# A whole wire has no room: all its other signals are the message.
_ID = "signal-clock"
_CHECK = "signal-number-sign"
_TO = "signal-map-marker"
_BUSY = "signal-hourglass"
_SLOTS = (
    "signal-A signal-B signal-C signal-D signal-E signal-F signal-G " +
    "signal-H signal-I signal-J signal-K signal-L signal-M signal-N " +
    "signal-O signal-P signal-Q signal-R signal-S signal-T signal-U " +
    "signal-V signal-W signal-X signal-Y signal-Z signal-0 signal-1 " +
    "signal-2 signal-3 signal-4 signal-5 signal-6 signal-7 signal-8 " +
    "signal-9 signal-red signal-green signal-blue signal-yellow " +
    "signal-pink signal-cyan signal-white signal-grey signal-black " +
    "signal-check signal-deny signal-no-entry signal-heart signal-alert " +
    "signal-star signal-info signal-dot signal-comma signal-letter-dot " +
    "signal-exclamation-mark signal-question-mark signal-colon " +
    "signal-slash signal-apostrophe signal-quotation-mark signal-ampersand " +
    "signal-circumflex-accent signal-percent signal-plus signal-minus " +
    "signal-multiplication signal-division signal-equal signal-not-equal " +
    "signal-less-than signal-greater-than signal-less-than-or-equal-to " +
    "signal-greater-than-or-equal-to signal-left-parenthesis " +
    "signal-right-parenthesis signal-left-square-bracket " +
    "signal-right-square-bracket signal-rightwards-leftwards-arrow " +
    "signal-upwards-downwards-arrow signal-shuffle signal-left-right-arrow " +
    "signal-up-down-arrow signal-clockwise-circle-arrow " +
    "signal-anticlockwise-circle-arrow signal-input signal-output " +
    "signal-fuel signal-lightning signal-battery-full " +
    "signal-battery-mid-level signal-battery-low signal-radioactivity " +
    "signal-thermometer-blue signal-thermometer-red signal-fire " +
    "signal-explosion signal-snowflake signal-liquid signal-stack-size").split()
_CHARS = (
    "\x00\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c\x0d\x0e\x0f\x10" +
    "\x11\x12\x13\x14\x15\x16\x17\x18\x19\x1a\x1b\x1c\x1d\x1e\x1f !\"#$%&'(" +
    ")*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklm" +
    "nopqrstuvwxyz{|}~\x7f\x80\x81\x82\x83\x84\x85\x86\x87\x88\x89\x8a\x8b" +
    "\x8c\x8d\x8e\x8f\x90\x91\x92\x93\x94\x95\x96\x97\x98\x99\x9a\x9b\x9c" +
    "\x9d\x9e\x9f\xa0\xa1\xa2\xa3\xa4\xa5\xa6\xa7\xa8\xa9\xaa\xab\xac\xad" +
    "\xae\xaf\xb0\xb1\xb2\xb3\xb4\xb5\xb6\xb7\xb8\xb9\xba\xbb\xbc\xbd\xbe" +
    "\xbf\xc0\xc1\xc2\xc3\xc4\xc5\xc6\xc7\xc8\xc9\xca\xcb\xcc\xcd\xce\xcf" +
    "\xd0\xd1\xd2\xd3\xd4\xd5\xd6\xd7\xd8\xd9\xda\xdb\xdc\xdd\xde\xdf\xe0" +
    "\xe1\xe2\xe3\xe4\xe5\xe6\xe7\xe8\xe9\xea\xeb\xec\xed\xee\xef\xf0\xf1" +
    "\xf2\xf3\xf4\xf5\xf6\xf7\xf8\xf9\xfa\xfb\xfc\xfd\xfe\xff")

_HOLD = 30          # ticks a frame stays at least
_SEEN_AFTER = 4     # ticks until a sender sees its own frame, by radar too
_BUSY_LIMIT = 1200  # ticks to wait for a busy processor: it can be stopped
_MAX_QUEUE = 50
_MAX_DEPTH = 100    # lists, tuples and dicts inside each other in a message
_MAX_WORDS = 99997  # in a message: _deliver adds 3, and a list can have 100000
_stations = {}
_unread = [False]   # whether the warning about a message was shown
# random.seed() without a number makes each processor different, also when their
# programs have used the same seed. The program goes on from a seed of its own
# numbers, so those still repeat.
_after = random.randint(1, 2000000000)
random.seed()
_random = [random.randint(1, 2000000000)]
random.seed(_after)

# Makes the network use only these signals, so that the rest is free.
#
#   use_signals("ABCDEFGHIJ")        letters and digits, or a list of names:
#   use_signals(["signal-red", "A", "B", "C", "D", "E"])
#
# Use 1 signal, or 6 or more. More are faster, up to 124. With 1, up to 60
# processors can listen. Call it before the other functions, and with the same
# signals in all processors. Processors with other signals are a network of
# their own.
def use_signals(signals, wire="red"):
    if wire in _stations:
        _fail("use_signals: call it before send, on_receive and wait_receive")
    names = sorted([_name("signal-" + s if len(s) == 1 else s) for s in signals])
    if 1 != len(names) < 6:
        _fail(f"use_signals: give 1 signal, or 6 or more, not {len(names)}")
    if len(set(names)) != len(names):
        _fail("use_signals: a signal is in the list twice")
    _station(wire, names)

# Sends a message to everyone without a name, or only to the ones named to.
#
#   send("hello")
#   send({"iron-plate": 500}, to="mall")
#   send(input.green)       all signals of another wire. They arrive as a dict
#
# A message is a number, text, True, False, or a list, tuple or dict of them.
# None can be in a list or dict, but not alone. send doesn't wait until the
# message is out: that happens when the wire is free. At most 50 can wait for
# each wire, then the oldest one that isn't being sent is lost.
#
# Keep messages short. Before it goes on, send has to pack the message, and the
# others on the wire wait meanwhile. At 32 steps per tick, a second is enough
# for about 200 letters (a to z) or 80 numbers in a list. A whole wire is much
# faster, unless it has one of the network's own signals (see the README).
def send(msg, to=None, wire="red"):
    st = _station(wire)
    to = _address(to)
    if msg is None:
        _fail("send: a message can't be None, because wait_receive gives None when the time is up")
    # the others keep their messages on the wire until this is off again
    _set_busy(st, 1)
    id = 1 + (_draw() & 16383) * 65536 + (_draw() & 65535)
    frame = None
    if not st["shared"] and (type(msg) == "signals" or type(msg) == "wire_ref"):
        frame = dict(msg)
        if _ID in frame or _CHECK in frame or _TO in frame or _BUSY in frame:
            # these are the network's own: the wire is sent as a dict instead
            msg = frame
            frame = None
    if frame is not None:
        id = -id
        frame[_TO] = to
        frame[_CHECK] = _check(id, sum(frame.values()))
        frame[_ID] = id
        frames = [frame]
    else:
        words = []
        _pack(msg, words)
        if len(words) > _MAX_WORDS:
            _fail("send: the message is too long. Split it")
        frames = _frames(st, id, words, to)
    _enqueue(st, id, frames)

# Calls f(msg) for each message to everyone, or only for those to name.
#
#   on_receive(lambda msg: print(msg))     messages to everyone
#   on_receive(got, name="mall")           only messages to "mall"
#
# Use both lines to get both. f must take the message, also if it isn't used.
# Like all handlers, f can't wait. A processor never gets its own messages.
def on_receive(f, name=None, wire="red"):
    if not type(f).endswith("function"): # (or "builtin_function")
        _fail(f"on_receive: the first argument must be a function, not {repr(f)}")
    _station(wire)["handlers"].setdefault(_address(name), []).append(f)

# Waits for the next message and gives it back: one to everyone, or with a name
# only one to that name.
#
#   answer = wait_receive("train", timeout=600)
#   if answer is None: print("no answer in 10 seconds")
#
# After timeout ticks it gives None. If a handler is running at that moment, or
# a message is being read, that is finished first. So it can take longer, and
# still give that message. timeout=0 doesn't wait, so a loop with only that can
# miss all messages: put a wait(1) in it, or use timeout=1.
#
# It listens from the first call on: messages that come in between two calls
# wait in a queue of 50. Each name has a queue that stays, so don't make up a
# new name for each question: put a number in the message instead. It can't be
# used in a handler, such as the function of on_receive.
def wait_receive(name=None, timeout=None, wire="red"):
    st = _station(wire)
    key = _address(name)
    if key not in st["boxes"]:
        new = st["boxes"].setdefault(key, [])
        st["handlers"].setdefault(key, []).append(lambda msg: _keep(st, new, msg))
    box = st["boxes"][key]
    wait_until(lambda: box, timeout=timeout)
    return box.pop(0) if box else None

def _keep(st, box, msg):
    box.append(msg)
    if len(box) > _MAX_QUEUE:
        box.pop(0)
        if not st["lost"]:
            st["lost"] = True
            print("wait_receive: too many messages are waiting, the oldest ones are lost")

# The name that a wire gives a signal: "signal-A" for "virtual:signal-A@normal".
# (an unknown signal stops the program here)
def _name(s):
    label = repr(ref(input.red[s]))
    if label[-2] == "]":
        return label[label.find("[") + 2:-3]
    return "signal-" + label[-2]

def _station(wire, names=None):
    if wire != "red" and wire != "green":
        _fail(f"the wire must be \"red\" or \"green\", not {repr(wire)}")
    if wire in _stations:
        return _stations[wire]
    red = wire == "red"
    st = {"red": red, "in": ref(input.red) if red else ref(input.green), "out": ref(output.red) if red else ref(output.green),
        "shared": names is not None, "queue": [], "handlers": {}, "boxes": {}, "lost": False, "seen": [], "parts": {}, "frame": {}, "mine": 0, "mine_end": 0, "part": 0, "pumping": False, "sending": False, "since": 0, "next": 0, "window": 1,
        "busy": 0, "busy_since": None, "waiting": None, "stuck": 0, "warned": False}
    if names is None:
        names = [_ID, _CHECK, _TO, _BUSY] + _SLOTS
    st["one"] = len(names) == 1
    if st["one"]:
        st["id"] = names[0]
        st["slots"] = [0, 0]
    else:
        st["id"], st["check"], st["to"], st["busy_signal"] = names[:4]
        st["slots"] = names[4:124]
    w = st["in"]
    _stations[wire] = st
    if st["one"]:
        st["low"] = st["ack"] = st["heard"] = 0
        st["message"] = None
        st["count"] = st["acks_before"] = st["busy_before"] = 0
        on_change_f = lambda: _receive_one(st)
    else:
        on_change_f = lambda: _receive(st)
    on_signal(st["id"], w, on_change_f)
    # one that is there already
    on_neq(st["id"], 0, w, lambda sig, v, h: [unhook(h), on_change_f()])
    return st

def _draw():
    _random[0] = _random[0] * 1664525 + 1013904223
    return _random[0] >> 12

# The frames, or the pieces for one signal, of a message.
def _frames(st, id, words, to):
    frames = []
    if st["one"]:
        words = [id, _check(id, sum(words) + to), to] + words
        if len(words) >= 32768:
            _fail("send: the message is too long for one signal. Split it, or use 6 signals or more")
        frames.append(_START << 16 | 2 * len(words))
        for w in words:
            n = len(frames) - 1
            frames.append(1 + n % 14 << 16 | w >> 16 & 65535)
            frames.append(1 + (n + 1) % 14 << 16 | w & 65535)
        words = []
    slots = st["slots"]
    size = len(slots) - 1
    for i in range(0, len(words), size):
        part = words[i:i + size]
        n = len(frames)
        part.insert(0, len(part) + (128 if i + size >= len(words) else 0) + 256 * n)
        frame = dict(zip(slots, part))
        frame[st["to"]] = to
        frame[st["check"]] = _check(id + n, sum(part) + to)
        frame[st["id"]] = id + n
        frames.append(frame)
    return frames

def _enqueue(st, id, frames):
    queue = st["queue"]
    queue.append((id, frames))
    if len(queue) > _MAX_QUEUE:
        # the first one stays if a part of it is sent already
        queue.pop(1 if st["sending"] or st["part"] > 0 else 0)
        print("send: too many messages are waiting, the oldest one is lost")
    if not st["pumping"]:
        st["pumping"] = True
        now = tick()
        if not 0 <= st["next"] - now <= 1000:
            # long ago. (tick() turns negative after 2147483647, so only the
            # difference of two ticks says which one is later)
            st["next"] = now
        on_timer(2, (lambda h: _pump_one(st, h)) if st["one"] else (lambda h: _pump(st, h)))

# 0 for everyone, or a number made from the name
def _address(name):
    if name is None:
        return 0
    if type(name) != "str":
        _fail(f"a name must be text, not {repr(name)}")
    n = 7
    for c in name:
        n = n * 16777619 + _CHARS.find(c)
    return n if n != 0 else 1

# A mistake in the program that uses this. An assert alone only pauses, and Run
# would go on after it. The others don't wait for this processor meanwhile.
def _fail(text):
    for st in _stations.values():
        _set_busy(st, 0)
    while True:
        assert False, text

# Two messages at once are added together on the wire. The square makes sure
# that their checks don't add up to the check of the sum.
def _check(id, total):
    x = id * 73244475 ^ total * 40503
    return x * x + (x >> 7)

def _set_busy(st, busy):
    if st["busy"] != busy:
        st["busy"] = busy
        if st["one"]:
            _put_one(st)
        else:
            st["out"][st["busy_signal"]] = busy

# The wire now, in one piece: a frame is only read from one tick.
def _snapshot(st):
    if st["red"]:
        return input.red
    return input.green

def _put(st, frame):
    if st["shared"]:
        # keep what the program itself has on this wire
        old = st["frame"]
        st["frame"] = frame
        frame = dict(frame)
        for s, v in dict(st["out"]).items():
            if s not in old and s not in frame and s != st["busy_signal"]:
                frame[s] = v
    if st["red"]:
        output.red = frame
    else:
        output.green = frame
    st["busy"] = 0

# Is another processor busy? One that never finishes is left out after a while.
def _others_busy(st, busy):
    if busy <= st["stuck"]:
        st["stuck"] = max(busy, 0)
        st["busy_since"] = None
        return False
    if st["busy_since"] is None:
        st["busy_since"] = tick()
    elif tick() - st["busy_since"] > _BUSY_LIMIT:
        st["stuck"] = busy
    return True

# Runs while there is something to send.
def _pump(st, h):
    now = tick()
    if st["busy"]:
        # first take what is on the wire: its sender goes on when this is off
        _receive(st)
        _set_busy(st, 0)
        if st["next"] - now < _SEEN_AFTER:
            st["next"] = now + _SEEN_AFTER
        return
    queue = st["queue"]
    id = int(st["in"][st["id"]])
    if st["sending"]:
        waited = now - st["since"]
        if waited < _SEEN_AFTER:
            return
        if id != st["mine"] + st["part"]:
            # another one started too: both stop, and try again at different times
            _put(st, {})
            st["sending"] = False
            st["window"] = min(st["window"] * 2, 32)
            _later(st, now)
            if id == 0 and not st["warned"]:
                st["warned"] = True
                print("send: the message isn't on this processor's input. Connect its input and output to the radar with the same wire")
        elif waited >= _HOLD and not _others_busy(st, int(st["in"][st["busy_signal"]])):
            if _read(st) is None:
                print("send: nobody can read this message. Is something else using the network's signals?")
            frames = queue[0][1]
            if st["part"] + 1 < len(frames):
                # the wire is never free in between, so nobody else starts
                st["part"] += 1
                st["since"] = now
                _put(st, frames[st["part"]])
                return
            _put(st, {})
            queue.pop(0)
            st["part"] = 0
            st["sending"] = False
            st["window"] = max(st["window"] // 2, 1)
            _later(st, now)
    elif not queue:
        st["pumping"] = False
        unhook(h)
    elif id != 0 or _others_busy(st, int(st["in"][st["busy_signal"]])):
        # start a random time after the wire is free, so that not all start at once
        _later(st, now)
        _wait_long(st, now, id != 0)
    elif now - st["next"] >= 0:
        st["mine"], frames = queue[0]
        st["mine_end"] = st["mine"] + len(frames)
        _put(st, frames[st["part"]])
        st["sending"] = True
        st["since"] = now
        st["waiting"] = None

# (messages of others don't count: a channel can be busy for a long time)
def _wait_long(st, now, sending):
    if sending:
        st["busy_since"] = None
    if st["waiting"] is None:
        st["waiting"] = now
    elif now - st["waiting"] > 3600 and not st["warned"]:
        st["warned"] = True
        print("send: the wire has been busy for a minute. Look for a sender that is paused or has stopped, or something else that uses the network's signals")

def _later(st, now):
    st["next"] = now + _SEEN_AFTER + _draw() % (st["window"] * 8)

# The frame on the wire: (id, to, its words, or a dict for a whole wire), or
# None if there is none or its check is wrong.
def _read(st):
    w = _snapshot(st)
    id = w[st["id"]]
    if id == 0:
        return None
    to = w[st["to"]]
    if id < 0:
        if st["shared"]:
            return None
        frame = dict(w)
        for s in (_ID, _CHECK, _BUSY):
            frame.pop(s, 0)
        total = sum(frame.values())
        frame.pop(_TO, 0)
    else:
        frame = [w[s] for s in st["slots"][:(w[st["slots"][0]] & 127) + 1]]
        total = sum(frame) + to
    if w[st["check"]] != _check(id, total):
        return None
    return (id, to, frame)

def _is_mine(st, id):
    return st["mine"] <= id < st["mine_end"]

def _receive(st):
    id = int(st["in"][st["id"]])
    if id == 0 or _is_mine(st, id) or id in st["seen"]:
        return
    if not st["sending"]:
        _set_busy(st, 1)
    got = _read(st)
    # (the wire can have another frame by now, also one of its own)
    if got is not None and not _is_mine(st, got[0]):
        st["waiting"] = None
        id, to, frame = got
        fs = _handlers(st, to)
        if fs:
            _got_frame(st, id, frame, fs)
    _set_busy(st, 0)

def _got_frame(st, id, frame, fs):
    seen = st["seen"]
    if id > 0:
        head = frame.pop(0)
        n = head >> 8
        first = id - n
        parts = st["parts"]
        if n == 0:
            parts[first] = []
        # a part is missing if this one started to listen too late
        if first in seen or first not in parts or len(parts[first]) != n:
            return
        parts[first].append(frame)
        if head & 128 == 0:
            if len(parts) > 8:
                parts.pop(parts.keys()[0])
            return
        # (version 0.1.0 could send a few words too many. All frames but the last are full)
        if n * (len(st["slots"]) - 1) + len(frame) > _MAX_WORDS:
            parts.pop(first)
            _left_out()
            return
        words = []
        for part in parts.pop(first):
            words.extend(part)
        frame = words
        id = first
    elif id in seen:
        return
    _deliver(st, id, frame, fs)

# Gives a new list, because a function that is called can add more. With no
# function or one, this takes the same steps as in 0.1.0, to keep the timing.
def _handlers(st, to):
    if not st["handlers"]:
        return []
    names = st["handlers"]
    if to in names:
        return list(names[to])
    return []

# msg: the words, or a dict for a whole wire. Each function gets its own copy.
def _deliver(st, id, msg, fs):
    seen = st["seen"]
    seen.append(id)
    if len(seen) > 40:
        seen.pop(0)
    if id < 0:
        for f in fs:
            f(dict(msg))
        return
    size = len(msg)
    msg = msg + [7, 7, 7]
    at = [0, size + 1]
    value = _unpack(msg, at)
    if at[0] > size or value is None:
        _left_out()
        return
    for i in range(len(fs)):
        fs[i](value if i == 0 else _unpack(msg, [0, size + 1]))

def _left_out():
    if not _unread[0]:
        _unread[0] = True
        print("std.network: left out a message that this processor can't read. Maybe its sender has a newer version")

# One signal: use_signals with a single name. The message goes piece by piece,
# and the receivers confirm each one. All processors are added together on the
# signal, so each part of the number is a sum of its own:
#   bits 0-15    16 bits of the message (the sender)
#   bits 16-19   the number of the piece: 15 for the first one, then 1 to 14
#                again and again. 0: the signal is free (the sender)
#   bits 20-25   how many receivers have this piece. They add 1 for the first
#                piece, take it away for the next one, add it again, and so on
#   bits 26-31   how many are busy, like signal-hourglass
# The first piece has the number of pieces after it. Those are, high half
# first: the number of the message, its check, who it is for, and its words.
_START = 15

def _put_one(st):
    st["out"][st["id"]] = st["low"] + (st["ack"] << 20) + (st["busy"] << 26)

def _pump_one(st, h):
    now = tick()
    if st["busy"]:
        # first take what is on the wire: its sender goes on when this is off
        _receive_one(st)
        _set_busy(st, 0)
        if st["next"] - now < _SEEN_AFTER:
            st["next"] = now + _SEEN_AFTER
        return
    queue = st["queue"]
    v = int(st["in"][st["id"]])
    low = v & 1048575
    acks = v >> 20 & 63
    busy = v >> 26 & 63
    if st["sending"]:
        waited = now - st["since"]
        if waited < _SEEN_AFTER:
            return
        if low != st["low"]:
            # another one started too, as in _pump
            _stop_one(st, now, min(st["window"] * 2, 32))
            if v == 0 and not st["warned"]:
                st["warned"] = True
                print("send: the message isn't on this processor's input. Connect its input and output to the radar with the same wire")
            return
        n = st["part"]
        late = waited > _BUSY_LIMIT
        if n == 0:
            if waited < _HOLD or busy > st["busy_before"] and not late:
                return
            st["count"] = acks - st["acks_before"]
            if st["count"] <= 0 and waited > _HOLD + 10 and not st["again"]:
                # it was off or calculating, so the others need more time
                st["again"] = True
                st["since"] = now
                return
        elif n % 2 == 1:
            if acks > st["acks_before"]:
                if not late:
                    return
                # one that has stopped: go on without it
                st["count"] -= acks - st["acks_before"]
                st["acks_before"] = acks
        elif acks < st["acks_before"] + st["count"]:
            if not late:
                return
            st["count"] = acks - st["acks_before"]
        if n > 0 and st["count"] <= 0:
            # all receivers gave up, such as when this one had no power
            _stop_one(st, now, st["window"])
            return
        n += 1
        frames = queue[0][1]
        if n < len(frames) and st["count"] > 0:
            st["part"] = n
            st["low"] = frames[n]
            st["since"] = now
            _put_one(st)
        else:
            # done, or nobody listens
            queue.pop(0)
            _stop_one(st, now, max(st["window"] // 2, 1))
    elif not queue:
        st["pumping"] = False
        unhook(h)
    elif low != 0 or _others_busy(st, acks + busy):
        # (one that started together with this one, see _receive_one)
        _receive_one(st)
        _later(st, now)
        _wait_long(st, now, low != 0)
    elif now - st["next"] >= 0:
        st["acks_before"] = acks
        st["busy_before"] = busy
        st["again"] = False
        st["part"] = 0
        st["low"] = queue[0][1][0]
        st["message"] = None
        st["ack"] = 0
        st["sending"] = True
        st["since"] = now
        st["waiting"] = None
        _put_one(st)

def _stop_one(st, now, window):
    st["low"] = 0
    st["part"] = 0
    st["sending"] = False
    st["window"] = window
    _put_one(st)
    _later(st, now)

def _set_ack(st, ack):
    if st["ack"] != ack:
        st["ack"] = ack
        _put_one(st)

def _receive_one(st):
    low = int(st["in"][st["id"]]) & 1048575
    if st["sending"]:
        st["heard"] = -1
        return
    if low == st["heard"]:
        return
    st["heard"] = low
    n = low >> 16
    if n == _START and low & 1 == 0 and low & 65535 >= 8:
        st["message"] = (low & 65535, [])
        _set_ack(st, 1)
        return
    if st["message"] is None:
        _set_ack(st, 0)
        return
    size, got = st["message"]
    if n != 1 + len(got) % 14:
        # it missed a piece, or the sender stopped
        st["message"] = None
        _set_ack(st, 0)
        return
    got.append(low & 65535)
    st["waiting"] = None
    if len(got) < size:
        _set_ack(st, 1 - len(got) % 2)
        return
    st["message"] = None
    st["ack"] = 1 - len(got) % 2
    st["busy"] = 1
    _put_one(st)
    words = [got[i] << 16 | got[i + 1] for i in range(0, size, 2)]
    id, check, to = words[:3]
    words = words[3:]
    if check == _check(id, sum(words) + to) and id not in st["seen"]:
        fs = _handlers(st, to)
        if fs:
            _deliver(st, id, words, fs)
    _set_busy(st, 0)

# A value is a word with its kind (the last 3 bits) and size, then its words:
# 0 None, False, True   1 int   2 float, as text   3 text, 4 letters a word
# 4 list   5 tuple   6 dict   7 not used yet
def _pack(v, words, depth=1):
    t = type(v)
    if t == "signal_ref":
        v = int(v)
        t = "int"
    if v is None:
        words.append(0)
    elif t == "bool":
        words.append(16 if v else 8)
    elif t == "int":
        words.append(1)
        words.append(v)
    elif t == "float":
        _pack_text(repr(v), 2, words)
    elif t == "str":
        _pack_text(v, 3, words)
    elif t == "list" or t == "tuple":
        if depth > _MAX_DEPTH:
            _too_deep()
        words.append(len(v) << 3 | (4 if t == "list" else 5))
        for x in v:
            if type(x) == "int":
                words.append(1)
                words.append(x)
            else:
                _pack(x, words, depth + 1)
    elif t == "dict" or t == "signals" or t == "wire_ref":
        if depth > _MAX_DEPTH:
            _too_deep()
        # (a wire can change while this runs)
        v = dict(v)
        words.append(len(v) << 3 | 6)
        for k, x in v.items():
            _pack(k, words, depth + 1)
            _pack(x, words, depth + 1)
    else:
        _fail(f"send: a message can't have a {t} in it")

def _too_deep():
    _fail(f"send: a message can have {_MAX_DEPTH} lists, tuples and dicts inside each other, not more")

def _pack_text(s, kind, words):
    n = len(s)
    words.append(n << 3 | kind)
    s += "\0" * (-n % 4)
    x = _CHARS
    words += [x.find(a) << 24 | x.find(b) << 16 | x.find(c) << 8 | x.find(d) for a, b, c, d in zip(s[::4], s[1::4], s[2::4], s[3::4])]

# at: where the next value starts, and where it is put when something can't be
# read, because a newer version sends kinds or sizes that this one doesn't know.
# That is after the end, and the words there are of the unknown kind 7.
# Too many lists inside each other are left out too: they would stop the program.
def _unpack(words, at, depth=1):
    start = at[0]
    head = words[start]
    if head == 1:
        at[0] = start + 2
        return words[start + 1]
    kind = head & 7
    n = head >> 3
    if 2 <= kind <= 3 and n >= 0:
        end = start + 1 + (n + 3) // 4
        if end < at[1]:
            at[0] = end
            c = _CHARS
            s = "".join([c[w >> 24 & 255] + c[w >> 16 & 255] + c[w >> 8 & 255] + c[w & 255] for w in words[start + 1:end]])[:n]
            if kind == 3:
                return s
            if _is_float(s):
                return float(s)
    elif kind == 0 and 0 <= n <= 2:
        at[0] = start + 1
        return None if n == 0 else n == 2
    elif 4 <= kind <= 6 and 0 <= n < at[1] and depth <= _MAX_DEPTH:
        at[0] = start + 1
        if kind < 6:
            items = [_unpack(words, at, depth + 1) for i in range(n)]
            return items if kind == 4 else tuple(items)
        d = {}
        for i in range(n):
            simple = words[at[0]] & 7 < 4
            k = _unpack(words, at, depth + 1)
            if simple or _is_key(k):
                d[k] = _unpack(words, at, depth + 1)
            else:
                at[0] = at[1]
        return d
    at[0] = at[1]
    return None

# Is it text that repr() makes of a float? float() would stop the program.
def _is_float(s):
    if s in ("inf", "-inf", "nan", "-nan"):
        return True
    parts = (s[1:] if s.startswith("-") else s).split("e")
    if len(parts) == 2 and parts[1][:1] in ("+", "-"):
        parts[1] = parts[1][1:]
    parts[0] = parts[0].replace(".", "", 1)
    return len(parts) <= 2 and all([p != "" and p.strip("0123456789") == "" for p in parts])

def _is_key(k):
    t = type(k)
    if t == "tuple":
        return all([_is_key(x) for x in k])
    return t != "list" and t != "dict"
]==]
