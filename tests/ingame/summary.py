# The test board's summary. The green wire joins the results of all the tests.
# Its lamp is yellow while the tests run, green when all of them passed, and
# red if one failed or they did not all finish in five minutes.
TESTS = {tests}

shown = None
start = tick()
while True:
    red = input.green["signal-red"]
    green = input.green["signal-green"]
    late = tick() - start > 18000
    colour = "signal-green" if green == TESTS else "signal-red" if red > 0 or late else "signal-yellow"
    if colour != shown:
        shown = colour
        clear(output)
        output.green[colour] = 1
        if colour == "signal-green":
            print("All", TESTS, "tests passed")
        elif colour == "signal-red":
            print(green, "of", TESTS, "tests passed, and", red, "failed.")
            print("Open the left processor of each test with a red or yellow lamp to see why.")
    wait_change(input.green, timeout=60)
