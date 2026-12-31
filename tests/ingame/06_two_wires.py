# Test 6: a red and a green network on the same radars. "relay" passes messages on from one to the other.
#@ channel flamethrower
#@ helper relay both-wires
#@ helper far left both-wires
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
meet("relay")

for value in ["hello", 5, [1, "b", None], {"iron-plate": 500}]:
    send(value, to="relay")
    eq(wait_receive("test", timeout=1800), ["far", value], "over green and back")
finish()
