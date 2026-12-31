# The other group: sends a message to everyone every second.
from std.network import send, use_signals
use_signals("KLMNOPQRST")
on_timer(60, lambda: send("not for you"))
