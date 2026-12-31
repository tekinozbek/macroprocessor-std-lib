# Test 1: every kind of value, on a wire that only the network uses. The helper sends back what it gets.
#@ channel pistol
#@ helper echo
#@ green iron-plate 250
#@ green signal-A -7
from std.network import send, wait_receive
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
meet("echo")

for value in [0, 1, -1, 2147483647, -2147483648, 1.5, -0.25, 1e100, True, False, "", "a", "hello world",
        "iron-plate", "quotes ' and \"", "two\nlines", [], {}, (), [1, 2, 3], ["a", 1.5, True, None], (1, (2, "b")),
        {"iron-plate": 500, "note": "hurry"}, {1: "one", (2, 3): [4]}, [[[[["deep"]]]]],
        "a long text, " * 30, list(range(150))]:
    send(value, to="echo")
    eq(wait_receive("test", timeout=1200), value, "a value comes back")

# a whole wire arrives as a dict
wait_until(lambda: input.green["iron-plate"] == 250, timeout=600)
send(input.green, to="echo")
got = wait_receive("test", timeout=1200)
eq(sorted(got.items()) if type(got) == "dict" else got, [("iron-plate", 250), ("signal-A", -7)], "a whole wire")
finish()
