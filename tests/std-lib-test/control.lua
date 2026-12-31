-- Tests the library in the real game. See tests/game.sh.
local OUT = "std-lib-test.txt"
local failures = 0

local function write(text) helpers.write_file(OUT, text .. "\n", true) end
local function same(what, got, want)
  got, want = serpent.line(got), serpent.line(want)
  local ok = got == want
  if not ok then failures = failures + 1 end
  write((ok and "ok    " or "FAIL  ") .. what .. (ok and "" or ": got " .. got .. ", want " .. want))
end
local function finish(run) write((failures == 0 and "RESULT PASS " or "RESULT FAIL ") .. run) end

local C = defines.wire_connector_id
local function put(surface, name, x, y)
  return assert(surface.create_entity({ name = name, position = { x, y }, force = "player", raise_built = true }), "no " .. name)
end

local function put_ground(surface, x)
  surface.request_to_generate_chunks({ x, 0 }, 1)
  surface.force_generate_chunk_requests()
  local tiles = {}
  for tx = x - 8, x + 8 do for ty = -8, 8 do tiles[#tiles + 1] = { name = "landfill", position = { tx, ty } } end end
  surface.set_tiles(tiles)
  for _, e in pairs(surface.find_entities_filtered({ area = { { x - 8, -8 }, { x + 9, 9 } } })) do
    if e.type ~= "character" then e.destroy() end
  end
end

-- A powered processor that runs source.
local function build(surface, x, source)
  put_ground(surface, x)
  put(surface, "electric-energy-interface", x + 3, -3)
  put(surface, "medium-electric-pole", x + 1.5, -0.5)
  local p = put(surface, "macroprocessor", x, 0)
  if source then same("it compiles", remote.call("macroprocessor", "set_source", p.unit_number, source), nil) end
  return p
end
-- ... with a radar, and one red wire for its input and output. Without a channel the radar is in Surface mode.
local function station(surface, x, channel, source)
  local p = build(surface, x, source)
  local radar = put(surface, "radar", x, 3) -- (within reach of the pole)
  if channel then
    local behavior = radar.get_or_create_control_behavior()
    behavior.mode = defines.control_behavior.radar.mode.universe
    behavior.universe_channel = { type = "virtual", name = channel }
  end
  for _, side in ipairs({ "input", "output" }) do
    assert(p.get_wire_connector(C["combinator_" .. side .. "_red"], true)
      .connect_to(radar.get_wire_connector(C.circuit_red, true)), "no wire")
  end
  return p
end
local function log(p) return table.concat(remote.call("macroprocessor", "get_state", p.unit_number).log, "\n") end

-- Everyone sends at the same time to everyone, and to the next one by name.
local function chat(group, i, n, signals)
  return ([[
from std.network import send, on_receive, use_signals
USE
on_receive(lambda msg: print("got", msg))
on_receive(lambda msg: print("got", msg), name="ME")
for i in range(3):
    send(["GROUP", ME, i])
send({"iron-plate": 500, "note": "hello", "list": [1, 2.5, None]}, to="NEXT")
]]):gsub("USE", signals and "use_signals('" .. signals .. "')\noutput.red.Z = 1" or ""):gsub("GROUP", group):gsub("ME", i):gsub("NEXT", i % n + 1)
end

-- The board run: pastes the blueprints of tests/ingame, as a player with robots would, and connects power
local BLUEPRINTS = require("blueprints") -- (made by tests/game.sh, empty in the other runs)
local function paste(surface, text, width)
  surface.request_to_generate_chunks({ width / 2, 0 }, math.ceil(width / 64) + 1)
  surface.force_generate_chunk_requests()
  for x = 0, width, 8 do put_ground(surface, x) end
  local inventory = game.create_inventory(1)
  same("the blueprint can be imported", inventory[1].import_stack(text), 0)
  local ghosts = inventory[1].build_blueprint({ surface = surface, force = "player", position = { width / 2, 0 }, build_mode = defines.build_mode.forced })
  same("it has something to build", #ghosts > 0, true)
  local built = {}
  for _, ghost in pairs(ghosts) do
    local _, e = ghost.silent_revive({ raise_revive = true })
    built[#built + 1] = assert(e, "not built")
  end
  inventory.destroy()
  local last
  for _, pole in pairs(surface.find_entities_filtered({ name = "medium-electric-pole" })) do
    if not last or pole.position.x > last.position.x then last = pole end
  end
  put(surface, "electric-energy-interface", last.position.x + 2, last.position.y - 1)
  return built
end
local function result(lamp)
  local signals = lamp.get_signals(C.circuit_green) or {}
  return #signals == 1 and signals[1].signal.name or serpent.line(signals)
end
local function lamps()
  local list = {}
  for _, surface in pairs(game.surfaces) do
    for _, lamp in pairs(surface.find_entities_filtered({ name = "small-lamp" })) do list[#list + 1] = lamp end
  end
  return list
end
local function board_tick(n)
  if n % 50 ~= 0 then return end
  local list, green = lamps(), 0
  for _, lamp in pairs(list) do if result(lamp) == "signal-green" then green = green + 1 end end
  if green == #list and not storage.green then
    storage.green = n
    write("all lamps are green after " .. n .. " ticks")
  end
  if n ~= 9000 then return end
  same("lamps", #list, 11) -- eight tests, the summary and two planets
  for _, lamp in pairs(list) do same("the lamp at " .. lamp.position.x .. " on " .. lamp.surface.name .. " is green", result(lamp), "signal-green") end
  for _, surface in pairs(game.surfaces) do
    for _, p in pairs(surface.find_entities_filtered({ name = "macroprocessor" })) do
      local state = remote.call("macroprocessor", "get_state", p.unit_number)
      same((p.combinator_description or "") .. ": no error", state.error or state.compile_error, nil)
      if failures > 0 then write(log(p)) end
    end
  end
  finish("board")
end

-- The save run: built when the map is made, checked after it was saved and loaded
script.on_init(function()
  if #game.players > 0 then return end -- (the editor run)
  if BLUEPRINTS[1] then
    storage.board = true
    paste(game.surfaces[1], BLUEPRINTS[1], 72)
    for _, name in ipairs({ "one planet", "another planet" }) do paste(game.create_surface(name), BLUEPRINTS[2], 4) end
    return
  end
  local here, there, third = game.surfaces[1], game.create_surface("other"), game.create_surface("third")
  storage.groups = {
    universe = { { here, 0, "signal-A" }, { there, 0, "signal-A" }, { there, 20, "signal-A" } },
    ["other channel"] = { { here, 20, "signal-B" }, { there, 40, "signal-B" } },
    ["surface"] = { { here, 40 }, { here, 60 }, { here, 80 } },
    ["other surface"] = { { there, 60 }, { there, 80 } },
    -- three groups and other signals on the Surface radars of one planet
    ["letters"] = { { third, 0, nil, "ABCDEFGHIJKL" }, { third, 20, nil, "ABCDEFGHIJKL" }, { third, 40, nil, "ABCDEFGHIJKL" } },
    ["numbers"] = { { third, 60, nil, "0123456789" }, { third, 80, nil, "0123456789" } },
    ["one signal"] = { { third, 100, nil, "Y" }, { third, 120, nil, "Y" }, { third, 140, nil, "Y" } },
  }
  for name, group in pairs(storage.groups) do
    for i, s in ipairs(group) do s.p = station(s[1], s[2], s[3], (chat(name, i, #group, s[4]))) end
  end
  storage.asker = station(here, 100, "signal-C", [[
from std.network import send, wait_receive
print("nobody:", wait_receive("asker", timeout=30))
for i in range(10):
    send(["asker", i], to="double")
    print("answer", i, wait_receive("asker", timeout=1500))
]])
  storage.double = station(there, 100, "signal-C", [[
from std.network import send, wait_receive
while True:
    who, n = wait_receive("double")
    send(n * 2, to=who)
]])
  local chest = put(third, "constant-combinator", 3.5, 5.5)
  chest.get_control_behavior().get_section(1).set_slot(1, { value = { type = "item", name = "iron-plate", quality = "normal" }, min = 250 })
  assert(chest.get_wire_connector(C.circuit_red, true).connect_to(storage.groups.letters[1].p.get_wire_connector(C.combinator_input_red, true)), "no wire")
end)

-- The editor run: a player opens the editor
local function find(element, name)
  if element.name == name then return element end
  for _, child in pairs(element.children) do
    local found = find(child, name)
    if found then return found end
  end
end
local function editor()
  local player = game.players[1]
  local p = build(game.surfaces[1], math.floor(player.position.x) + 40)
  player.opened = p
  local screen = player.gui.screen
  local list = find(screen, "mp_lib_pack_list")
  same("the Library has the list", list ~= nil, true)
  if not list then return finish("editor") end
  local names = {}
  for _, row in pairs(list.children) do names[#names + 1] = row.children[1].caption end
  same("with its programs", names, { "std.network" })
  same("and how many processors run them", list.children[1].children[1].tooltip, { "macroprocessor.lib-row-tooltip", "std.network", "0" })
  local function click(element) remote.call("std-lib-test-hook", "event", "on_gui_click", { player_index = player.index, element = element, shift = false }) end
  local source = prototypes.mod_data["macroprocessor-std-lib"].data.programs.network.source
  click(list.children[1].children[1])
  same("a click shows the code", find(screen, "mp_code").text == source, true)
  click(find(screen, "mp_lib_pack_copy"))
  same("the copy button copies it", #find(screen, "mp_lib_list").children, 1)
  local input = find(screen, "mp_console_input")
  input.text = "help(std)"
  remote.call("std-lib-test-hook", "event", "on_gui_confirmed", { player_index = player.index, element = input })
  local log = table.concat(remote.call("macroprocessor", "get_state", p.unit_number).log, "\n")
  same("help(std) lists them", log:find("std.network: send, on_receive, wait_receive, use_signals", 1, true) ~= nil, true)
  input = find(screen, "mp_console_input")
  input.text = "help(std.network.send)"
  remote.call("std-lib-test-hook", "event", "on_gui_confirmed", { player_index = player.index, element = input })
  log = table.concat(remote.call("macroprocessor", "get_state", p.unit_number).log, "\n")
  same("help(std.network.send) explains the function", log:find("Sends a message to everyone without a name", 1, true) ~= nil, true)
  finish("editor")
end

script.on_event(defines.events.on_tick, function()
  storage.n = (storage.n or 0) + 1
  local n = storage.n
  if storage.board then return board_tick(n) end
  if not storage.groups then
    if n == 5 then
      local ok, e = pcall(editor)
      if not ok then write("FAIL  " .. tostring(e)) end
    end
    return
  end
  if n > 100 and n % 7 == 0 and n < 6000 then
    -- the other signals on the shared wire are always right, at the far end of the radars
    local far = storage.groups.numbers[2].p
    local iron = far.get_signal({ type = "item", name = "iron-plate" }, C.combinator_input_red)
    local z = far.get_signal({ type = "virtual", name = "signal-Z" }, C.combinator_input_red)
    if iron ~= 250 or z ~= 8 then storage.wrong = (storage.wrong or 0) + 1 end
  end
  if n == 6000 then
    same("the other signals on the shared radars were never wrong", storage.wrong, nil)
    for _, surface in pairs(game.surfaces) do
      for _, radar in pairs(surface.find_entities_filtered({ name = "radar" })) do
        same("the radar has power", radar.status, defines.entity_status.working)
      end
    end
    for name, group in pairs(storage.groups) do
      for i, s in ipairs(group) do
        local text, want = log(s.p), 1
        for j = 1, #group do
          for k = 0, 2 do
            if j ~= i then
              want = want + 1
              same(name .. " " .. i .. " heard " .. j .. ", message " .. k, text:find("got ['" .. name .. "', " .. j .. ", " .. k .. "]", 1, true) ~= nil, true)
            end
          end
        end
        same(name .. " " .. i .. " got the message to its name", text:find("got {'iron-plate': 500, 'note': 'hello', 'list': [1, 2.5, None]}", 1, true) ~= nil, true)
        same(name .. " " .. i .. " got nothing else, and nothing twice", select(2, text:gsub("got ", "")), want)
        same("no error", remote.call("macroprocessor", "get_state", s.p.unit_number).error, nil)
        if failures > 0 then write(text) end
      end
    end
    local answers = { "nobody: None" }
    for i = 0, 9 do answers[#answers + 1] = "answer " .. i .. " " .. i * 2 end
    local text = log(storage.asker)
    local got = {}
    for line in text:gmatch("[^\n]+") do got[#got + 1] = line:match("nobody: .*") or line:match("answer .*") end
    same("wait_receive: ten questions and answers between two planets", got, answers)
    same("no error", remote.call("macroprocessor", "get_state", storage.double.unit_number).error, nil)
    finish("save")
  end
end)
