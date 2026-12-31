# Test 7: three processors send at the same time. All messages arrive once, and in order.
#@ channel light-armor
#@ helper worker NAME=one
#@ helper worker NAME=two
#@ helper worker NAME=three left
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
NAMES = ["one", "two", "three"]
for name in NAMES:
    meet(name)

send("go")
got = {name: [] for name in NAMES}
for i in range(15):
    msg = wait_receive("test", timeout=1800)
    if msg is None:
        break
    got[msg[0]].append(msg[1])
for name in NAMES:
    eq(got[name], [0, 1, 2, 3, 4], "messages of " + name)
eq(wait_receive("test", timeout=200), None, "nothing more")
finish()
