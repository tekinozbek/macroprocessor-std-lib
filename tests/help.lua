-- Tests of the help of the programs. Run by tests/run.lua.
local T = ...
local test, eq, proto = T.test, T.eq, T.proto

test("help(std.network): the functions, and all about each one", function()
  local doc = T.world().require("script.doc")
  local source = proto.data.programs.network.source
  local page = doc.program("std.network", source)
  local list = page:match("## Functions\n(.*)\n\nhelp")
  local shown = {}
  for line in list:gmatch("[^\n]+") do
    if line:find("^  %S") then shown[#shown + 1] = line:match("[%w_]+") end
  end
  eq(table.concat(shown, " "), "use_signals send on_receive wait_receive")
  for _, name in ipairs(shown) do
    local text = doc.func("std.network", source, name)
    assert(not text:find("has no help", 1, true), name)
    page = page .. "\n" .. text
  end
  for line in page:gmatch("[^\n]+") do assert(#line <= 83, line) end
end)
