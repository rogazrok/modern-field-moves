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
      "gen3.lua", "gen3_rse.lua", "options_schema.lua", "guard.lua" }) do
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

-- The failure guard: a broken replacement must fall back to native, turn the
-- whole mod off, and show the notice through render.hud instead of crashing.
local function guardHarness()
  local hooks, events = {}, {}
  local files = {}
  local mod = { id = "surf_without_hm_red", version = "test", path = modDir,
    manifest = { github = "rogazrok/modern-field-moves" } }
  mod.cache = {
    read = function(_, name) return files[name] end,
    write = function(_, name, bytes) files[name] = bytes; return true end,
  }
  mod.hooks = { wrap = function(_, name, cb, priority)
    hooks[name] = cb
    return function() hooks[name] = nil end
  end }
  mod.events = { on = function(_, name, cb)
    events[name] = cb
    return function() events[name] = nil end
  end }
  local guard = assert(loadstring(slurp(modDir .. "/guard.lua"), "@guard.lua"))()(mod)
  return guard, hooks, events, files
end

local function testGuardLog()
  local guard, hooks, _, files = guardHarness()
  guard.api.hooks:wrap("ui.start_menu.items", function() error("rows moved") end)
  for _ = 1, 3 do pcall(hooks["ui.start_menu.items"], function(r) return r end, {}) end
  local log = files["guard.log"] or ""
  check("log: hook error is written", log:find("Hook error (mod stays on)", 1, true) ~= nil, log)
  check("log: header names versions", log:find("Modern Field Moves test | gen1recomp", 1, true) ~= nil)
  local _, count = log:gsub("Hook error", "")
  check("log: repeated error written once", count == 1, count)
  check("log: hook error shows no notice", not guard.tripped and hooks["render.hud"] == nil)
  guard.slot(function() end, function() error("gen2.lua:104: attempt to index field 'TEXT'") end,
    "runFieldMove")()
  log = files["guard.log"]
  check("log: crash is written with place and error",
    log:find("MOD TURNED OFF", 1, true) and log:find("where:  runFieldMove", 1, true)
    and log:find("field 'TEXT'", 1, true) ~= nil, log)
  check("log: notice points to the file", guard.logged == true)

  local guard2, _, _, files2 = guardHarness()
  pcall(guard2.load, function() error("main.lua:9: seam missing") end)
  check("log: startup failure is written",
    (files2["guard.log"] or ""):find("Mod could not start", 1, true) ~= nil)

  local guard3, _, _, files3 = guardHarness()
  files3["guard.log"] = string.rep("x", 70 * 1024)
  guard3.trip("big")
  check("log: file stays bounded", #files3["guard.log"] <= 64 * 1024 + 64
    and files3["guard.log"]:find("big", 1, true) ~= nil)

  local bare = assert(loadstring(slurp(modDir .. "/guard.lua"), "@guard.lua"))()({
    id = "x", hooks = { wrap = function() return function() end end },
    events = { on = function() return function() end end } })
  check("log: no cache is not an error", pcall(bare.trip, "no cache"))
end

local function testGuard()
  local guard, hooks = guardHarness()
  check("guard idle has no per-frame hook", hooks["render.hud"] == nil)
  local nativeRuns = 0
  local native = function(x) nativeRuns = nativeRuns + 1; return "native", x end
  local slot = guard.slot(native, function(x) return "mod", x end, "ok")
  local a, b = slot(1)
  check("guard slot passes results", a == "mod" and b == 1 and not guard.tripped)

  local broken = guard.slot(native, function() error("engine moved") end, "broken")
  local okCall, r1, r2 = pcall(broken, 7)
  check("guard slot does not crash", okCall, r1)
  check("guard slot falls back to native", r1 == "native" and r2 == 7 and nativeRuns == 1)
  check("guard trips", guard.tripped and tostring(guard.reason):find("engine moved") ~= nil)
  check("guard installs notice", type(hooks["render.hud"]) == "function")
  slot(2)
  check("tripped slot is native", nativeRuns == 2)

  local guard2 = guardHarness()
  local runs = 0
  local probe = guard2.probe(function() runs = runs + 1 end)
  local after = guard2.slot(function() runs = runs + 1 end, function()
    probe(); error("late failure")
  end)
  pcall(after)
  check("guard never runs native twice", runs == 1, runs)

  local guard3, hooks3 = guardHarness()
  local hookRemoved = false
  guard3.onTeardown(function() hookRemoved = true end)
  -- The engine runs hooks and events under its own pcall: their errors are
  -- logged and skipped, never a crash, so they must not turn the mod off.
  local okHook = pcall(function()
    guard3.api.hooks:wrap("ui.start_menu.items", function() error("menu broke") end)
    return hooks3["ui.start_menu.items"](function(rows) return rows end, {})
  end)
  check("hook error goes to the engine chain", not okHook)
  check("hook error does not show the notice", not guard3.tripped
    and hooks3["render.hud"] == nil)
  local g6, h6, e6 = guardHarness()
  g6.api.events:on("game.ready", function() error("event broke") end)
  local okEvent = pcall(e6["game.ready"], {})
  check("event error goes to the engine", not okEvent)
  check("event error does not show the notice", not g6.tripped and h6["render.hud"] == nil)
  local okTable = pcall(guard3.slot(function() end, function() error({ signal = true }) end))
  check("engine signal errors pass through", not okTable and not guard3.tripped)
  -- A callback the engine calls directly crashes the game: that trips.
  guard3.fn(function() error("prompt broke") end, nil, "prompt")()
  check("callback error trips", guard3.tripped)
  local rows = hooks3["ui.start_menu.items"](function(r) return r end, { "SAVE" })
  check("tripped hook passes through", rows and rows[1] == "SAVE")
  check("teardown is deferred to a safe frame", not hookRemoved)
  hooks3["render.hud"](function() end, {}, { gameX = 0, gameY = 0, gameWidth = 640,
    gameHeight = 576, scale = 4 })
  check("teardown runs on the next frame", hookRemoved)
  local step = hooks3["input.step"]
  check("notice takes input while open", type(step) == "function" and guard3.noticeOpen())
  local game = { input = { pressQueue = { "up", "select" } } }
  local passed = false
  step(function() passed = true end, game, 1 / 60)
  check("notice swallows other buttons", #game.input.pressQueue == 0
    and guard3.noticeOpen() and passed)
  game.input.pressQueue = { "right", "a" }
  step(function() end, game, 1 / 60)
  check("A closes the notice without reaching the game",
    not guard3.noticeOpen() and #game.input.pressQueue == 0)
  game.input.pressQueue = { "a" }
  step(function() end, game, 1 / 60)
  check("closed notice leaves input alone", #game.input.pressQueue == 1)
  local guard5, hooks5 = guardHarness()
  guard5.trip("x")
  hooks5["render.hud"](function() end, {}, nil)
  hooks5["input.step"](function() end, { input = {} }, 1 / 60)
  check("unknown input layout never traps the player", not guard5.noticeOpen())

  local guard4, hooks4 = guardHarness()
  local cleaned = false
  local okLoad = pcall(guard4.load, function()
    guard4.onTeardown(function() cleaned = true end)
    error("attempt to index a nil value (field 'FROM_MENU')")
  end)
  -- The engine's loader survives a failing start on its own.
  check("startup failure goes to the engine loader", not okLoad)
  check("startup failure undoes replaced functions", cleaned)
  check("startup failure does not show the notice", hooks4["render.hud"] == nil)

  for _, file in ipairs({ "src/core/Game.lua", "src/core/Game2.lua", "src/core/Game3.lua" }) do
    check("render.hud in " .. file, (slurp(engine .. "/" .. file) or ""):find("render.hud", 1, true) ~= nil)
  end
end

-- The real entry point on Crystal: a clean start, then an engine that lost a
-- table the mod reads at startup. The second must leave every engine slot as
-- it was and show the notice, never fail the game.
local function testMainEntry()
  local World = require("src.world.gen2.World")
  local FieldMoves = require("src.world.gen2.FieldMoves")
  local Game2 = require("src.core.Game2")
  local before = { World.runFieldMove, World.useFieldMove, Game2.reset, FieldMoves.hasBadge }
  local function entry()
    local mod = harness({ field_move_user = "generic", hm_requirement = "hm_badge",
      light_mode = "manual", confirm_prompts = "on" })
    local hud
    mod.version, mod.manifest = "test", { github = "rogazrok/modern-field-moves" }
    mod.hooks = { wrap = function(_, name, cb)
      if name == "render.hud" then hud = cb end
      return function() if name == "render.hud" then hud = nil end end
    end }
    local okMain, err = pcall(function()
      assert(loadstring(mod:read("main.lua"), "@main.lua"))()(mod)
    end)
    return okMain, err, function() return hud end, mod
  end
  local ok, err, hud = entry()
  check("main starts on crystal", ok and hud() == nil, err)
  check("main replaces engine slots", World.runFieldMove ~= before[1])
  if Game2._modernFieldMoves then Game2._modernFieldMoves.teardown() end
  check("teardown restores engine slots", World.runFieldMove == before[1]
    and World.useFieldMove == before[2] and Game2.reset == before[3])

  local text = FieldMoves.TEXT
  FieldMoves.TEXT = nil
  ok, err, hud = entry()
  FieldMoves.TEXT = text
  check("broken start is a normal mod load error", not ok)
  check("broken start shows no notice", hud() == nil)
  check("broken engine leaves slots native", World.runFieldMove == before[1]
    and World.useFieldMove == before[2] and Game2.reset == before[3]
    and FieldMoves.hasBadge == before[4])

  -- Runtime failure inside a replaced engine function: the crash case.
  local mod
  ok, err, hud, mod = entry()
  check("crystal restarts after a failure", ok and hud() == nil, err)
  mod.options.get = function() error("options moved") end
  local okRun = pcall(World.runOverworldFieldMove, {}, { ok = true, action = "cut" })
  check("crystal runtime failure does not crash", okRun)
  check("crystal runtime failure shows the notice", type(hud()) == "function")
  if hud() then pcall(hud(), function() end, {}, nil) end
  check("crystal runtime failure restores slots next frame", World.runFieldMove == before[1]
    and World.useFieldMove == before[2] and Game2.reset == before[3])
end

-- Same entry checks for the Gen3 adapter (FRLG and RSE).
local function testMainEntryGen3(game)
  local GameVersion = require("src.core.GameVersion")
  if not (GameVersion.set and pcall(GameVersion.set, game)) then
    return check(game .. " entry skipped", true, "GameVersion.set unavailable")
  end
  local Field = require("src.core.game3.field")
  local FieldMoves = require("src.core.game3.field_moves")
  local Game3 = require("src.core.Game3")
  local before = { Field.executeFieldMove, FieldMoves.fromMenu, Game3.reset }
  local function native()
    return Field.executeFieldMove == before[1] and FieldMoves.fromMenu == before[2]
      and Game3.reset == before[3]
  end
  local function entry(refuse)
    local mod = harness({ field_move_user = "generic", hm_requirement = "hm_badge",
      light_mode = "manual", confirm_prompts = "on" })
    local hud
    mod.version, mod.manifest = "test", { github = "rogazrok/modern-field-moves" }
    mod.hooks = { wrap = function(_, name, cb)
      if name == refuse then error("unknown hook " .. name) end
      if name == "render.hud" then hud = cb end
      return function() end
    end }
    local okMain, err = pcall(function()
      assert(loadstring(mod:read("main.lua"), "@main.lua"))()(mod)
    end)
    return okMain, err, function() return hud end
  end
  local ok, err, hud = entry()
  check(game .. " main starts", ok and hud() == nil, err)
  check(game .. " replaces engine slots", Field.executeFieldMove ~= before[1])
  local state = FieldMoves._modernFieldMovesGen3
  if state and state.teardown then state.teardown() end
  check(game .. " teardown restores slots", native())

  -- Startup failure after the engine slots are already replaced: an engine
  -- update no longer accepts a hook the adapter registers last.
  ok, err, hud = entry("input.step")
  check(game .. " broken start is a normal mod load error", not ok)
  check(game .. " broken start shows no notice", hud() == nil)
  check(game .. " startup failure leaves slots native", native())
  state = FieldMoves._modernFieldMovesGen3
  if state and state.teardown then state.teardown() end

  -- Runtime failure: a replaced slot throws on first use. The guard must
  -- trip, and the next frame must put the native functions back.
  ok, err, hud = entry()
  check(game .. " restarts after a failure", ok and hud() == nil, err)
  local moveNames = FieldMoves.MOVE_NAME_BY_ID
  FieldMoves.MOVE_NAME_BY_ID = nil
  pcall(FieldMoves.fromMenu, 15, {})
  FieldMoves.MOVE_NAME_BY_ID = moveNames
  check(game .. " runtime failure shows the notice", type(hud()) == "function")
  if hud() then pcall(hud(), function() end, {}, nil) end
  check(game .. " runtime failure restores slots next frame", native())
  state = FieldMoves._modernFieldMovesGen3
  if state and state.teardown then state.teardown() end
end

-- Writes the in-game notice over a 160x144 frame at 4x for visual review.
local function renderNotice(path, backdrop)
  if not (path and love.graphics and love.graphics.newCanvas) then return end
  local guard, hooks = guardHarness()
  guard.trip("preview")
  local canvas = love.graphics.newCanvas(640, 576)
  love.graphics.setCanvas(canvas)
  love.graphics.clear(0.97, 0.97, 0.94, 1)
  if backdrop then
    local okImg, img = pcall(function()
      local data = love.image.newImageData(love.filesystem.newFileData(slurp(backdrop), "bg.png"))
      return love.graphics.newImage(data)
    end)
    if okImg then
      img:setFilter("nearest", "nearest")
      love.graphics.draw(img, 0, 0, 0, 640 / img:getWidth(), 576 / img:getHeight())
    end
  end
  love.graphics.push("all")
  hooks["render.hud"](function() end, {}, { gameX = 0, gameY = 0, gameWidth = 640,
    gameHeight = 576, scale = 4 })
  love.graphics.pop()
  love.graphics.setCanvas()
  local png = canvas:newImageData():encode("png")
  local f = io.open(path, "wb")
  f:write(png:getString())
  f:close()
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
  testGuard()
  testGuardLog()
  testMainEntry()
  testMainEntryGen3("firered")
  testMainEntryGen3("emerald")
  if args[4] then renderNotice(args[4], args[5]) end

  log(string.format("TOTAL pass=%d fail=%d", totals.pass, totals.fail))
  local f = io.open(report, "wb")
  f:write(table.concat(lines, "\n"), "\n")
  f:close()
  love.event.quit(totals.fail == 0 and 0 or 1)
end
