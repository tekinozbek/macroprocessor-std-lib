# The test between planets. Paste this blueprint twice, on two planets. Each copy asks the other one, and
# its lamp turns green when the answer is right. Until then it is yellow.
#@ channel modular-armor
from std.network import send, on_receive

random.seed()
me = random.randint(1, 2000000000)
VALUE = {"iron-plate": 500, "note": "hello from far away", "list": [1, 2.5, None]}

def got(msg):
    kind, who, value = msg
    if kind == "ask":
        send(["answer", who, value])
    elif who == me:
        clear(output.green)
        ok = value == VALUE
        output.green["signal-green" if ok else "signal-red"] = 1
        print("the answer is right" if ok else "FAIL: got " + repr(value))

on_receive(got)
output.green["signal-yellow"] = 1
while output.green["signal-yellow"]:
    send(["ask", me, VALUE])
    wait(300)
