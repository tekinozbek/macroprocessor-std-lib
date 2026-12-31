# Test 5: wait_receive: timeouts, and messages that arrive while the program does something else.
#@ channel rocket-launcher
#@ helper counter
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
meet("counter")

start = tick()
eq(wait_receive("test", timeout=60), None, "nothing comes")
eq(60 <= tick() - start < 120, True, "timeout=60 takes about 60 ticks")
start = tick()
eq(wait_receive("test", timeout=0), None, "nothing is there")
eq(tick() - start < 40, True, "timeout=0 does not wait")

# ten messages wait in the queue, in order
send(10, to="counter")
wait(1500)
eq([wait_receive("test", timeout=0) for i in range(11)], [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, None], "the queue")

# without a timeout it waits as long as it takes
send(1, to="counter")
eq(wait_receive("test"), 0, "without a timeout")
finish()
