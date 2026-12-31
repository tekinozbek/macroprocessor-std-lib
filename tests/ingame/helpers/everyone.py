# Listens to messages without a name. (Its other name is only for the start of the test.)
from std.network import send, on_receive
on_receive(lambda msg: send(["everyone", msg], to="test"))
on_receive(lambda msg: send(msg, to="test"), name="hi-everyone")
