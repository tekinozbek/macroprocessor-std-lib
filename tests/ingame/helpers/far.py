# Sends back what it gets on the green wire.
from std.network import send, on_receive
on_receive(lambda msg: send(msg, to="relay", wire="green"), name="far", wire="green")
