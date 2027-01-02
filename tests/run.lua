-- Tests the programs on Macroprocessor's own code, in the stand-in for the game from its tests.
--   lua tests/run.lua [path of the macroprocessor repo]      (from the root of this repo; default ../macroprocessor)
--   lua tests/run.lua ../macroprocessor 2 6                  only part 2 of 6, to run the parts at the same time
-- Works with Lua 5.2 and newer.
local MP = (arg and arg[1] or "../macroprocessor") .. "/"

if not bit32 then
  -- Lua 5.3+ has no bit32; Factorio's Lua 5.2 does.
  bit32 = load([[
    local M, MASK = {}, 0xFFFFFFFF
    local function int(a) return math.floor(a) & MASK end
    function M.band(a, b) return int(a) & int(b) end
    function M.bor(a, b) return int(a) | int(b) end
    function M.bxor(a, b) return int(a) ~ int(b) end
    function M.bnot(a) return ~int(a) & MASK end
    function M.lshift(a, n) return (int(a) << n) & MASK end
    function M.rshift(a, n) return int(a) >> n end
    function M.arshift(a, n)
      a = int(a)
      if a >= 0x80000000 then a = a - 0x100000000 end
      return (a // (1 << n)) & MASK
    end
    return M
  ]])()
end

local function read(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a"):gsub("\r\n", "\n")
  f:close()
  return s
end

local passed, failed, count = 0, 0, 0
local PART, PARTS = tonumber(arg and arg[2] or 1), tonumber(arg and arg[3] or 1)
local function test(name, fn)
  count = count + 1
  if count % PARTS ~= PART % PARTS then return end
  local ok, e = xpcall(fn, debug.traceback)
  if ok then passed = passed + 1 else
    failed = failed + 1
    print("FAIL " .. name .. ": " .. tostring(e))
  end
end
local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. " expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

-- What data.lua gives to the game
local proto
do
  package.path = "./?.lua;" .. package.path
  local env
  env = setmetatable({ data = { extend = function(_, list) eq(#list, 1) proto = list[1] end },
    require = function(name) return assert(loadfile(name:gsub("%.", "/") .. ".lua", "t", env))() end,
    defines = { wire_connector_id = { circuit_red = 1, circuit_green = 2, combinator_input_red = 1, combinator_input_green = 2,
      combinator_output_red = 3, combinator_output_green = 4 }, control_behavior = { radar = { mode = { universe = 1 } } } } }, { __index = _G })
  assert(loadfile("data.lua", "t", env))()
end
local PROGRAMS = proto.data.programs

local World = assert(loadfile(MP .. "tests/world.lua"))()
-- The signals std.network uses. (That the game has them all is tested by tests/game.sh.)
local SLOTS = {}
for name in (PROGRAMS.network.source:match("_SLOTS = (%b())"):gsub("[^%w%-]+", " ")):gmatch("%S+") do SLOTS[#SLOTS + 1] = name end
local function add_signals(w)
  for _, name in ipairs(SLOTS) do w.env.prototypes.virtual_signal[name] = w.env.prototypes.virtual_signal[name] or { name = name } end
  for _, name in ipairs({ "signal-clock", "signal-number-sign", "signal-map-marker", "signal-hourglass" }) do w.env.prototypes.virtual_signal[name] = { name = name } end
  return w
end
local function options() return { read = function(path) return read(MP .. path) end, mod_data = { [proto.name] = proto } } end
local function world() return add_signals(World.new(options())) end

test("the game takes the library", function()
  local w = world()
  eq(w.require("script.packs").problem(proto.data, w.require("script.compiler")), nil)
  eq(proto.data_type, w.require("script.packs").DATA_TYPE)
  eq(proto.data.prefix, "std")
end)

test("every text is in the locale file", function()
  local section, keys = nil, {}
  for line in read("locale/en/locale.cfg"):gmatch("[^\n]+") do
    section = line:match("^%[(.+)%]$") or section
    local k = line:match("^([^=]+)=.")
    if k then keys[section .. "." .. k] = true end
  end
  local function there(text) assert(keys[text[1]], "no " .. text[1]) end
  there(proto.localised_name)
  there(proto.localised_description)
  assert(keys["mod-name." .. proto.name] and keys["mod-description." .. proto.name])
end)

-- Players' programs use these. Don't change or remove any of them: add new ones, and new parameters only at
-- the end and with a default.
test("no function that programs use has changed", function()
  local WANT = {
    network = 'on_receive(f, name=None, wire="red") send(msg, to=None, wire="red") use_signals(signals, wire="red") wait_receive(name=None, timeout=None, wire="red")',
  }
  local seen = 0
  for name, program in pairs(PROGRAMS) do
    local defs = {}
    for def in ("\n" .. program.source):gmatch("\ndef ([%a][^\n]*):") do
      defs[#defs + 1] = def
      assert(program.source:find("\n#[^\n]+\ndef " .. def:match("^[%w_]+") .. "%("), name .. ": no comment explains " .. def)
    end
    table.sort(defs)
    eq(table.concat(defs, " "), WANT[name], name)
    seen = seen + 1
  end
  eq(seen, 1)
end)

test("the comments fit in the console", function()
  for name, program in pairs(PROGRAMS) do
    for line in program.source:gmatch("[^\n]+") do
      if line:find("^#") then assert(#line <= 82, name .. ": " .. line) end -- (shown without the "# ")
    end
  end
end)

test("the examples compile", function()
  local n = 0
  local function compiles(src, where)
    local p = world().build({ source = src, player = 1 })
    assert(p.compile_error == nil, where .. ": " .. tostring(p.compile_error) .. "\n" .. src)
    n = n + 1
  end
  for src in read("README.md"):gmatch("```python\n(.-)```") do compiles(src, "README.md") end
  for name, program in pairs(PROGRAMS) do
    -- the first block in the comment, up to the list of functions
    local lines = {}
    for line in program.source:gmatch("([^\n]*)\n") do
      local code = line:match("^#   (.*)$")
      if code then lines[#lines + 1] = code elseif lines[1] then break end
    end
    compiles(table.concat(lines, "\n") .. "\n", "std." .. name)
  end
  assert(n >= 3, n)
  -- the lists of signals in the text and in the help
  n = 0
  for _, text in ipairs({ read("README.md"), (PROGRAMS.network.source:gsub("\n# *", " ")) }) do
    for call in text:gmatch("use_signals%(%[.-%]%)") do
      local w = world()
      local p = w.build({ source = "from std.network import use_signals\n" .. call .. "\nprint('ok')\n", player = 1 })
      w.tick(200)
      assert(p.compile_error == nil and w.log(p):find("ok", 1, true), call .. ": " .. tostring(p.compile_error or p.vm.error or w.log(p)))
      n = n + 1
    end
  end
  assert(n >= 2, n .. " lists")
end)

-- Processors on one red and one green wire, like the radars of one channel make them. Each has its red and
-- green input and output on it. Signals on both wires come from combinators: t.noise(red, green).
-- plain: the code as Macroprocessor 1.4.2 and older make it, for tests that depend on the exact ticks. Newer
-- versions make code that needs fewer steps. ("mixed": only for the first processor)
local function network(sources, plain)
  local w = world()
  local compiler = w.require("script.compiler")
  local compile, optimize = compiler.compile, true
  compiler.compile = function(source, resolve, opts)
    if opts and not optimize then opts.optimize = false end
    return compile(source, resolve, opts)
  end
  local red, green = w.constant({}), w.constant({})
  local t = { w = w, p = {}, e = {} }
  for i, src in ipairs(sources) do
    optimize = not plain or plain == "mixed" and i > 1
    local p, e = w.build({ source = src, player = 1 })
    assert(p.compile_error == nil, p.compile_error)
    for _, side in ipairs({ "input", "output" }) do
      w.wire(red, "red", e, side .. "_red")
      w.wire(green, "green", e, side .. "_green")
    end
    t.p[i], t.e[i] = p, e
  end
  function t.noise(r, g) w.set(red, r or {}) w.set(green, g or {}) end
  function t.tick(n)
    w.tick(n)
    for _, p in ipairs(t.p) do assert(p.vm.status ~= "error", p.vm.error) end
  end
  function t.log(i) return (w.log(t.p[i]):gsub("^started\n?", ""):gsub("[^\n]*waiting for events\n?", ""):gsub("\n$", "")) end
  return t
end
local IMPORT = "from std.network import send, on_receive\n"
local GET = IMPORT .. "on_receive(lambda msg: print(repr(msg)))\n"
local ONE = "from std.network import send, on_receive, use_signals\nuse_signals('A')\n"
local ONE_GET = ONE .. "on_receive(lambda msg: print(repr(msg)))\n"
local function has(text, want) assert(text:find(want, 1, true), "no \"" .. want .. "\" in:\n" .. text) end
local function lines_of(text)
  local n, set = 0, {}
  for line in text:gmatch("[^\n]+") do n = n + 1 set[line] = (set[line] or 0) + 1 end
  return n, set
end

test("network: every kind of value arrives as it was sent", function()
  local values = { "[None]", "True", "False", "0", "1", "-5", "2147483647", "-2147483648", "0.1", "-1e+300", "5.0", "''", "'a'",
    "'abcd'", "'iron-plate'", "'h\\xe9\\x00\\xff\\n'", "[]", "[1, [2, ()], (3,)]", "{}", "{'a': 1, 2: [None, {'x': 1.5}], (1, 2): 't'}" }
  local src = IMPORT
  for _, v in ipairs(values) do src = src .. "send(" .. v .. ")\n" end
  -- the receiver compares them itself: repr doesn't show every letter
  local t = network({ src, IMPORT .. "want = [" .. table.concat(values, ", ") .. "]\ngot = []\n"
    .. "on_receive(lambda msg: got.append(msg))\nwait_until(lambda: len(got) == len(want))\n"
    .. "print(got == want, [type(x) for x in got] == [type(x) for x in want])\nhalt()\n" })
  t.tick(2500)
  assert(t.log(2):find("True True", 1, true), t.log(2))
end)

test("network: messages arrive once, in order, however fast they are sent", function()
  local t = network({ IMPORT .. "for i in range(20): send(i)\nsend('same')\nsend('same')\n", GET, GET })
  t.tick(2000)
  local want = {}
  for i = 0, 19 do want[#want + 1] = i end
  want = table.concat(want, "\n") .. "\n'same'\n'same'"
  eq(t.log(2), want)
  eq(t.log(3), want)
  eq(t.log(1), "")
  eq(t.w.network(t.e[1], "output_red"), "") -- the wire is free again
end)

test("network: everyone sends to everyone on one wire, and nothing is lost", function()
  for _, c in ipairs({ { 2, GET, 700 }, { 3, GET, 700 }, { 8, GET, 700 }, { 2, ONE_GET, 1600 }, { 3, ONE_GET, 1600 }, { 8, ONE_GET, 1600 } }) do
    local stations = c[1]
    for _, start in ipairs({ "", "wait(random.randint(1, 60))\n" }) do -- all in the same tick, or not
      local sources = {}
      for i = 1, stations do
        sources[i] = c[2] .. "random.seed(1)\n" .. start .. "for i in range(5):\n    send(f'" .. i .. ".{i}')\n    wait(random.randint(1, 90))\n"
      end
      local t = network(sources)
      t.tick(c[3] * stations)
      for i = 1, stations do
        local n, got = lines_of(t.log(i))
        eq(n, 5 * (stations - 1), stations .. " stations, " .. i .. " got\n" .. t.log(i) .. "\n")
        for j = 1, stations do
          for k = 0, 4 do eq(got["'" .. j .. "." .. k .. "'"], j ~= i and 1 or nil, "from " .. j) end
        end
        -- in the order they were sent
        for j = 1, stations do
          local last = -1
          for k in t.log(i):gmatch("'" .. j .. "%.(%d)'") do assert(tonumber(k) > last, t.log(i)) last = tonumber(k) end
        end
      end
    end
  end
end)

test("network: long messages and slow receivers", function()
  local long = "send([ME, 'x' * 300])\nsend(['end', ME])\n"
  local slow = IMPORT .. "def got(m):\n    for i in range(2000): pass\n    print(m[0], len(str(m[1])))\non_receive(got)\n"
  local t = network({ slow .. long:gsub("ME", "1"), slow .. long:gsub("ME", "2"), slow })
  t.tick(6000)
  local n, got = lines_of(t.log(3))
  eq(n, 4, t.log(3))
  eq(got["1 300"], 1) eq(got["2 300"], 1) eq(got["end 1"], 2)
  eq((lines_of(t.log(1))), 2, t.log(1))
  eq((lines_of(t.log(2))), 2, t.log(2))
end)

test("network: a processor hears the others while it packs a long message of its own", function()
  for delay = 10, 50, 2 do
    local t = network({ IMPORT .. "wait(20)\nsend(1)\nsend(2)\n", GET .. "wait(" .. delay .. ")\nsend('x' * 380)\n" })
    t.tick(1500)
    eq(t.log(2), "1\n2", "delay " .. delay)
  end
end)

test("network: a message to a name", function()
  local function named(name) return IMPORT .. "on_receive(lambda m: print('" .. name .. "', m), name='" .. name .. "')\n" end
  local t = network({ IMPORT .. "send(1, to='mall')\nsend(2, to='nobody')\nsend(3)\nsend(input.green, to='train')\n",
    named("mall"), named("train"), GET, named("mall") .. named("train") })
  t.noise({}, { { "item", "coal", 7 } })
  t.tick(700)
  eq(t.log(2), "mall 1")
  eq(t.log(3), "train {'coal': 7}")
  eq(t.log(4), "3")
  eq(t.log(5), "mall 1\ntrain {'coal': 7}")
end)

test("network: listening to many other names doesn't make a message slower", function()
  for _, head in ipairs({ IMPORT, ONE }) do
    local function ticks(names)
      local t = network({ head .. "wait(1500)\nsend('a', to='me')\nsend('b', to='me')\n",
        head .. "for i in range(" .. names .. "): on_receive(print, name='other' + str(i))\n"
          .. "on_receive(lambda m: print(m, tick()), name='me')\n" })
      t.tick(2200)
      return t.log(2)
    end
    local alone = ticks(0)
    assert(alone:find("^a %d+\nb %d+$"), alone)
    eq(ticks(60), alone)
  end
end)

test("network: several functions for one name are called in order, and one added meanwhile gets the next message", function()
  for _, head in ipairs({ IMPORT, ONE }) do
    for _, name in ipairs({ "", ", name='me'" }) do
      local t = network({ head .. "send([1]" .. name:gsub("name", "to") .. ")\nwait(300)\nsend([2]" .. name:gsub("name", "to") .. ")\n",
        head .. "def third(m): print('third', m)\ndef first(m):\n    print('first', m)\n    if m == [1]: on_receive(third" .. name .. ")\n    m.append(0)\n"
          .. "def second(m): print('second', m)\non_receive(first" .. name .. ")\non_receive(second" .. name .. ")\non_receive(second" .. name .. ")\n" })
      t.tick(900)
      eq(t.log(2), "first [1]\nsecond [1]\nsecond [1]\nfirst [2]\nsecond [2]\nsecond [2]\nthird [2]")
    end
  end
  -- a whole wire
  local t = network({ IMPORT .. "wait(100)\nsend(input.green)\nwait(300)\nsend(input.green)\n",
    IMPORT .. "added = []\ndef third(m): print('third')\ndef first(m):\n    print('first')\n"
      .. "    if not added:\n        added.append(1)\n        on_receive(third)\non_receive(first)\non_receive(first)\n" })
  t.noise(nil, { { "item", "coal", 7 } })
  t.tick(900)
  eq(t.log(2), "first\nfirst\nfirst\nfirst\nthird")
end)

-- The steps are those of version 0.1.0, without the optimizer of newer Macroprocessor versions. With more or
-- fewer, programs that players have get another timing.
test("network: programs with no function or one take the same steps as in 0.1.0", function()
  local w = world()
  local compiler, vm_mod = w.require("script.compiler"), w.require("script.vm")
  local function resolve(name) return "virtual:" .. name .. "@normal", { type = "virtual", name = name, quality = "normal" } end
  local host = { now = 0, tick = function() return 0 end, read = function() return 0 end, read_all = function() return {} end, resolve = resolve }
  local function steps(src)
    local vm = vm_mod.new(assert(compiler.compile(PROGRAMS.network.source .. "\ndef take(m): pass\n" .. src .. "halt()\n", resolve, { optimize = false })))
    local n = vm_mod.run(vm, host, 1e6)
    eq(vm.status, "halted", tostring(vm.error))
    return n
  end
  local one = "on_receive(take)\n"
  for _, c in ipairs({ { "", "_handlers(st, 0)", 11 }, { one, "_handlers(st, 0)", 22 }, { one, "_handlers(st, 5)", 19 },
      { "", "on_receive(take)", 44 }, { "", "on_receive(print, name='a')", 70 }, { one, "on_receive(take, name='a')", 70 },
      { "", "wait_receive(timeout=0)", 75 }, { "wait_receive(timeout=0)\n", "wait_receive(timeout=0)", 57 } }) do
    local before = "st = _station('red')\n" .. c[1]
    eq(steps(before .. c[2] .. "\n") - steps(before), c[3], c[1] .. c[2])
  end
end)

test("network: question and answer on one wire, and on the green wire", function()
  for _, wire in ipairs({ "red", "green" }) do
    local k = ", wire='" .. wire .. "')\n"
    local t = network({ IMPORT .. "on_receive(lambda m: print('answer', m), name='me'" .. k .. "send(['me', 2, 3], to='sum'" .. k,
      IMPORT .. "on_receive(lambda m: send(m[1] + m[2], to=m[0], wire='" .. wire .. "'), name='sum'" .. k })
    t.tick(300)
    eq(t.log(1), "answer 5", wire)
  end
end)

local SHARED = "from std.network import send, on_receive, use_signals\nuse_signals('ABCDEFGHIJ')\n"

test("network: messages longer than a frame", function()
  local src = "v = [{'n': i, 's': 'item-' * 8} for i in range(25)]\n"
  for _, head in ipairs({ IMPORT, SHARED }) do
    local t = network({ head .. src .. "send(v)\nsend('end')\n", head .. src .. "on_receive(lambda m: print(m == v, m == 'end'))\n",
      head .. "wait(200)\nsend('me too')\n" })
    t.tick(12000)
    local n, got = lines_of(t.log(2))
    eq(n .. " " .. (got["True False"] or 0) .. " " .. (got["False True"] or 0) .. " " .. (got["False False"] or 0), "3 1 1 1")
  end
end)

test("network: one that starts to listen in the middle of a long message gets the next one", function()
  local t = network({ SHARED .. "send('x' * 200)\nsend('next')\n", SHARED .. "wait(300)\non_receive(print)\n" })
  t.tick(3000)
  eq(t.log(2), "next")
end)

test("network: a message with a missing part is left out, not delivered broken", function()
  local t = network({ SHARED .. "send(list(range(40)))\nsend('next')\n",
    -- calculates without a wait() while some of the parts are on the wire
    SHARED .. "on_receive(print)\nwait(250)\nfor i in range(1500): pass\nprint('done')\n" })
  t.tick(4000)
  eq(t.log(2), "done\nnext")
end)

test("network: with use_signals the rest of the wire is free", function()
  local own = "output.red.Z = 5\noutput.red['iron-plate'] = 1\nn = 0\nfor i in range(4):\n    send(['ME', i])\n"
    .. "    n += 1\n    output.red.Y = n\n    wait(37)\n"
  local listen = "on_receive(lambda m: print(m[0], m[1]))\n"
  local t = network({ SHARED .. listen .. own:gsub("ME", "a"), SHARED .. listen .. own:gsub("ME", "b"),
    -- another group on the same wire. The order of the signals doesn't matter
    SHARED:gsub("ABCDEFGHIJ", "KLMNOPQR") .. listen .. own:gsub("ME", "c"), SHARED:gsub("ABCDEFGHIJ", "RQPONMLK") .. listen .. own:gsub("ME", "d") })
  local before = 0
  for i = 1, 400 do
    -- signals from other machines, which change all the time
    t.noise({ { "item", "coal", i }, { "virtual", "signal-X", -i } })
    t.tick(5)
    if i > 40 then
      -- what the programs wrote themselves is never away, not for a tick
      local wire = t.w.network(t.e[1], "input_red")
      assert(wire:find("signal-Z=20", 1, true) and wire:find("iron-plate=4", 1, true) and tonumber(wire:match("signal%-Y=(%d+)")) >= before, wire)
      before = tonumber(wire:match("signal%-Y=(%d+)"))
    end
  end
  eq(before, 16)
  for i, from in ipairs({ "b", "a", "d", "c" }) do eq(t.log(i), from .. " 0\n" .. from .. " 1\n" .. from .. " 2\n" .. from .. " 3") end
  eq(t.w.network(t.e[1], "output_red"), "coal=400 iron-plate=4 signal-X=-400 signal-Y=16 signal-Z=20") -- nothing is left behind
end)

test("network: with use_signals a whole wire arrives as a dict too, also with items as signals", function()
  local use = "from std.network import send, on_receive, use_signals\nuse_signals(['iron-plate', 'coal', 'A', 'B', 'signal-red', 'Q'], wire='green')\n"
  local t = network({ use .. "wait(3)\nsend(input.red, wire='green')\n", use .. "on_receive(print, wire='green')\n" })
  t.noise({ { "item", "coal", 7 }, { "virtual", "signal-A", -3 } })
  t.tick(1500)
  eq(t.log(2), "{'coal': 7, 'signal-A': -3}")
end)

test("network: a whole wire is sent as it is", function()
  local t = network({ IMPORT .. "wait(3)\nsend(input.green)\nsend(ref(input.green))\n", GET })
  t.noise({}, { { "item", "coal", 7 }, { "virtual", "signal-A", -3 } })
  t.tick(300)
  eq(t.log(2), "{'coal': 7, 'signal-A': -3}\n{'coal': 7, 'signal-A': -3}")
end)

test("network: a queue that is full loses the oldest messages and says so", function()
  local t = network({ IMPORT .. "for i in range(53): send(i)\n", GET })
  t.tick(5000)
  assert(t.log(1):find("too many messages are waiting", 1, true), t.log(1))
  assert(t.log(2):find("\n52$"), t.log(2))
  eq((lines_of(t.log(2))), 50)
end)

-- which messages are lost, not only how many
local function numbers(from, to, first)
  local out = { first }
  for i = from, to do out[#out + 1] = i end
  return table.concat(out, "\n")
end
test("network: a full queue loses the oldest message that isn't being sent", function()
  for _, c in ipairs({ { IMPORT, GET }, { SHARED, SHARED .. "on_receive(lambda msg: print(repr(msg)))\n" }, { ONE, ONE_GET } }) do
    -- all at once: nothing is on the wire yet
    local t = network({ c[1] .. "for i in range(53): send(i)\n", c[2] })
    t.tick(12000)
    eq(t.log(2), numbers(3, 52))
    -- the first one is on the wire: it still arrives
    t = network({ c[1] .. "send('x' * 60)\nwait(12)\nfor i in range(52): send(i)\n", c[2] })
    t.tick(12000)
    eq(t.log(2), numbers(3, 51, "'" .. ("x"):rep(60) .. "'"))
  end
end)

test("network: processors with the same random.seed() don't get in each other's way", function()
  for _, head in ipairs({ IMPORT, SHARED, ONE }) do
    for _, src in ipairs({ "random.seed(12)\n" .. head, head .. "random.seed(12)\n" }) do
      src = src .. "on_receive(lambda msg: print(repr(msg)))\n"
      -- at the same moment, and at different times, with a third one that hears both
      for _, pause in ipairs({ "", "wait(400)\n" }) do
        local t = network({ src .. "send(1)\n", src .. pause .. "send(2)\n", src })
        t.tick(3000)
        eq(t.log(1), "2") eq(t.log(2), "1")
        eq((lines_of(t.log(3))), 2, t.log(3))
      end
    end
  end
end)

test("network: a program with random.seed() gets the same random numbers each time", function()
  local src = "random.seed(12)\n" .. IMPORT .. "print(random.randint(1, 1000000), random.randint(1, 1000000))\n"
  local t = network({ src, "wait(7)\n" .. src })
  t.tick(60)
  assert(#t.log(1) > 3)
  eq(t.log(1), t.log(2))
end)

test("use_signals: other spellings of a signal are the same signal", function()
  for _, names in ipairs({ '["virtual:signal-" + x for x in "ABCDEFGH"]', '["signal-" + x + "@normal" for x in "ABCDEFGH"]',
    '["virtual:signal-A@normal", "B", "signal-C", "virtual:signal-D", "E", "F", "G", "H"]' }) do
    local head = "from std.network import send, on_receive, use_signals\nuse_signals("
    -- the other one uses the short names, so this also tests that the order is the same
    local t = network({ head .. names .. ")\noutput.red['iron-plate'] = 7\nsend(1)\nsend('two')\n",
      head .. "'ABCDEFGH')\non_receive(lambda msg: print(repr(msg)))\n" })
    t.tick(1500)
    eq(t.log(2), "1\n'two'")
    eq(t.w.network(t.e[1], "output_red"), "iron-plate=7") -- only what the program itself wrote is left
  end
  local w = world()
  local p = w.build({ player = 1, source = "from std.network import use_signals\nuse_signals(['A', 'B', 'C', 'D', 'E', 'virtual:signal-A'])\n" })
  w.tick(60)
  assert(w.log(p):find("a signal is in the list twice", 1, true), w.log(p))
end)

test("network: tick() turns negative after 2147483647, and everything still arrives", function()
  for _, head in ipairs({ IMPORT, SHARED, ONE }) do
    for _, start in ipairs({ 2147483648, 2147483648 - 150, 4294967296 - 150 }) do
      local w = world()
      w.game.tick = start
      local red, ps = w.constant({}), {}
      local get = head .. "on_receive(lambda msg: print(repr(msg)))\n"
      for i, src in ipairs({ get .. "wait(100)\nsend(1)\nsend(2)\n", get .. "wait(100)\nsend(3)\n" }) do
        local p, e = w.build({ source = src, player = 1 })
        w.wire(red, "red", e, "input_red")
        w.wire(red, "red", e, "output_red")
        ps[i] = p
      end
      w.tick(3000)
      assert(w.log(ps[1]):find("\n3$"), start .. ": " .. w.log(ps[1]))
      assert(w.log(ps[2]):find("\n1\n2$"), start .. ": " .. w.log(ps[2]))
    end
  end
end)

test("network: text can be as long as the language allows", function()
  for _, n in ipairs({ 99997, 99998, 99999, 100000 }) do
    local w = world()
    local p = w.build({ player = 1, source = "from std.network import _pack\nwords = []\ns = ('abcde' * 20000)[:" .. n
      .. "]\n_pack(s, words)\nprint(len(words), words[0] == " .. n * 8 + 3 .. ", words[-1] == "
      .. ({ [99997] = "98 << 24", [99998] = "98 << 24 | 99 << 16", [99999] = "98 << 24 | 99 << 16 | 100 << 8",
        [100000] = "98 << 24 | 99 << 16 | 100 << 8 | 101" })[n] .. ")\n" })
    w.tick(60000)
    assert(w.log(p):find("25001 True True", 1, true), n .. ": " .. w.log(p) .. " " .. p.vm.status)
  end
end)

test("network: a processor that stopped with an error while it was busy doesn't block the others for good", function()
  local w = world()
  local red, logs = w.constant({}), {}
  for i, src in ipairs({ IMPORT .. "on_receive(lambda m: 1 // 0)\n", IMPORT .. "for i in range(4): send(i)\n", GET }) do
    local p, e = w.build({ source = src, player = 1 })
    w.wire(red, "red", e, "input_red")
    w.wire(red, "red", e, "output_red")
    logs[i] = p
  end
  w.tick(1500)
  eq(logs[1].vm.status, "error")
  assert(w.log(logs[3]):find("0\n1\n2\n3", 1, true), w.log(logs[3]))
end)

test("network: wrong wiring and other signals give a warning", function()
  local t = network({ IMPORT .. "send(5)\n", GET })
  t.noise({ { "virtual", "signal-B", 1 } })
  t.tick(200)
  assert(t.log(1):find("nobody can read this message", 1, true), t.log(1))
  eq(t.log(2), "")
  local w = world()
  local p = w.build({ source = IMPORT .. "send(5)\n", player = 1 })
  w.tick(200)
  assert(w.log(p):find("the message isn't on this processor's input", 1, true), w.log(p))
end)

test("network: mistakes stop the program with a message", function()
  for src, want in pairs({
    ["send(1, wire='blue')"] = "the wire must be \"red\" or \"green\", not 'blue'",
    ["send(1, to=5)"] = "a name must be text, not 5",
    ["on_receive(print, name=5)"] = "a name must be text, not 5",
    ["send(None)"] = "send: a message can't be None",
    ["send({1, 2})"] = "send: a message can't have a set in it",
    ["send(1)\nuse_signals('ABCDEF')"] = "use_signals: call it before send, on_receive and wait_receive",
    ["use_signals('ABCDE')"] = "use_signals: give 1 signal, or 6 or more, not 5",
    ["use_signals(['A', 'B', 'C', 'D', 'E', 'signal-A'])"] = "use_signals: a signal is in the list twice",
    ["use_signals(['A', 'B', 'C', 'D', 'E', 'nonsense'])"] = "unknown signal 'nonsense'",
  }) do
    local w = world()
    local p = w.build({ source = "from std.network import send, on_receive, use_signals\n" .. src .. "\n", player = 1 })
    assert(p.compile_error == nil, p.compile_error)
    w.tick(200)
    assert(w.log(p):find(want, 1, true), src .. ": " .. w.log(p))
  end
end)

test("one signal: every kind of value, names and long messages, next to other signals", function()
  local values = { "[None]", "True", "0", "-5", "2147483647", "-2147483648", "0.1", "''", "'h\\xe9\\x00\\xff\\n'", "[1, [2, ()], (3,)]",
    "{'a': 1, 2: [None, {'x': 1.5}], (1, 2): 't'}", "list(range(60))" }
  local src = ONE .. "output.red.B = 4\n"
  for _, v in ipairs(values) do src = src .. "send(" .. v .. ")\n" end
  local t = network({ src .. "send('no', to='x')\nsend(input.green, to='me')\n",
    ONE .. "output.red.B = 5\nwant = [" .. table.concat(values, ", ") .. ", {'coal': 7}]\ngot = []\n"
    .. "on_receive(lambda msg: got.append(msg), name='me')\non_receive(lambda msg: got.append(msg))\nwait_until(lambda: len(got) == len(want))\n"
    .. "print(got == want, [type(x) for x in got] == [type(x) for x in want])\nhalt()\n" })
  t.noise({ { "item", "iron-plate", 9 } }, { { "item", "coal", 7 } })
  t.tick(12000)
  assert(t.log(2):find("True True", 1, true), t.log(2))
  assert(t.w.network(t.e[1], "input_red"):find("iron%-plate=9 .*signal%-B=9"), t.w.network(t.e[1], "input_red"))
end)

test("one signal: a receiver that calculates for a long time in the middle loses nothing", function()
  for _, wait in ipairs({ 60, 63, 66, 69, 90 }) do
    local t = network({ ONE .. "send('hello world')\nsend('next')\n",
      ONE_GET .. "for i in range(3):\n    wait(" .. wait .. ")\n    for k in range(1000): pass\n", ONE_GET }, true)
    t.tick(6000)
    eq(t.log(2), "'hello world'\n'next'", "wait " .. wait)
    eq(t.log(3), "'hello world'\n'next'", "wait " .. wait)
  end
end)

test("one signal: a receiver that calculates when a message starts can miss it, the others get it", function()
  local t = network({ ONE .. "wait(20)\nsend(1)\nsend(2)\n", ONE_GET, ONE_GET .. "wait(10)\nfor i in range(1000): pass\n" })
  t.tick(2000)
  eq(t.log(2), "1\n2")
  eq(t.log(3), "2")
end)

test("messages with 100 levels arrive, and deeper ones stop neither the sender's network nor a receiver", function()
  local MAKE = "def nest(n):\n    a = 0\n    for i in range(n): a = [a] if i % 2 else {'k': a}\n    return a\n"
  local COUNT = "def levels(m):\n    n = 0\n    while type(m) in ('list', 'dict'):\n        m = m[0] if type(m) == 'list' else m['k']\n        n += 1\n    return n\n"
  -- the receiver waits inside its own functions, so there is less room for calls
  local DEEP = COUNT .. "on_receive(lambda m: print(levels(m) or m))\ndef f(n):\n    if n: f(n - 1)\n    else: wait(9999)\nf(80)\n"
  for _, head in ipairs({ IMPORT, ONE }) do
    local t = network({ head .. MAKE .. "send(nest(100))\nsend('ok')\n", head .. DEEP })
    t.tick(8000)
    eq(t.log(2), "100\nok")
    -- send refuses more, and the network goes on
    t = network({ head .. MAKE .. "send('first')\nwait(300)\nsend(nest(101))\n", head .. DEEP })
    t.w.tick(3000)
    eq(t.log(2), "first")
    assert(t.log(1):find("send: a message can have 100 lists, tuples and dicts inside each other, not more", 1, true), t.log(1))
    -- a later version may allow more: a receiver leaves those out
    t = network({ head .. "from std.network import _enqueue, _frames, _station\nsend(0)\nst = _station('red')\n"
      .. "_enqueue(st, 65537, _frames(st, 65537, [12] * 101 + [1, 5], 0))\n_enqueue(st, 131073, _frames(st, 131073, [12] * 300 + [1, 5], 0))\nsend('ok')\n",
      head .. DEEP })
    t.tick(12000)
    assert(t.log(2):find("left out a message that this processor can't read", 1, true), t.log(2))
    eq((t.log(2):gsub("std.network: [^\n]*\n", "")), "0\nok")
  end
end)

test("one signal: a receiver that stops in the middle doesn't block the others for good", function()
  for _, at in ipairs({ 60, 70, 75, 80, 85, 90, 120 }) do
    local w = world()
    local red, logs = w.constant({}), {}
    for i, src in ipairs({ ONE .. "on_receive(print)\nwait(" .. at .. ")\nx = 1 // 0\n", ONE .. "for i in range(4): send(i)\n", ONE_GET, ONE_GET }) do
      local p, e = w.build({ source = src, player = 1 })
      w.wire(red, "red", e, "input_red")
      w.wire(red, "red", e, "output_red")
      logs[i] = p
    end
    w.tick(4000)
    eq(logs[1].vm.status, "error")
    for i = 3, 4 do assert(w.log(logs[i]):find("0\n1\n2\n3", 1, true), at .. ": " .. w.log(logs[i])) end
  end
end)

test("one signal: 40 receivers", function()
  local sources = { ONE .. "send('a')\nsend('b')\n" }
  for i = 2, 41 do sources[i] = ONE_GET end
  local t = network(sources)
  t.tick(1500)
  for i = 2, 41 do eq(t.log(i), "'a'\n'b'") end
end)

test("one signal: a sender that nobody hears goes on, and the signal is free again", function()
  local t = network({ ONE .. "for i in range(3): send(i)\n" })
  t.tick(600)
  eq(t.w.network(t.e[1], "output_red"), "")
  eq(t.log(1), "")
end)

test("one signal: something else on the signal", function()
  local t = network({ ONE .. "send(5)\n", ONE_GET })
  t.noise({ { "virtual", "signal-A", 3 } })
  t.tick(4000)
  eq(t.log(2), "")
  assert(t.log(1):find("the wire has been busy for a minute", 1, true), t.log(1))
end)

-- Processors that run an older version of this mod must understand the new one.
test("network: Run can't go on after a mistake, and the others don't wait for it", function()
  for _, head in ipairs({ IMPORT, SHARED, ONE }) do
    local t = network({ head .. "send([1, {2}])\nprint('went on')\n", head .. "wait(60)\nsend('fine')\n",
      head .. "on_receive(lambda msg: print(repr(msg)))\n" })
    t.tick(150)
    for _ = 1, 3 do
      assert(t.p[1].vm.paused, t.log(1))
      t.p[1].vm.paused = nil
      t.tick(20)
    end
    assert(not t.log(1):find("went on", 1, true) and t.log(1):find("a message can't have a set in it", 1, true), t.log(1))
    t.tick(400)
    eq(t.log(3), "'fine'")
  end
end)

test("network: a wire with the network's own signals is sent as a dict", function()
  local t = network({ IMPORT .. "wait(3)\nsend(input.green)\n", GET })
  t.noise({}, { { "item", "coal", 7 }, { "virtual", "signal-clock", -3 }, { "virtual", "signal-hourglass", 2 } })
  t.tick(300)
  local _, got = lines_of(t.log(2):gsub("[{}]", ""):gsub(", ", "\n"))
  assert(got["'coal': 7"] and got["'signal-clock': -3"] and got["'signal-hourglass': 2"], t.log(2))
end)

test("network: names that look alike have different numbers", function()
  local names = { "AP", "B1", "mall-AP", "mall-B1", "Aa", "BB" }
  local w = world()
  local src = "import std.network\nseen = {}\nfor a in 'ABCMZaz':\n    for b in 'ABCPQaz0159':\n        for c in ['', '0', '1', '9', 'a']:\n"
    .. "            seen[std.network._address(a + b + c)] = 1\nprint(len(seen))\n"
    .. "print(len(set([std.network._address(n) for n in ['" .. table.concat(names, "', '") .. "']])))\nprint(std.network._address('mall'), std.network._address('train'))\nhalt()\n"
  local p = w.build({ source = src, player = 1 })
  assert(p.compile_error == nil, p.compile_error)
  w.tick(2500)
  local function number(name)
    local n = 7
    for i = 1, #name do n = (n * 403 + n * 256 % 65536 * 65536 + name:byte(i)) % 4294967296 end -- n * 16777619, exact in Lua 5.2 too
    return n >= 0x80000000 and n - 0x100000000 or n
  end
  assert(w.log(p):find("385\n6\n" .. number("mall") .. " " .. number("train"), 1, true), w.log(p))
end)

-- What later versions may send. Processors keep this version, so it must go on after all of these.
test("network: messages of later versions are left out or read, and never stop a program", function()
  local function raw(words, extra) return "_enqueue(st, " .. extra .. ", _frames(st, " .. extra .. ", " .. words .. ", 0))\n" end
  for _, head in ipairs({ IMPORT, SHARED, ONE }) do
    local src = head .. "from std.network import _enqueue, _frames, _station, _check\nsend(0)\nst = _station('red')\n"
    local id = 65537
    local function add(words) src = src .. raw(words, id) id = id + 65536 end
    -- a new kind, unknown sizes, values that are cut off, and lists as keys
    for _, words in ipairs({ "[7]", "[31, 1, 2, 3]", "[24]", "[9, 5]", "[1]", "[20, 1, 5]", "[-4, 1]", "[1 << 30 | 4]", "[800 | 3, 5]",
      "[0]", "[10, 120 << 24]", "[14, 4, 16]", "[14, 13, 4, 16]", "[12, 7]" }) do add(words) end
    add("[1, 42, 99, 7]") -- more words after the value
    -- another check
    src = src .. "f = _frames(st, " .. id .. ", [1, 43], 0)\n"
      .. (head == ONE and "f[3] ^= 5\n" or "f[0][st['check']] ^= 5\n") .. "_enqueue(st, " .. id .. ", f)\n"
    id = id + 65536
    if head ~= ONE then -- the highest bit of the head
      src = src .. "f = _frames(st, " .. id .. ", [1, 44], 0)[0]\nh = st['slots'][0]\nold = f[h]\nf[h] = old | 1 << 31\n"
        .. "f[st['check']] = _check(" .. id .. ", f[h] + 1 + 44)\n_enqueue(st, " .. id .. ", [f])\n"
    end
    src = src .. "send('end')\n"
    local t = network({ src, head .. "on_receive(lambda msg: print(repr(msg)))\non_receive(lambda msg: print('b', repr(msg)))\n" })
    t.tick(head == ONE and 6000 or 2500)
    local text = t.log(2):gsub("std.network: left out a message that this processor can't read. Maybe its sender has a newer version\n", "", 1)
    eq(text, "0\nb 0\n42\nb 42\n'end'\nb 'end'")
  end
end)

test("one signal: a first piece with an impossible size is left out", function()
  for _, size in ipairs({ 0, 1, 2, 3, 6, 9 }) do
    local w = world()
    local red = w.constant({})
    local p, e = w.build({ source = ONE_GET, player = 1 })
    w.wire(red, "red", e, "input_red")
    w.wire(red, "red", e, "output_red")
    for i = 0, 11 do
      w.set(red, { { "virtual", "signal-A", (i == 0 and 15 or 1 + (i - 1) % 14) * 65536 + (i == 0 and size or 0) } })
      w.tick(10)
    end
    w.set(red, {})
    w.tick(60)
    assert(p.vm.status ~= "error", size .. ": " .. tostring(p.vm.error))
  end
end)

test("the messages on the wire have not changed", function()
  local t = network({ IMPORT .. "import std.network\nstd.network._random[0] = 5\nsend({'iron-plate': 500, 'on': [True, None, 1.5, (2,)]}, to='mall')\n" })
  local function wait_for(name)
    for _ = 1, 1000 do
      t.tick(1)
      if t.w.network(t.e[1], "output_red"):find(name, 1, true) then return end
    end
    error("no " .. name .. " on the wire")
  end
  wait_for("signal-clock")
  eq(t.w.network(t.e[1], "output_red"), "signal-A=145 signal-B=22 signal-C=83 signal-D=1769107310 signal-E=762342497 signal-F=1952776192 signal-G=1 "
    .. "signal-H=500 signal-I=19 signal-J=1869479936 signal-K=36 signal-L=16 signal-N=26 signal-O=825111808 signal-P=13 "
    .. "signal-Q=1 signal-R=2 signal-clock=249542304 signal-map-marker=-866050913 signal-number-sign=-1764163535")
  t = network({ SHARED .. "import std.network\nstd.network._random[0] = 5\nsend('hello', to='mall')\n" })
  wait_for("signal-A")
  eq(t.w.network(t.e[1], "output_red"), "signal-A=249542304 signal-B=303281829 signal-C=-866050913 signal-E=131 signal-F=43 signal-G=1751477356 signal-H=1862270976")
  t = network({ ONE .. "import std.network\nstd.network._random[0] = 5\nsend('hello', to='mall')\n", ONE_GET })
  local seen, last = {}, nil
  for _ = 1, 400 do
    t.tick(1)
    local now = t.w.network(t.e[1], "output_red"):match("signal%-A=(%-?%d+)")
    now = now and tonumber(now) % 0x100000 -- without the receivers' part
    if now and now ~= last then seen[#seen + 1] = now last = now end
  end
  eq(table.concat(seen, " "), "0 983052 69343 177824 207480 274324 380001 400543 458752 524331 616549 683116 749312 786432 0")
  local n, sum = #SLOTS, 0
  for _, name in ipairs(SLOTS) do
    for i = 1, #name do sum = (sum * 31 + name:byte(i)) % 1000003 end
  end
  eq(n .. " " .. sum, "100 858295")
end)

-- The largest messages. Reading one needs a list with 3 words more, and a list can have 100000.
do
  -- a list of n numbers has 2 * n + 1 words. A text of 1 to 4 letters more has 2, 5 to 8 have 3
  local function list(numbers, text) return "[7] * " .. numbers .. (text and " + ['" .. text .. "']" or "") end
  local function budget(w) w.env.settings.global["macroprocessor-instructions-per-tick"].value = 1000 end
  local READ = "on_receive(lambda m: print(len(m) if type(m) == 'list' else m, m[:49990] == [7] * 49990 if type(m) == 'list' else ''))\n"
  test("the longest message arrives, and the next one too", function() -- 99997 words
    local t = network({ IMPORT .. "m = " .. list(49998) .. "\nsend(m)\nwait_nonempty(input.green)\nsend('ok')\n", IMPORT .. READ })
    budget(t.w)
    for _ = 1, 60 do
      t.tick(1000)
      if t.log(2) ~= "" then break end
    end
    t.noise({}, { { "item", "coal", 1 } }) -- (now that it has been read)
    t.tick(200)
    eq(t.log(2), "49998 True\nok ")
    t.tick(100)
    eq(t.w.network(t.e[1], "output_red"), "", "nobody is busy")
  end)
  test("send refuses longer messages, and the others go on", function()
    for _, m in ipairs({ list(49997, "abcde"), list(49998, "abcd"), list(49999), list(49998, "abcde") }) do -- 99998 to 100000 words
      local t = network({ IMPORT .. "m = " .. m .. "\nsend('first')\nwait(100)\nsend(m)\n", IMPORT .. READ .. "wait(700)\nsend('ok')\n",
        IMPORT .. READ })
      budget(t.w)
      t.tick(1500)
      has(t.log(1), "send: the message is too long")
      eq(t.log(2), "first ")
      eq(t.log(3), "first \nok ")
    end
  end)
end

test("too long messages of version 0.1.0 are left out", function()
  -- what 0.1.0 sent: the last frame of a message, after parts that have all the other words
  for _, words in ipairs({ 99997, 99998, 99999, 100000, 100100 }) do
    local w = world()
    w.env.settings.global["macroprocessor-instructions-per-tick"].value = 1000
    local p = w.build({ player = 1, source = IMPORT .. "from std.network import _got_frame, _station\n"
      .. "def got(m): print(type(m), len(m))\non_receive(got)\nst = _station('red')\nwords = " .. words .. "\n"
      .. "size = len(st['slots']) - 1\nlast = (words - 1) % size + 1\nn = (words - last) // size\n"
      -- a text of a few letters, and then words that a reader skips
      .. "st['parts'][65537] = [[7] * size for i in range(n)]\nst['parts'][65537][0][0:2] = [4 * 8 + 3, 1633837924]\n"
      .. "_got_frame(st, 65537 + n, [last + 128 + 256 * n] + [7] * last, [got])\n"
      .. "_got_frame(st, 655361, [1 + 1 + 128, 2 * 8 + 3, 1633837924], [got])\nprint('still here')\n" })
    w.tick(3000)
    local text = w.log(p)
    assert(p.vm.status ~= "error", words .. ": " .. tostring(p.vm.error))
    eq(text:find("str 4", 1, true) ~= nil, words <= 99997, words .. ": " .. text)
    eq(text:find("left out a message", 1, true) ~= nil, words > 99997, words .. ": " .. text)
    has(text, "str 2\nstill here")
  end
end)

test("network: text with letters of more than one byte arrives", function()
  for _, head in ipairs({ IMPORT, SHARED, ONE }) do
    local src, want = head, {}
    -- a letter of 2, 3 and 4 bytes at every place in a word
    for i = 0, 3 do
      want[#want + 1] = ("a"):rep(i) .. "\195\169\231\159\191\240\159\154\130!"
      src = src .. "send('" .. want[#want] .. "')\n"
    end
    local t = network({ src, head .. "on_receive(lambda m: print(m, len(m)))\n" })
    t.tick(head == ONE and 3000 or 1500)
    for i, s in ipairs(want) do want[i] = s .. " " .. #s end
    eq(t.log(2), table.concat(want, "\n"))
  end
end)

-- Everything that is on the wire, also from the receivers, one line for each change.
test("whole wires, long messages and the answers of receivers have not changed", function()
  local SEED = "import std.network\nstd.network._random[0] = 5\n"
  local SIX = "from std.network import send, on_receive, use_signals\nuse_signals(['signal-red', 'A', 'B', 'C', 'D', 'E'])\n"
  local MALL = "on_receive(lambda m: print(sorted(m.items()) if type(m) == 'dict' else m), name='mall')\n"
  local function check(sources, green, ticks, message, want)
    for _, plain in ipairs({ "mixed", false }) do -- the message arrives with other steps too
      local t = network(sources, plain)
      t.noise({}, green)
      t.tick(ticks)
      eq(t.log(2), message, tostring(plain))
    end
    local t = network(sources, true)
    t.noise({}, green)
    local seen, last = {}, "nothing"
    for _ = 1, ticks do
      t.tick(1)
      local now = t.w.network(t.e[1], "output_red"):gsub("signal%-", "")
      if now == "" then now = "nothing" end
      if now ~= last then seen[#seen + 1] = now last = now end
    end
    eq(t.log(2), message)
    eq(table.concat(seen, "\n"), want)
  end
  -- a whole wire: a negative number, and the signals as they are
  check({ IMPORT .. SEED .. "send(input.green, to='mall')\n", IMPORT .. MALL },
    { { "item", "coal", 7 }, { "virtual", "signal-A", -3 } }, 200, "[('coal', 7), ('signal-A', -3)]", [[
hourglass=1
nothing
coal=7 A=-3 clock=-249542304 map-marker=-866050913 number-sign=-919098903
coal=7 A=-3 clock=-249542304 hourglass=1 map-marker=-866050913 number-sign=-919098903
coal=7 A=-3 clock=-249542304 map-marker=-866050913 number-sign=-919098903
nothing]])
  -- three frames on six signals
  check({ SIX .. SEED .. "send('hello', to='mall')\n", SIX .. MALL }, {}, 300, "hello", [[
D=1
nothing
A=249542304 B=-1103274201 C=-866050913 E=1 red=43
A=249542304 B=-1103274201 C=-866050913 D=1 E=1 red=43
A=249542304 B=-1103274201 C=-866050913 E=1 red=43
A=249542304 B=-1103274201 C=-866050913 D=1 E=1 red=43
A=249542304 B=-1103274201 C=-866050913 E=1 red=43
A=249542305 B=-640662034 C=-866050913 E=257 red=1751477356
A=249542305 B=-640662034 C=-866050913 D=1 E=257 red=1751477356
A=249542305 B=-640662034 C=-866050913 E=257 red=1751477356
A=249542306 B=628228889 C=-866050913 E=641 red=1862270976
A=249542306 B=628228889 C=-866050913 D=1 E=641 red=1862270976
A=249542306 B=628228889 C=-866050913 E=641 red=1862270976
nothing]])
  -- one signal, with two receivers of which only one has the name
  check({ ONE .. SEED .. "send('hello', to='mall')\n", ONE .. MALL, ONE_GET }, {}, 300, "hello", [[
A=67108864
nothing
A=983052
A=3080204
A=2166495
A=69343
A=177824
A=2274976
A=2304632
A=207480
A=274324
A=2371476
A=2477153
A=380001
A=400543
A=2497695
A=2555904
A=458752
A=524331
A=2621483
A=2713701
A=616549
A=683116
A=2780268
A=2846464
A=749312
A=786432
A=137101312
A=136314880
A=69206016
A=68157440
A=1048576
nothing]])
end)

-- The programs of released versions, from git. Processors keep them, so they must understand this version and
-- the other way round.
local function released()
  local out = {}
  local p = io.popen("git tag --list \"v*\"")
  for tag in p:read("*a"):gmatch("v%d+%.%d+%.%d+") do
    local f = io.popen("git show " .. tag .. ":programs/network.lua")
    out[#out + 1] = { tag = tag, source = assert(load(f:read("*a"):gsub("\r\n", "\n"), tag, "t", {}))() }
    f:close()
  end
  p:close()
  assert(#out > 0, "no version tags: run `git fetch --tags`")
  return out
end
test("this version and the released ones understand each other", function()
  local MODES = { IMPORT, SHARED, ONE }
  local VALUES = "[1, 'text', 2.5, None, True, (1, 2), {'a': [3]}, 'x' * 90]"
  local function build(w, red, green, src, old)
    local p, e = w.build({ player = 1, tags = { macroprocessor_source = src, macroprocessor_imports = old and { ["std.network"] = old } } })
    assert(p.compile_error == nil, p.compile_error)
    for _, side in ipairs({ "input", "output" }) do
      w.wire(red, "red", e, side .. "_red")
      w.wire(green, "green", e, side .. "_green")
    end
    eq(old == nil or w.storage.import_texts[p.import_ids["std.network"]] == old, true)
    return p
  end
  for _, version in ipairs(released()) do
    for i, head in ipairs(MODES) do
      local w = world()
      local red, green = w.constant({}), w.constant({ { "item", "coal", 7 } })
      local procs = {}
      for n, old in ipairs({ version.source, false }) do
        -- both send, and print what the other one sends
        procs[n] = build(w, red, green, head .. "on_receive(lambda m: print(m == " .. VALUES .. " or m))\nwait(20)\nsend(" .. VALUES
          .. ")\nsend(input.green)\nsend('end')\n", old or nil)
      end
      w.tick(i == 3 and 6000 or 3000)
      for n, p in ipairs(procs) do
        local text = w.log(p)
        assert(text:find("True\n{'coal': 7}\nend", 1, true), version.tag .. ", mode " .. i .. ", processor " .. n .. ":\n" .. text)
      end
    end
  end
end)

test("a save keeps the queue and the receiver going", function()
  local t = network({ IMPORT .. "for i in range(6): send(i)\n", GET })
  t.tick(110)
  local l = add_signals(World.load(t.w.save(), options()))
  l.tick(600)
  local logs = {}
  for _, p in pairs(l.storage.processors) do logs[#logs + 1] = l.log(p) end
  assert(table.concat(logs, "|"):find("0\n1\n2\n3\n4\n5", 1, true), table.concat(logs, "|"))
end)

assert(loadfile("tests/receive.lua"))({ test = test, eq = eq, world = world, network = network, add_signals = add_signals,
  options = options, World = World, lines_of = lines_of })
assert(loadfile("tests/board.lua"))({ test = test, eq = eq, world = world, read = read })
assert(loadfile("tests/help.lua"))({ test = test, eq = eq, world = world, proto = proto })

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
