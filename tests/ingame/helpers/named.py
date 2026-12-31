# Listens to its name only.
from std.network import send, on_receive

def got(msg):
    send(msg if type(msg) == "list" else ["{NAME}", msg], to="test")

on_receive(got, name="{NAME}")
