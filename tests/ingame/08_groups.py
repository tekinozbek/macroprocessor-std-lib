# Test 8: two groups with their own signals on the same radars don't hear each other. The other group
# talks all the time, and shows on Z how many of its messages have arrived.
#@ channel heavy-armor
#@ helper echo_ten
#@ helper talker
#@ helper listener left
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
heard = []
on_receive(lambda msg: heard.append(msg))
meet("echo")
wait_until(lambda: input.red.Z > 0, timeout=3600)

before = input.red.Z
for i in range(10):
    send(["message", i], to="echo")
    eq(wait_receive("test", timeout=1200), ["message", i], "a value comes back")
wait_until(lambda: input.red.Z >= before + 3, timeout=3600)
eq(input.red.Z >= before + 3, True, "the other group goes on")
eq(heard, [], "nothing from the other group")
finish()
