# The other group: counts the messages that arrive.
from std.network import on_receive, use_signals
use_signals("KLMNOPQRST")

def got(msg):
    output.red.Z = output.red.Z + 1 if msg == "not for you" else -1000

on_receive(got)
