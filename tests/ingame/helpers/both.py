# Listens to its name and to messages without one.
from std.network import send, on_receive

def got(msg):
    send(msg if type(msg) == "list" else ["both, name", msg], to="test")

on_receive(got, name="both")
on_receive(lambda msg: send(["both, everyone", msg], to="test"))
