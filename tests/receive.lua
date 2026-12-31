-- Tests of on_receive and wait_receive: normal use, edge cases and mistakes. Run by tests/run.lua.
local T = ...
local test, eq, network, world = T.test, T.eq, T.network, T.world

local IMPORT = "from std.network import send, on_receive, wait_receive, use_signals\n"
local ONE = IMPORT .. "use_signals('A')\n"
-- Each test runs with the whole wire, with ten signals and with one. slow: how much longer a message takes.
local MODES = { { "whole wire", IMPORT, 1 }, { "ten signals", IMPORT .. "use_signals('ABCDEFGHIJ')\n", 2 }, { "one signal", ONE, 5 } }
local function modes(name, fn)
  for _, m in ipairs(MODES) do test("receive: " .. name .. " (" .. m[1] .. ")", function() fn(m[2], m[3]) end) end
end
-- Runs src until it fails or the ticks are over, and gives its console.
local function console(src, ticks)
  local w = world()
  local p = w.build({ source = src, player = 1 })
  assert(p.compile_error == nil, p.compile_error)
  w.tick(ticks or 60)
  return w.log(p), p, w
end
local function has(text, want) assert(text:find(want, 1, true), "no \"" .. want .. "\" in:\n" .. text) end
local LOOP = "while True:\n    print(repr(wait_receive()))\n"

---------------------------------------------------------------------------------------------------
-- wait_receive

modes("wait_receive gives back the messages in order", function(head, slow)
  local t = network({ head .. "for m in ['a', 2, [3, 'x'], {'k': 4.5}]: send(m)\n", head .. LOOP })
  t.tick(500 * slow)
  eq(t.log(2), "'a'\n2\n[3, 'x']\n{'k': 4.5}")
end)

modes("wait_receive gives None after timeout ticks", function(head)
  for _, n in ipairs({ 1, 2, 7, 60, 100 }) do
    local t = network({ head .. "wait_receive(timeout=0)\nwait(5)\nt = tick()\nm = wait_receive(timeout=" .. n .. ")\nt = tick() - t\nprint(m, " .. n .. " <= t <= " .. n + 3 .. ")\n" })
    t.tick(n + 60)
    has(t.log(1), "None True")
  end
end)

modes("wait_receive listens again after a timeout, and nothing is lost in between", function(head, slow)
  local t = network({ head .. "wait(100)\nsend('late')\nwait(150)\nsend('later')\n",
    head .. "got = []\nwhile len(got) < 2:\n    m = wait_receive(timeout=9)\n    if m is not None:\n        got.append(m)\nprint(got)\n" })
  t.tick(700 * slow)
  eq(t.log(2), "['late', 'later']")
end)

modes("wait_receive(timeout=0) doesn't wait", function(head, slow)
  local t = network({ head .. "send('a')\nsend('b')\n",
    head .. "t = tick()\nprint(wait_receive(timeout=0), tick() - t <= 40)\nwait(" .. 250 * slow .. ")\n"
      .. "t = tick()\nr = [wait_receive(timeout=0) for i in range(3)]\nprint(r, tick() - t <= 8)\n" })
  t.tick(300 * slow + 40)
  has(t.log(2), "None True\n['a', 'b', None] True")
end)

modes("messages wait in a queue while the program does something else", function(head, slow)
  local t = network({ head .. "for i in range(5): send(i)\n",
    head .. "wait_receive(timeout=0)\nwait(" .. 500 * slow .. ")\nt = tick()\nr = [wait_receive() for i in range(5)]\nprint(r, tick() - t < 20)\n" })
  t.tick(540 * slow + 60)
  has(t.log(2), "[0, 1, 2, 3, 4] True")
end)

modes("a message before the first wait_receive is not kept", function(head, slow)
  local t = network({ head .. "send('early')\nwait(" .. 300 * slow .. ")\nsend('now')\n", head .. "wait(" .. 200 * slow .. ")\n" .. LOOP })
  t.tick(600 * slow)
  eq(t.log(2), "'now'")
end)

modes("messages that count as false still end the wait", function(head, slow)
  local values = "[0, '', False, [], {}, (), 0.0]"
  local t = network({ head .. "for m in " .. values .. ": send(m)\nsend('end')\n",
    head .. "got = []\nwhile True:\n    m = wait_receive()\n    if m == 'end':\n        break\n    got.append(m)\nprint(repr(got) == repr(" .. values .. "))\n" })
  t.tick(900 * slow)
  has(t.log(2), "True")
end)

modes("wait_receive with a name", function(head, slow)
  local t = network({ head .. "send(1, to='mall')\nsend(2, to='train')\nsend(3)\nsend(4, to='mall')\n",
    head .. LOOP:gsub("wait_receive%(%)", "wait_receive('mall')"), head .. LOOP:gsub("wait_receive%(%)", "wait_receive(name='train')"), head .. LOOP })
  t.tick(500 * slow)
  eq(t.log(2), "1\n4")
  eq(t.log(3), "2")
  eq(t.log(4), "3")
end)

modes("a message to everyone doesn't end the wait for an answer", function(head, slow)
  local t = network({ head .. "send('?', to='mall')\nprint(repr(wait_receive('train', timeout=3000)))\n",
    head .. "on_receive(lambda m: send('!', to='train'), name='mall')\n", head .. "for i in range(3): send({'iron-plate': i})\n" })
  t.tick(700 * slow)
  has(t.log(1), "'!'")
end)

modes("two names have a queue each", function(head, slow)
  local t = network({ head .. "send('m', to='mall')\nsend('t', to='train')\nsend('all')\n",
    head .. "for n in ['mall', 'train', None]: wait_receive(n, timeout=0)\nwait(" .. 400 * slow .. ")\n"
      .. "for n in ['train', 'mall', None]: print(n, [wait_receive(n, timeout=0) for i in range(3)])\n" })
  t.tick(420 * slow + 100)
  has(t.log(2), "train ['t', None, None]\nmall ['m', None, None]\nNone ['all', None, None]")
end)

modes("wait_receive and on_receive in one program both get every message", function(head, slow)
  local t = network({ head .. "for i in range(3): send([i])\n",
    -- each gets its own copy: the handler changes its list
    head .. "def f(m):\n    m.append('changed')\n    print('handler', m)\non_receive(f)\nwhile True:\n    print('wait', wait_receive())\n" })
  t.tick(500 * slow)
  local n, got = T.lines_of(t.log(2))
  eq(n, 6)
  for i = 0, 2 do
    eq(got["handler [" .. i .. ", 'changed']"], 1)
    eq(got["wait [" .. i .. "]"], 1)
  end
end)

modes("question and answer with wait_receive, ten times", function(head, slow)
  local t = network({ head .. "total = 0\nfor i in range(10):\n    send(['me', i], to='double')\n    r = wait_receive('me', timeout=3000)\n"
      .. "    assert r == i * 2, 'got ' + str(r)\n    total += r\nprint('total', total)\n",
    head .. "while True:\n    who, n = wait_receive('double')\n    send(n * 2, to=who)\n" })
  t.tick(2200 * slow)
  has(t.log(1), "total 90")
end)

modes("an answer that comes right after send is not missed, also the first time", function(head, slow)
  -- wait_receive starts to listen after send: the answer can't be faster than the question
  local t = network({ head .. "send('?')\nprint(wait_receive(timeout=3000))\n", head .. "on_receive(lambda m: send('!'))\n" })
  t.tick(400 * slow)
  has(t.log(1), "!")
end)

test("receive: a full queue loses the oldest messages, and says so once", function()
  local t = network({ IMPORT .. "for i in range(45): send(i)\nwait(4000)\nfor i in range(45, 60): send(i)\n",
    IMPORT .. "wait_receive(timeout=0)\nwait(5800)\nr = []\nwhile True:\n    m = wait_receive(timeout=5)\n    if m is None:\n        break\n    r.append(m)\nprint(len(r), r[0], r[-1])\n" })
  t.tick(6000)
  local text = t.log(2)
  has(text, "50 10 59")
  eq(select(2, text:gsub("too many messages are waiting", "")), 1)
end)

test("receive: wait_receive on two wires", function()
  local t = network({ IMPORT .. "send('r')\nsend('g', wire='green')\n",
    IMPORT .. "print(wait_receive(wire='green'))\nprint(wait_receive(timeout=300))\nprint(wait_receive(wire='green', timeout=50))\n" })
  t.tick(500)
  -- the red message came before anyone listened on red, or after: never on green
  has(t.log(2), "g\n")
  eq(select(2, t.log(2):gsub("g\n", "")), 1)
end)

test("receive: a timeout that isn't a whole number, and one from a signal", function()
  local t = network({ IMPORT .. "wait_receive(timeout=0)\nwait(3)\nt = tick()\nm = wait_receive(timeout=10.7)\nprint(m, 10 <= tick() - t <= 13)\n"
    .. "t = tick()\nm = wait_receive(timeout=input.green.T)\nprint(m, 20 <= tick() - t <= 23)\nprint(wait_receive(timeout=-5))\n" })
  t.noise({}, { { "virtual", "signal-T", 20 } })
  t.tick(120)
  has(t.log(1), "None True\nNone True\nNone")
end)

modes("wait_receive in a function, a condition and a list", function(head, slow)
  local t = network({ head .. "for i in range(1, 5): send(i)\n",
    head .. "def next_one():\n    return wait_receive()\nx = next_one() + wait_receive() * 10\nif wait_receive() == 3:\n    print(x, [wait_receive()])\n" })
  t.tick(600 * slow)
  has(t.log(2), "21 [4]")
end)

test("receive: a program of the player's own that uses the network shares it", function()
  local w = world()
  local red = w.constant({})
  local player = w.player(1)
  local function add(src)
    local p, e = w.build({ source = src, player = 1 })
    assert(p.compile_error == nil, p.compile_error)
    w.wire(red, "red", e, "input_red")
    w.wire(red, "red", e, "output_red")
    return p, e
  end
  local _, e = add("x = 1\n")
  w.open(player, e)
  w.library.save(w.library.private(1), "helper", "import std.network\ndef ask(q):\n    std.network.send(q)\n    return std.network.wait_receive(timeout=900)\n", "P1", 0)
  local p = add("import helper\nfrom std.network import on_receive\non_receive(lambda m: print('heard', m))\nprint('answer', helper.ask('hi'))\n")
  add(IMPORT .. "on_receive(lambda m: send(m + '!'))\n")
  w.tick(400)
  local text = w.log(p)
  has(text, "answer hi!")
  has(text, "heard hi!")
end)

---------------------------------------------------------------------------------------------------
-- on_receive

modes("on_receive: several functions, in the order they were added, each with its own copy", function(head, slow)
  local t = network({ head .. "send([1])\n",
    head .. "def f(m):\n    m.append(2)\n    print('f', m)\non_receive(f)\non_receive(lambda m: print('g', m))\non_receive(f)\n" })
  t.tick(200 * slow)
  eq(t.log(2), "f [1, 2]\ng [1]\nf [1, 2]")
end)

modes("on_receive: a whole wire, with a copy for each function", function(head, slow)
  local t = network({ head .. "wait(3)\nsend(input.green)\nsend(input.green - input.green)\n",
    head .. "def f(m):\n    m.clear()\non_receive(f)\non_receive(print)\n" })
  t.noise({}, { { "item", "coal", 7 }, { "fluid", "water", -2 } })
  t.tick(500 * slow)
  local first, second = t.log(2):match("^([^\n]*)\n([^\n]*)$")
  has(first or t.log(2), "'coal': 7") has(first, "'water': -2")
  eq(second, "{}")
end)

modes("on_receive runs while the main program waits in any way", function(head, slow)
  for _, wait in ipairs({ "wait(9999)", "while True: wait()", "wait_gt('Q', 5)", "wait_until(lambda: False)", "wait_receive('nobody')", "" }) do
    local t = network({ head .. "send('x')\n", head .. "on_receive(print)\n" .. wait .. "\n" })
    t.tick(150 * slow)
    eq(t.log(2), "x", wait)
  end
end)

modes("on_receive: a function that sends to others and removes nothing", function(head, slow)
  -- a chain: 1 -> 2 -> 3 -> 1
  local function pass(me, to) return head .. "def f(m):\n    print(m)\n    if len(m) < 6:\n        send(m + '" .. me .. "', to='" .. to .. "')\non_receive(f, name='" .. me .. "')\n" end
  local t = network({ pass("a", "b") .. "send('a', to='b')\n", pass("b", "c"), pass("c", "a") })
  t.tick(900 * slow)
  eq(t.log(1), "abc\nabcabc")
  eq(t.log(2), "a\nabca")
  eq(t.log(3), "ab\nabcab")
end)

modes("on_receive added in the middle of a message, or in a function that receives", function(head, slow)
  local t = network({ head .. "for i in range(4): send(i)\n",
    head .. "def first(m):\n    print('first', m)\n    if m == 1:\n        on_receive(lambda m: print('second', m))\non_receive(first)\n" })
  t.tick(600 * slow)
  eq(t.log(2), "first 0\nfirst 1\nfirst 2\nsecond 2\nfirst 3\nsecond 3")
end)

modes("a program doesn't hear itself, also not with the name it sends to", function(head, slow)
  local t = network({ head .. "on_receive(print, name='me')\nfor i in range(3): send(i, to='me')\nsend('all')\nprint(wait_receive('me', timeout=" .. 300 * slow .. "))\n",
    head .. "on_receive(print, name='me')\n" })
  t.tick(450 * slow)
  eq(t.log(1):gsub("\n?finished", ""), "None")
  eq(t.log(2), "0\n1\n2")
end)

modes("names that look alike", function(head, slow)
  local names = { "", "a", "b", "ab", "ba", "Mall", "mall", "mall ", "m\\xe9" }
  local src, listen = head, head
  for i, n in ipairs(names) do
    src = src .. "send(" .. i .. ", to='" .. n .. "')\n"
    listen = listen .. "on_receive(lambda m: print(" .. i .. ", m), name='" .. n .. "')\n"
  end
  local t = network({ src, listen })
  t.tick(150 * #names * slow)
  local want = {}
  for i = 1, #names do want[i] = i .. " " .. i end
  eq(t.log(2), table.concat(want, "\n"))
end)

test("receive: messages with numbers close to one's own are not taken for one's own", function()
  -- These two starting points give message numbers that differ by less than 65536.
  local function src(start, first)
    return IMPORT .. "import std.network\nstd.network._random[0] = " .. start .. "\non_receive(print)\nwait(" .. first .. ")\nsend('from " .. first .. "')\n"
  end
  local t = network({ src(12345678, 10), src(12345678 + 67108864, 200) })
  local ids = {}
  for _ = 1, 600 do
    t.tick(1)
    local id = t.w.network(t.e[1], "input_red"):match("signal%-clock=(%d+)")
    if id and ids[#ids] ~= tonumber(id) then ids[#ids + 1] = tonumber(id) end
  end
  eq(#ids, 2)
  assert(math.abs(ids[1] - ids[2]) < 65536, "the numbers are not close: " .. table.concat(ids, " "))
  eq(t.log(1), "from 200")
  eq(t.log(2), "from 10")
end)

test("receive: duplex, one direction on each wire", function()
  local t = network({ IMPORT .. "on_receive(print, wire='green')\nfor i in range(5): send(i)\n",
    IMPORT .. "on_receive(print)\nfor i in range(5): send(i * 10, wire='green')\n" })
  t.tick(600)
  eq(t.log(1), "0\n10\n20\n30\n40")
  eq(t.log(2), "0\n1\n2\n3\n4")
end)

test("receive: one processor passes messages between two networks", function()
  local bridge = IMPORT .. "on_receive(lambda m: send(m, wire='green'))\non_receive(lambda m: send(m), wire='green')\n"
  local t = network({ IMPORT .. "on_receive(print)\nsend('from red')\n", bridge, IMPORT .. "on_receive(print, wire='green')\nsend('from green', wire='green')\n" })
  t.tick(600)
  eq(t.log(1), "from green")
  eq(t.log(3), "from red")
end)

test("receive: signals with a quality, a fluid and an item for the network", function()
  local use = IMPORT .. "use_signals(['iron-plate@rare', 'iron-plate@epic', 'iron-plate', 'water', 'signal-red', 'coal', 'Q'])\n"
  local t = network({ use .. "send({'x': 'hello'})\n", use .. "print(wait_receive())\n" })
  t.tick(600)
  has(t.log(2), "{'x': 'hello'}")
end)

---------------------------------------------------------------------------------------------------
-- Power, pause, reset, saves

modes("pausing the processor also pauses the timeout", function(head)
  local t = network({ head .. "wait_receive(timeout=0)\nwait(5)\nt = tick()\nm = wait_receive(timeout=100)\nprint(m, 300 <= tick() - t <= 304)\n" })
  local player = t.w.player(1)
  t.tick(80)
  t.w.open(player, t.e[1])
  t.w.press(player, "pause")
  t.tick(200)
  eq(t.log(1), "paused")
  t.w.press(player, "run")
  t.tick(120)
  has(t.log(1), "None True")
end)

modes("a receiver without power gets the messages after it", function(head, slow)
  local t = network({ head .. "for i in range(3): send(i)\nwait(" .. 1500 * slow .. ")\nsend('after')\nsend('last')\n", head .. LOOP })
  t.tick(50)
  t.w.power(t.e[2], "no_power")
  t.tick(1000 * slow)
  t.w.power(t.e[2], "working")
  t.tick(1500 * slow)
  local text = t.log(2)
  assert(text:find("'after'\n'last'$"), text)
  local _, got = T.lines_of(text)
  for line, n in pairs(got) do eq(n, 1, line) end
end)

modes("a sender without power sends its message after all", function(head, slow)
  for at = 10, slow == 5 and 230 or 90, 5 do
    local t = network({ head .. "send('hello')\nsend('again')\n", head .. LOOP })
    t.tick(at)
    t.w.power(t.e[1], "no_power")
    t.tick(200)
    t.w.power(t.e[1], "working")
    t.tick(400 * slow)
    eq(t.log(2), "'hello'\n'again'", "power off at " .. at)
  end
end)

modes("Reset of the sender or the receiver at any moment", function(head, slow)
  for who = 1, 2 do
    for _, at in ipairs({ 15, 35, 50, 60 * slow }) do
      local t = network({ head .. "for i in range(3): send(i)\n", head .. LOOP })
      local player = t.w.player(1)
      t.tick(at)
      t.w.open(player, t.e[who])
      t.w.press(player, "reset")
      t.tick(600 * slow)
      local last = -1
      for n in t.log(2):gmatch("%d+") do
        n = tonumber(n)
        assert(n > last or n == 0, t.log(2)) -- in order, and from the start again after a Reset
        last = n
      end
      eq(last, 2, "reset " .. who .. " at " .. at .. "\n" .. t.log(2))
      eq(t.w.network(t.e[1], "output_red"), "", "the wire is free again")
    end
  end
end)

modes("Stop of a sender in the middle frees the wire for the others", function(head, slow)
  for _, at in ipairs({ 25, 35, 45, 60 }) do
    local t = network({ head .. "send('x' * 60)\n", head .. LOOP, head .. "wait(30)\nsend('other')\n" })
    local player = t.w.player(1)
    t.tick(at)
    t.w.open(player, t.e[1])
    t.w.press(player, "stop")
    t.tick(1000 * slow)
    has(t.log(2), "'other'")
    for line in t.log(2):gmatch("[^\n]+") do assert(line == "'other'" or line == "'" .. ("x"):rep(60) .. "'", line) end
  end
end)

modes("saving and loading while messages wait and arrive", function(head, slow)
  for _, at in ipairs({ 20, 45, 77, 130 }) do
    local t = network({ head .. "for i in range(5): send(['m', i])\n",
      head .. "got = []\nwhile len(got) < 5:\n    got.append(wait_receive()[1])\n    wait(20)\nprint(got)\n" })
    t.tick(at)
    local l = T.add_signals(T.World.load(t.w.save(), T.options()))
    l.tick(900 * slow)
    local all = {}
    for _, p in pairs(l.storage.processors) do all[#all + 1] = l.log(p) end
    has(table.concat(all, "\n"), "[0, 1, 2, 3, 4]")
  end
end)

---------------------------------------------------------------------------------------------------
-- Many processors, slow programs

modes("six processors that all send and use wait_receive", function(head, slow)
  local sources = {}
  for i = 1, 6 do
    sources[i] = head .. "wait_receive(timeout=0)\nfor k in range(2): send([" .. i .. ", k])\ngot = [wait_receive() for n in range(10)]\n"
      .. "print(sorted(got), wait_receive(timeout=100))\n"
  end
  local t = network(sources)
  t.tick(1300 * slow)
  for i = 1, 6 do
    local want = {}
    for j = 1, 6 do for k = 0, 1 do if j ~= i then want[#want + 1] = "[" .. j .. ", " .. k .. "]" end end end
    has(t.log(i), "[" .. table.concat(want, ", ") .. "] None")
  end
end)

modes("a receiver that works a long time after each message", function(head, slow)
  local t = network({ head .. "for i in range(5): send(i)\n",
    head .. "while True:\n    m = wait_receive()\n    wait(120)\n    print(m)\n" })
  t.tick(1200 * slow)
  eq(t.log(2), "0\n1\n2\n3\n4")
end)

test("receive: a channel that is busy for minutes gives no warning", function()
  local sources = {}
  for i = 1, 6 do sources[i] = ONE .. "on_receive(lambda m: None)\nfor i in range(12): send('some text that takes long')\n" end
  local t = network(sources)
  t.tick(9000)
  for i = 1, 6 do eq(t.log(i), "") end
end)

---------------------------------------------------------------------------------------------------
-- Mistakes

test("receive: mistakes give a clear message", function()
  for src, want in pairs({
    ["wait_receive(name=5)"] = "a name must be text, not 5",
    ["wait_receive(5)"] = "a name must be text, not 5",
    ["wait_receive(wire='blue')"] = "the wire must be \"red\" or \"green\", not 'blue'",
    ["on_receive(print, wire=None)"] = "the wire must be \"red\" or \"green\", not None",
    ["wait_receive(timeout='x')"] = "timeout",
    ["wait_receive(timeout=0)\nuse_signals('A')"] = "use_signals: call it before send, on_receive and wait_receive",
    ["on_receive(print)\nuse_signals('A')"] = "use_signals: call it before send, on_receive and wait_receive",
    ["on_receive()"] = "on_receive",
    ["on_receive(5)"] = "on_receive: the first argument must be a function, not 5",
    ["on_receive('mall', print)"] = "on_receive: the first argument must be a function, not 'mall'",
    ["on_receive(print())"] = "on_receive: the first argument must be a function, not None",
  }) do
    local w = world()
    local p = w.build({ source = IMPORT .. src .. "\n", player = 1 })
    w.tick(60)
    has(p.compile_error and tostring(p.compile_error) or w.log(p), want)
  end
end)

modes("wait_receive in a handler is an error, with or without messages", function(head, slow)
  for _, first in ipairs({ "", "wait_receive(timeout=0)\nwait(" .. 100 * slow .. ")\n" }) do
    local w = world()
    local red, logs = w.constant({}), {}
    for i, src in ipairs({ head .. "send(1)\n", head .. first .. "on_timer(" .. 5 .. ", lambda: wait_receive())\n" }) do
      local p, e = w.build({ source = src, player = 1 })
      w.wire(red, "red", e, "input_red") w.wire(red, "red", e, "output_red")
      logs[i] = p
    end
    w.tick(150 * slow + 100)
    eq(logs[2].vm.status, "error")
    has(w.log(logs[2]), "can't be used in an event handler")
  end
end)

modes("an error in a function that receives stops only that program", function(head, slow)
  local w = world()
  local red, logs = w.constant({}), {}
  for i, src in ipairs({ head .. "send('a')\nsend('b')\n", head .. "on_receive(lambda m: m + 1)\n", head .. LOOP }) do
    local p, e = w.build({ source = src, player = 1 })
    w.wire(red, "red", e, "input_red") w.wire(red, "red", e, "output_red")
    logs[i] = p
  end
  w.tick(700 + 500 * slow + 700)
  eq(logs[2].vm.status, "error")
  has(w.log(logs[2]), "error")
  has(w.log(logs[3]), "'a'\n'b'")
end)
