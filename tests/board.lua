-- Runs the in-game test board (tests/ingame) outside the game. The radars of one channel are one wire here.
-- tests/game.sh builds the real blueprints in the game.
local T = ...
local test, eq, world, read = T.test, T.eq, T.world, T.read

local TESTS = { "01_whole_wire", "02_ten_signals", "03_one_signal", "04_names", "05_wait_receive", "06_two_wires",
  "07_many_senders", "08_groups" }

local function signals(list, kind)
  local out = {}
  for name, count in list:gmatch("\n#@ " .. kind .. " (%S+) (%S+)") do
    out[#out + 1] = { name:find("^signal%-") and "virtual" or "item", name, tonumber(count) }
  end
  return out
end

for _, name in ipairs(TESTS) do
  test("in-game board: " .. name, function()
    local w = world()
    local source = read("tests/ingame/" .. name .. ".py")
    local red, green = w.constant(signals(source, "red")), w.constant({})
    local function station(src, both)
      local p, e = w.build({ source = src, player = 1 })
      eq(p.compile_error, nil, name)
      for _, side in ipairs({ "input", "output" }) do
        w.wire(red, "red", e, side .. "_red")
        if both then w.wire(green, "green", e, side .. "_green") end
      end
      return p, e
    end
    local p, e = station(source)
    w.wire(w.constant(signals(source, "green")), "green", e, "input_green")
    w.tick(700) -- the helpers are built later
    local helpers = {}
    for line in source:gmatch("\n#@ helper ([^\n]+)") do
      local program = read("tests/ingame/helpers/" .. line:match("^%S+") .. ".py")
      for key, text in line:gmatch("(%w+)=(%S+)") do program = program:gsub("{" .. key .. "}", text) end
      helpers[#helpers + 1] = station(program, line:find("both-wires", 1, true) ~= nil)
    end
    assert(#helpers >= 1 and #helpers <= 3)
    for _ = 1, 170 do
      w.tick(100)
      if not w.network(e, "output_green"):find("signal-yellow", 1, true) then break end
    end
    eq(w.network(e, "output_green"), "signal-green=1", w.log(p))
    for _, h in ipairs(helpers) do assert(h.vm.status ~= "error", h.vm.error) end
  end)
end

test("in-game board: all of its tests are run here, on channels of their own", function()
  local windows = package.config:sub(1, 1) == "\\"
  local pipe = io.popen(windows and "dir /b tests\\ingame" or "ls tests/ingame")
  local found, channels = {}, {}
  for file in pipe:lines() do
    local name = file:match("^(%d%d_.*)%.py")
    if name then found[#found + 1] = name end
    if name or file:find("^planets%.py") then
      local channel = read("tests/ingame/" .. file:match("^%S+")):match("\n#@ channel (%S+)")
      assert(channel and not channels[channel], file)
      channels[channel] = true
    end
  end
  pipe:close()
  table.sort(found)
  eq(table.concat(found, " "), table.concat(TESTS, " "))
end)

test("in-game board: the summary", function()
  local w = world()
  local results = w.constant({})
  local p, e = w.build({ source = read("tests/ingame/summary.py"):gsub("{tests}", "3"), player = 1 })
  w.wire(results, "green", e, "input_green")
  local function shows(want, ...)
    w.set(results, { ... })
    w.tick(100)
    eq(w.network(e, "output_green"), want .. "=1", w.log(p))
  end
  shows("signal-yellow", { "virtual", "signal-yellow", 3 })
  shows("signal-yellow", { "virtual", "signal-yellow", 1 }, { "virtual", "signal-green", 2 })
  shows("signal-red", { "virtual", "signal-red", 1 }, { "virtual", "signal-green", 2 })
  shows("signal-green", { "virtual", "signal-green", 3 })
  shows("signal-yellow", { "virtual", "signal-green", 2 })
  w.tick(18000)
  eq(w.network(e, "output_green"), "signal-red=1")
end)

test("in-game board: the test between planets", function()
  local w = world()
  local red, list = w.constant({}), {}
  for i = 1, 2 do
    local _, e = w.build({ source = read("tests/ingame/planets.py"), player = 1 })
    w.wire(red, "red", e, "input_red")
    w.wire(red, "red", e, "output_red")
    w.tick(700)
    list[i] = e
    if i == 1 then eq(w.network(e, "output_green"), "signal-yellow=1", "alone") end
  end
  w.tick(1500)
  for i = 1, 2 do eq(w.network(list[i], "output_green"), "signal-green=1", i) end
end)
