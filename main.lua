return function(mod)
  local compile = loadstring or load
  local function module(file)
    return assert(compile(assert(mod:read(file)), "@" .. mod.path .. "/" .. file))()
  end
  local version = require("src.core.GameVersion")
  local supported = {
    red = true, blue = true, yellow = true, gold = true, silver = true,
    crystal = true, firered = true, leafgreen = true,
    emerald = true, ruby = true, sapphire = true,
  }
  assert(supported[version.get()], "Modern Field Moves: unsupported game")
  -- Everything below runs under the failure guard: a game update that breaks
  -- the mod turns it off with an in-game notice instead of crashing.
  local guard = module("guard.lua")(mod)
  return guard.load(function()
    local api, scope = guard.api, nil
    if version.generation() ~= 3 then
      local gameClass
      if version.generation() == 2 then gameClass = require("src.core.Game2")
      else gameClass = require("src.core.Game") end
      api, scope = module("lifecycle.lua")(api, gameClass, guard)
    end
    local policy = module("field_user.lua")(api)
    guard.onTeardown(policy.dispose)
    if version.generation() == 3 then return module("gen3.lua")(api, policy, guard) end
    local map = module("town_map.lua")(api, module("map_cursor.lua")(api), guard)
    -- Crystal's scripted Flash wall is absent in Gold/Silver. Keep that edition
    -- capability separate from ordinary darkness and from the Gen3 adapter.
    local editions = { gold = {}, silver = {}, crystal = { flashPuzzle = true } }
    local edition = editions[version.get()] or {}
    return module(version.generation() == 2 and "gen2.lua" or "gen1.lua")(
      api, policy, map, module("lighting.lua"), scope, edition, guard)
  end)
end
