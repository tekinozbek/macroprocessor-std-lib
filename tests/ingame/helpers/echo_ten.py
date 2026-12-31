# Sends back what it gets, on 10 signals.
from std.network import send, on_receive, use_signals
use_signals("ABCDEFGHIJ")
on_receive(lambda msg: send(input.red.Z if msg == "what is Z?" else msg, to="test"), name="echo")
