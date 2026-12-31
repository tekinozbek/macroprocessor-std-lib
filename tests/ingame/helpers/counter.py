# Sends as many messages as it is asked for.
from std.network import send, on_receive

def got(msg):
    if type(msg) == "list":
        send(msg, to="test")
    else:
        for i in range(msg):
            send(i, to="test")

on_receive(got, name="counter")
