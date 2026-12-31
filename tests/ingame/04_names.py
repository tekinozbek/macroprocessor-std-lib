# Test 4: messages to a name go only to that name, and messages without one only to those without one.
# Each helper answers with its own name and the message. "both" listens to its name and to everyone.
#@ channel combat-shotgun
#@ helper named NAME=mall
#@ helper everyone
#@ helper both
from std.network import send, wait_receive, on_receive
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
heard = []
on_receive(lambda msg: heard.append(msg))
# many names nobody sends to, and two functions for a name that also has a wait_receive
for i in range(20):
    on_receive(lambda msg: heard.append(msg), name="other" + str(i))
order = []
on_receive(lambda msg: order.append(1), name="test")
on_receive(lambda msg: order.append(2), name="test")
for name in ["mall", "hi-everyone", "both"]:
    meet(name)

def answers(msg, to, n):
    send(msg, to=to)
    got = []
    for i in range(n):
        got.append(wait_receive("test", timeout=900))
    got.append(wait_receive("test", timeout=200))    # and no more than that
    return sorted(got[:-1]) + got[-1:]

eq(answers("a", "mall", 1), [["mall", "a"], None], "to a name")
eq(answers("b", None, 2), [["both, everyone", "b"], ["everyone", "b"], None], "to everyone")
eq(answers("c", "both", 1), [["both, name", "c"], None], "to a processor with both")
eq(answers("d", "Mall", 0), [None], "to a name nobody has")
eq(heard, [], "nobody hears itself")
eq(len(order) >= 8 and order == [1, 2] * (len(order) // 2), True, "two functions for a name")
finish()
