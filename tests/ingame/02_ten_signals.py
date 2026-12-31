# Test 2: use_signals with 10 signals. The rest of the wire carries other signals, both ways.
#@ channel submachine-gun
#@ helper echo_ten
#@ red iron-plate 250
from std.network import send, wait_receive, on_receive, use_signals
failed = []

def eq(got, want, what):
    if repr(got) != repr(want):
        failed.append(what)
        print("FAIL:", what, "got", repr(got), "want", repr(want))

def finish():
    clear(output.green)
    output.green["signal-red" if failed else "signal-green"] = 1
    print("failed: " + ", ".join(failed) if failed else "passed")

# Waits until a helper answers: robots may still be building it.
def meet(name):
    n = 0
    while True:
        n += 1
        send(["hi", n], to=name)
        while True:
            got = wait_receive("test", timeout=600)
            if got is None:
                break
            if got == ["hi", n]:
                return

output.green["signal-yellow"] = 1
use_signals("ABCDEFGHIJ")
output.red.Z = 7
meet("echo")

# from here on, the other signals must never be wrong
def wrong(sig, v):
    eq(v, 250, "iron plates on the wire")

on_neq("iron-plate", 250, input.red, wrong)
for value in [0, -5, 1.5, True, "hello", ["a", None, (1, 2)], {"iron-plate": 500, "note": "please hurry"}, "a long text, " * 10]:
    send(value, to="echo")
    eq(wait_receive("test", timeout=1200), value, "a value comes back")
send("what is Z?", to="echo")
eq(wait_receive("test", timeout=1200), 7, "the helper sees Z")
eq(input.red["iron-plate"], 250, "iron plates at the end")
finish()
