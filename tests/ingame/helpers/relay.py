# Passes messages on from red to green, and back.
from std.network import send, on_receive

def from_red(msg):
    if type(msg) == "list" and msg[0] == "hi":
        send(msg, to="far", wire="green")
    else:
        send(["far", msg], to="far", wire="green")

on_receive(from_red, name="relay")
on_receive(lambda msg: send(msg, to="test"), name="relay", wire="green")
