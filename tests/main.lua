-- Modern Field Moves engine regression tests. Not part of the mod package.
-- Runs the mod against a real, extracted gen1recomp build under LÖVE:
--   lovec tests <engineDir> <modDir> <reportFile>
-- Normally started by tests/run.ps1.
local lines, totals = {}, { pass = 0, fail = 0 }
local function log(...) lines[#lines + 1] = table.concat({ ... }, " ") end
local function check(name, ok, detail)
  totals[ok and "pass" or "fail"] = totals[ok and "pass" or "fail"] + 1
  local shown = detail ~= nil and (" -- " .. tostring(detail):gsub("\n", "\\n")) or ""
  log(ok and "PASS" or "FAIL", name .. shown)
end

local engine, modDir
local function slurp(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

-- Every engine module and function the mod requires or replaces. A missing
-- entry here means an engine update moved something the mod depends on.
local SEAMS = {
  ["src.core.Game"] = { "reset" },
  ["src.core.Game2"] = { "reset" },
  ["src.core.Game3"] = { "reset", "returnToTitle" },
  ["src.world.OverworldController"] = { "tryCut", "trySurf", "useStrengthFieldMove",
    "useFlashFieldMove", "useCutFieldMove", "useSurfFieldMove", "setDark" },
  ["src.ui.TownMap"] = { "new" },
  ["src.world.gen2.FieldMoves"] = { "hasBadge", "partyMoveUser", "flyFromMenu",
    "BADGE", "TEXT", "FROM_MENU" },
  ["src.world.gen2.World"] = { "runOverworldFieldMove", "runQueuedFieldMove",
    "useFieldMove", "runFieldMove", "busy", "acceptsMenuInput", "flyPoints",
    "fieldContext", "currentLandmarkId", "flyTo", "playMapMusic", "engineFlagId",
    "applyPalettes", "refreshMapImages", "hour", "showText" },
  ["src.ui.gen2.Pokegear"] = { "new", "stopRadio", "switchCard", "card", "update",
    "mapLandmark", "mapCursorIndex", "region", "landmarkIndex" },
  ["src.ui.gen2.StartMenu"] = { "new", "close" },
  ["src.world.gen2.Palettes"] = { "isDarkness" },
  ["src.world.gen2.UnownWords"] = { "wallOpened", "CHAMBER_MAPS" },
  ["src.core.game3.field_moves"] = { "badgeFlag", "normalizeMoveId", "partyMoveUser",
    "getMonName", "flyFromMenu", "fromMenu", "tryCutOW", "trySurfOW", "tryStrengthOW",
    "tryRockSmashOW", "tryWaterfallOW", "hasBadge", "MOVES", "MOVE_NAME_BY_ID",
    "TEXT", "SYS_FLAGS" },
  ["src.core.game3.field"] = { "flyDestination", "flyTo", "executeFieldMove",
    "holdInput", "rseWaterScript" },
  ["src.core.game3.map"] = { "currentDef" },
  ["src.core.game3.field_view"] = { "getFlashLevel" },
  ["src.core.game3.runtime"] = { "getSession", "isActive" },
  ["src.core.game3.scripting.space"] = { "scriptKey" },
  ["src.core.game3.scripting.flags"] = { "getFlag", "getVar", "setVar", "IDS", "VAR_IDS" },
  ["src.core.game3.scripting.ctx"] = { "VAR_RESULT" },
  ["src.core.game3.scripting.opcodes"] = { "key", "STD" },
  ["src.core.game3.scripting.text_ir"] = { "fromAscii", "toTextBox" },
  ["src.core.game3.items_data"] = { "toNumericId", "FIRST_HM" },
  ["src.core.game3.pokemon"] = { "isEgg" },
  ["src.core.game3.quest_log_recorder"] = { "event" },
  ["src.core.game3.field_move_show_mon"] = { "start" },
  ["src.core.game3.dive"] = { "tryDiveDown", "tryEmerge", "useDive", "isUnderwaterMap" },
  ["src.core.game3.field_effects"] = { "doFieldEffect", "fldeffName", "fieldEffectArgument" },
  ["src.core.game3.task"] = { "spawn", "cancel" },
  ["src.core.game3.player"] = {},
  ["src.core.game3.rom_text"] = { "overrides" },
  ["src.core.game3.constants"] = { "of" },
  ["src.ui.game3.region_map"] = { "handleInput", "isOpen", "inputReady", "currentMapSec",
    "currentLocationName", "selectedMapsecType", "MAPSECTYPE", "flyBlockedByMapType",
    "mapsecType", "isFlagSet", "show", "state", "canGuideCursor" },
  ["src.ui.game3.message"] = { "show", "showStay", "isOpen", "close", "tick", "draw",
    "setSpeedUp", "isWaiting", "advance" },
  ["src.ui.game3.choice"] = { "reset", "draw", "move", "confirm", "cancel", "yesNo" },
  ["src.ui.game3.stack"] = { "push", "pop", "top" },
  ["src.ui.game3.start_menu"] = { "close" },
  ["src.ui.game3.party_menu"] = { "returnFromFlyMap" },
  ["src.ui.game3.rse.pokenav.init"] = { "active", "MODE", "MENU" },
  ["src.ui.game3.rse.pokenav.region_map"] = { "callback", "FUNC" },
  ["src.ui.game3.rse.pokenav.gfx"] = { "drawHelpBar" },
  ["src.ui.game3.rse.region_map"] = { "frame", "flyWarpDestination", "mapSecType",
    "mapName", "active", "TYPE" },
}

local function testCompile()
  for _, f in ipairs({ "main.lua", "common.lua", "field_user.lua", "lifecycle.lua",
      "lighting.lua", "map_cursor.lua", "town_map.lua", "gen1.lua", "gen2.lua",
      "gen3.lua", "gen3_rse.lua", "options_schema.lua" }) do
    local src = slurp(modDir .. "/" .. f)
    local fn, err = src and loadstring(src, "@" .. f)
    check("compile " .. f, fn ~= nil, err or (not src and "missing file") or nil)
  end
end

local function testSeams()
  local names = {}
  for name in pairs(SEAMS) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local ok, module = pcall(require, name)
    if not ok or type(module) ~= "table" then
      check("seam " .. name, false, ok and "not a table" or module)
    else
      local missing = {}
      for _, key in ipairs(SEAMS[name]) do
        if module[key] == nil then missing[#missing + 1] = key end
      end
      check("seam " .. name, #missing == 0,
        #missing > 0 and ("missing " .. table.concat(missing, ", ")) or nil)
    end
  end
end

-- Minimal mod/game doubles. Engine modules stay real.
local function harness(opts)
  local mod = { id = "surf_without_hm_red", path = modDir,
    options = { define = function() end, get = function(_, key) return opts[key] end },
    events = { on = function() return function() end end },
    hooks = { wrap = function() return function() end end },
    ui = { insertBefore = function() end } }
  function mod:read(file) return slurp(modDir .. "/" .. file) end
  local function module(file) return assert(loadstring(mod:read(file), "@" .. file))() end
  local restore = {}
  local scope = { active = true }
  function scope.wrap(owner, key, make)
    restore[#restore + 1] = { owner, key, owner[key] }
    owner[key] = make(owner[key])
  end
  local function undo()
    for i = #restore, 1, -1 do restore[i][1][restore[i][2]] = restore[i][3] end
  end
  return mod, module, scope, undo
end

local function texts()
  return {
    _UseCutText = "{STRBUF} used\nCUT!{DONE}",
    _UsedStrengthText = "{STRBUF} used\nSTRENGTH!{DONE}",
    _BadgeRequiredText = "Sorry! A new BADGE\nis required.{DONE}",
    _BlindingFlashText = "A blinding FLASH\nlights the area!{DONE}",
    _CanMoveBouldersText = "{RAM:wNameBuffer} can\nmove boulders.{DONE}",
  }
end

local function testGen2()
  local opts = { field_move_user = "generic", hm_requirement = "hm_badge",
    light_mode = "manual", confirm_prompts = "on" }
  local mod, module, scope, undo = harness(opts)
  local ok, err = pcall(function()
    local policy = module("field_user.lua")(mod)
    local World = require("src.world.gen2.World")
    module("gen2.lua")(mod, policy, { gen2 = function() end }, module("lighting.lua"),
      scope, { flashPuzzle = true })

    local first = { species = "BULBASAUR", nickname = "BULBA", moves = { "CUT", "STRENGTH" } }
    local second = { species = "ONIX", nickname = "ROCKY", moves = { "STRENGTH" } }
    local game = { data = { pokemon = {}, text = texts() },
      save = { party = { first, second }, inventory = { HM_CUT = 1, HM_STRENGTH = 1 },
        player = { badges = {} } } }
    local shown, pending = {}, nil
    local world = setmetatable({ game = game, map = { id = 1 }, player = {} }, { __index = World })
    function world:showText(text, onDone) shown[#shown + 1] = text; pending = onDone end
    world.playSfx, world.playMonCry, world.replaceBlock = function() end, function() end, function() end
    world.applyPalettes = function() return false end
    world.busy = function() return false end
    local function run(result)
      shown, pending = {}, nil
      local okRun, e = pcall(world.runFieldMove, world, result)
      return okRun and shown[1] or ("error: " .. tostring(e))
    end

    check("gen2 CUT generic text",
      run({ ok = true, action = "cut", mon = first, text = "_UseCutText" }) == "CUT\nwas used!")
    opts.field_move_user = "known_move"
    local t = run({ ok = true, action = "cut", mon = first, text = "_UseCutText" })
    check("gen2 CUT known-move text", t == "BULBA used\nCUT!", t)
    t = run({ ok = true, action = "strength", mon = second, text = "_UsedStrengthText" })
    check("gen2 STRENGTH keeps party-menu pick", t == "ROCKY used\nSTRENGTH!", t)
    if pending then pending() end
    local okAfter, after = pcall(world.romLine, world, world.fieldMove and world.fieldMove.text)
    check("gen2 STRENGTH later line", okAfter and after == "ROCKY can\nmove boulders.", after)
    opts.field_move_user = "generic"
    t = run({ ok = true, action = "flash", mon = first, text = "_BlindingFlashText" })
    check("gen2 FLASH/LIGHT text", t == "FLASH\nwas used!", t)

    game.save.inventory = {}
    shown = {}
    local okUse, e = pcall(world.useFieldMove, world, "CUT", first)
    check("gen2 blocked party-menu text", okUse and shown[1] == "Sorry! A new BADGE\nis required.",
      okUse and shown[1] or e)
  end)
  undo()
  check("gen2 suite ran", ok, err)
end

local function testGen1()
  local opts = { field_move_user = "known_move", hm_requirement = "unrestricted",
    light_mode = "manual", confirm_prompts = "on" }
  local mod, module, scope, undo = harness(opts)
  local ok, err = pcall(function()
    mod.world = { useFieldAction = function() end, availableFieldActions = function() return {} end,
      flyTo = function() end, canFly = function() return false end }
    local Overworld = require("src.world.OverworldController")
    local RomText = require("src.core.RomText")
    local first = { species = "BULBASAUR", nickname = "BULBA", moves = { { id = "STRENGTH" } } }
    local second = { species = "ONIX", nickname = "ROCKY", moves = { { id = "STRENGTH" } } }
    local game = { data = { pokemon = {}, text = texts() },
      save = { party = { first, second }, inventory = {}, flags = {} } }
    mod.game = game
    -- Probe in place of the native method: record the actor and the text it
    -- would print, without needing a live overworld.
    local seen = {}
    local native = Overworld.useStrengthFieldMove
    Overworld.useStrengthFieldMove = function(_, mon, onClose)
      seen.mon, seen.onClose = mon, onClose
      seen.text = RomText(game.data, "_UsedStrengthText", nil)
      seen.after = RomText(game.data, "_CanMoveBouldersText", nil)
      return true
    end
    local policy = module("field_user.lua")(mod)
    module("gen1.lua")(mod, policy, { hasRedMap = function() return false end },
      module("lighting.lua"), scope)
    local close = function() end
    Overworld.useStrengthFieldMove({}, second, close)
    check("gen1 STRENGTH keeps party-menu pick", seen.mon == second, seen.mon and seen.mon.nickname)
    check("gen1 STRENGTH text names the pick", seen.text == "ROCKY used\nSTRENGTH!{DONE}", seen.text)
    check("gen1 STRENGTH boulder line", seen.after == "ROCKY can\nmove boulders.{DONE}", seen.after)
    check("gen1 STRENGTH keeps onClose", seen.onClose == close)
    Overworld.useStrengthFieldMove({}, nil, close)
    check("gen1 STRENGTH without a pick uses a knower", seen.mon == first, seen.mon and seen.mon.nickname)
    check("gen1 text overlay is undone", game.data.text._UsedStrengthText == texts()._UsedStrengthText)
    undo()
    Overworld.useStrengthFieldMove = native
  end)
  undo()
  check("gen1 suite ran", ok, err)
end

function love.load(args)
  engine, modDir = args[1], args[2]
  local report = args[3]
  table.insert(package.loaders, 2, function(name)
    local base = engine .. "/" .. name:gsub("%.", "/")
    for _, path in ipairs({ base .. ".lua", base .. "/init.lua" }) do
      local src = slurp(path)
      if src then return assert(loadstring(src, "@" .. path)) end
    end
  end)
  local GameVersion = require("src.core.GameVersion")
  if GameVersion.set then pcall(GameVersion.set, "crystal") end

  testCompile()
  testSeams()
  testGen1()
  testGen2()

  log(string.format("TOTAL pass=%d fail=%d", totals.pass, totals.fail))
  local f = io.open(report, "wb")
  f:write(table.concat(lines, "\n"), "\n")
  f:close()
  love.event.quit(totals.fail == 0 and 0 or 1)
end
