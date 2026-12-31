# Sends back what it gets.
from std.network import send, on_receive
on_receive(lambda msg: send(msg, to="test"), name="echo")
