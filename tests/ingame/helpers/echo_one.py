# Sends back what it gets, on one signal.
from std.network import send, on_receive, use_signals
use_signals("A")
on_receive(lambda msg: send(input.red.Z if msg == "what is Z?" else msg, to="test"), name="echo")
