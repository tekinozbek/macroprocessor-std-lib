# Sends five messages when it is told to.
from std.network import send, on_receive

def go(msg):
    for i in range(5):
        send(["{NAME}", i], to="test")

on_receive(go)
on_receive(lambda msg: send(msg, to="test"), name="{NAME}")
