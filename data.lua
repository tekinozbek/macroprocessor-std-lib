-- Gives the programs to Macroprocessor. How this works: docs/library-mods.md in the
-- Macroprocessor repo.
local programs = {}
for _, name in ipairs({ "network" }) do
  programs[name] = { source = require("programs." .. name) }
end

data:extend({ {
  type = "mod-data",
  name = "macroprocessor-std-lib",
  data_type = "macroprocessor-library",
  localised_name = { "macroprocessor-std-lib.title" },
  localised_description = { "macroprocessor-std-lib.tooltip" },
  data = { prefix = "std", programs = programs },
} })
