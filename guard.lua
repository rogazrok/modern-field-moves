-- Failure guard. gen1recomp updates can move or change the engine functions
-- this mod replaces. Where an error would crash the game -- a replaced
-- engine function, or a callback the engine calls directly -- the first one
-- switches the whole mod back to native game behavior instead, and an
-- in-game notice asks the player to report it. Errors the engine already
-- survives on its own (hooks, events, a failed mod start) never show it.
-- Everything it sees goes to guard.log for the player to attach to a report.
return function(mod)
  local guard = { tripped = false, calls = 0 }
  local teardowns, banner = {}, { open = false }
  local pack = function(...) return { n = select("#", ...), ... } end
  local unpack = table.unpack or unpack

  local repo = mod.manifest and mod.manifest.github or "rogazrok/modern-field-moves"
  local version = mod.version or (mod.manifest and mod.manifest.version) or "?"
  local TITLE = "Modern Field Moves has been turned off"
  local BODY = "This version of the mod is not compatible with the current game "
    .. "version, most likely because of a recent game update. The game continues "
    .. "with its original field moves, and your save is not affected.\n"
    .. "Please report this issue and attach the log file so the mod can be fixed:"
  local LINK = "github.com/" .. repo .. "/issues"
  local OK = "A  OK"
  local LOG_FILE = "guard.log"
  local LOG_PATH = "mod_cache/" .. tostring(mod.id) .. "/" .. LOG_FILE
  local LOG_NOTE = "Log file: " .. LOG_PATH .. " in the game's data folder"
  local LOG_LIMIT = 64 * 1024

  local function log(message)
    local okLogger, Logger = pcall(require, "src.core.Logger")
    if okLogger and type(Logger) == "table" and Logger.warn then
      pcall(Logger.warn, "[%s] %s", tostring(mod.id), message)
    else
      print("[" .. tostring(mod.id) .. "] " .. message)
    end
  end

  -- guard.log: a plain-text report a player can attach to an issue. It lives
  -- in mod.cache (<game data folder>/mod_cache/<mod id>/), the engine's
  -- installation-wide storage for a mod: present before any save is loaded
  -- and kept across mod updates. Each distinct problem is written once per
  -- session, and the file keeps only its newest 64 KiB.
  local written, sessionStarted = {}, false
  local function stamp()
    return os and os.date and os.date("%Y-%m-%d %H:%M:%S") or "?"
  end
  local function environment()
    local engine, game = "?", "?"
    pcall(function() engine = require("src.core.Version").engine end)
    pcall(function() game = require("src.core.GameVersion").get() end)
    return ("Modern Field Moves %s | gen1recomp %s | game %s"):format(
      version, tostring(engine), tostring(game))
  end
  function guard.record(title, where, err, action)
    local key = title .. "|" .. tostring(where) .. "|" .. tostring(err)
    if written[key] then return guard.logged end
    written[key] = true
    local cache = mod.cache
    if type(cache) ~= "table" or type(cache.write) ~= "function" then return false end
    local ok = pcall(function()
      local text = cache.read and cache:read(LOG_FILE)
      text = type(text) == "string" and text or ""
      if not sessionStarted then
        sessionStarted = true
        text = text .. ("\n==== %s | %s ====\n"):format(stamp(), environment())
      end
      local message = tostring(err):gsub("\n", "\n          ")
      text = text .. ("[%s] %s\n  where:  %s\n  error:  %s\n  action: %s\n"):format(
        stamp(), title, tostring(where or "?"), message, action)
      if #text > LOG_LIMIT then
        text = "(older entries removed)\n" .. text:sub(-LOG_LIMIT)
      end
      assert(cache:write(LOG_FILE, text))
    end)
    if ok then guard.logged = true end
    return ok
  end

  local function runTeardowns()
    local list = teardowns
    teardowns = {}
    for index = #list, 1, -1 do
      local ok, err = pcall(list[index])
      if not ok then log("cleanup failed: " .. tostring(err)) end
    end
  end

  -- Only a plain Lua error is a crash. A table error is an engine signal
  -- (a hook chain's pass-through, a save converter's refusal): never ours.
  local function crash(err) return type(err) ~= "table" end

  function guard.trip(err, where)
    if guard.tripped then return end
    guard.tripped = true
    guard.reason = tostring(err)
    banner.open = true
    if banner.install then banner.install() end
    local message = ("v%s disabled itself after an error%s: %s"):format(
      version, where and (" in " .. where) or "", guard.reason)
    log(message)
    pcall(function() require("src.mods.Runtime").reportError(mod.id, message) end)
    guard.record("MOD TURNED OFF (this error would have crashed the game)", where, err,
      "original game functions restored, in-game notice shown")
  end

  -- Cleanups run on the next frame, never in the middle of an engine hook
  -- chain. Until then every guarded entry point already passes through.
  function guard.onTeardown(fn)
    teardowns[#teardowns + 1] = fn
    return fn
  end

  -- Counts native calls so a failed replacement does not run native twice.
  function guard.probe(native)
    if type(native) ~= "function" then return native end
    return function(...)
      guard.calls = guard.calls + 1
      return native(...)
    end
  end

  -- The guard only acts where the engine has no safety net of its own: a
  -- replaced engine function, or a callback the engine calls directly. An
  -- error escaping either one would crash the game; here it turns the mod
  -- off instead. fallback (the native) then runs, unless native code already
  -- ran during the failed call.
  local function protect(fn, fallback, where)
    return function(...)
      if guard.tripped then
        if fallback then return fallback(...) end
        return
      end
      local before = guard.calls
      local result = pack(pcall(fn, ...))
      if result[1] then return unpack(result, 2, result.n) end
      if not crash(result[2]) then error(result[2], 0) end
      guard.trip(result[2], where)
      if fallback and guard.calls == before then return fallback(...) end
    end
  end

  -- A replacement for an engine function.
  function guard.slot(native, wrapped, where)
    return protect(wrapped, native, where)
  end

  -- A callback the engine calls later (menu rows, prompts, UI overrides).
  function guard.fn(fn, fallback, where)
    if type(fn) ~= "function" then return fn end
    return protect(fn, fallback, where)
  end

  -- Hooks and events already run under the engine's own pcall: a failing
  -- one is logged and skipped, the game goes on. That is no crash risk, so
  -- they never trip the guard; they only go quiet once it has tripped.
  local api = setmetatable({}, { __index = mod })
  -- Their errors are still written to guard.log for the author.
  local SKIPPED = "none needed: the game skipped this step and continued"
  api.hooks = setmetatable({ wrap = function(_, name, callback, ...)
    return mod.hooks:wrap(name, function(nextFn, ...)
      if guard.tripped then return nextFn(...) end
      local result = pack(pcall(callback, nextFn, ...))
      if result[1] then return unpack(result, 2, result.n) end
      if crash(result[2]) then
        guard.record("Hook error (mod stays on)", "hook " .. name, result[2], SKIPPED)
      end
      error(result[2], 0)
    end, ...)
  end }, { __index = mod.hooks })
  api.events = setmetatable({ on = function(_, name, callback, ...)
    return mod.events:on(name, function(...)
      if guard.tripped then return end
      local result = pack(pcall(callback, ...))
      if result[1] then return unpack(result, 2, result.n) end
      guard.record("Event error (mod stays on)", "event " .. name, result[2], SKIPPED)
      error(result[2], 0)
    end, ...)
  end }, { __index = mod.events })
  guard.api = api

  -- Loads the mod body. The engine's loader already survives a failing entry
  -- chunk (the mod is marked failed and the game starts without it), but it
  -- cannot undo engine functions this mod replaced before the failure. Undo
  -- them here, then hand the error to the loader as usual. No notice: the
  -- game was never at risk once they are gone.
  function guard.load(body)
    local result = pack(xpcall(body, function(err)
      return debug and debug.traceback and debug.traceback(tostring(err), 2) or tostring(err)
    end))
    if result[1] then return unpack(result, 2, result.n) end
    guard.tripped = true
    runTeardowns()
    guard.record("Mod could not start", "startup", result[2],
      "changes already made were undone; the game started without the mod")
    error(result[2], 0)
  end

  -- The notice. Outside the guard: it must survive the mod's own teardown.
  -- It stays open until the player presses A (or B/START). While it is open,
  -- button presses go to the notice only, so the game does not react to them.
  local fonts = {}
  local function font(size)
    if not fonts[size] then fonts[size] = love.graphics.newFont(size) end
    return fonts[size]
  end
  local function drawBanner(view)
    local G = love.graphics
    local x, y = view.gameX or 0, view.gameY or 0
    local w = view.gameWidth or view.width or G.getWidth()
    local h = view.gameHeight or view.height or G.getHeight()
    local scale = math.max(1, (view.scale or 1))
    local pad = math.floor(4 * scale)
    local line = math.max(1, math.floor(scale / 2))
    local titleFont = font(math.max(11, math.floor(w / 30)))
    local bodyFont = font(math.max(9, math.floor(w / 42)))
    local inner = w - pad * 2
    local _, bodyLines = bodyFont:getWrap(BODY, inner)
    local _, linkLines = bodyFont:getWrap(LINK, inner)
    local noteFont = font(math.max(8, math.floor(w / 54)))
    local _, noteLines = noteFont:getWrap(LOG_NOTE, inner)
    if not guard.logged then noteLines = {} end
    local buttonW = bodyFont:getWidth(OK) + pad * 2
    local buttonH = bodyFont:getHeight() + pad
    local height = pad * 4 + titleFont:getHeight()
      + bodyFont:getHeight() * (#bodyLines + #linkLines)
      + noteFont:getHeight() * #noteLines + buttonH
    -- Gen 1 calls render.hud without fencing its graphics state: a leftover
    -- "replace" blend or shader would turn the translucent dim into black.
    G.setBlendMode("alpha", "alphamultiply")
    G.setShader()
    G.setScissor()
    -- Dim the game behind the notice: it is waiting for the player.
    -- The whole window: expanded views draw the map past the classic frame.
    local winW, winH = G.getDimensions()
    G.setColor(0, 0, 0, 0.45)
    G.rectangle("fill", 0, 0, math.max(winW, x + w), math.max(winH, y + h))
    G.setColor(0.07, 0.07, 0.12, 0.96)
    G.rectangle("fill", x, y, w, height)
    G.setColor(0.95, 0.75, 0.2, 1)
    G.rectangle("fill", x, y + height - line, w, line)
    G.setColor(1, 0.85, 0.35, 1)
    G.setFont(titleFont)
    G.printf(TITLE, x + pad, y + pad, inner, "left")
    local textY = y + pad * 2 + titleFont:getHeight()
    G.setColor(1, 1, 1, 1)
    G.setFont(bodyFont)
    G.printf(BODY, x + pad, textY, inner, "left")
    G.setColor(0.55, 0.8, 1, 1)
    G.printf(LINK, x + pad, textY + bodyFont:getHeight() * #bodyLines, inner, "left")
    if #noteLines > 0 then
      G.setColor(0.7, 0.7, 0.75, 1)
      G.setFont(noteFont)
      G.printf(LOG_NOTE, x + pad,
        textY + bodyFont:getHeight() * (#bodyLines + #linkLines), inner, "left")
      G.setFont(bodyFont)
    end
    local bx = x + w - pad - buttonW
    local by = y + height - pad - buttonH
    G.setColor(0.95, 0.75, 0.2, 1)
    G.rectangle("fill", bx, by, buttonW, buttonH, line * 2, line * 2)
    G.setColor(0.07, 0.07, 0.12, 1)
    G.printf(OK, bx, by + math.floor(pad / 2), buttonW, "center")
  end

  local DISMISS = { a = true, b = true, start = true }
  -- Runs before the game reads this tick's presses (Game, Game2, Game3).
  local function takeInput(game)
    local input = type(game) == "table" and game.input
    local queue = type(input) == "table" and input.pressQueue
    if type(queue) ~= "table" then
      -- Unknown input layout: never trap the player behind the notice.
      banner.open = false
      return
    end
    for index = #queue, 1, -1 do
      if DISMISS[queue[index]] then banner.open = false end
      queue[index] = nil
    end
  end

  function guard.noticeOpen() return banner.open end

  -- Registered only after a failure, so a working mod costs nothing per frame.
  function banner.install()
    banner.install = nil
    mod.hooks:wrap("render.hud", function(nextFn, game, view, ...)
      local result = pack(nextFn(game, view, ...))
      if not guard.tripped then return unpack(result, 1, result.n) end
      if #teardowns > 0 then runTeardowns() end
      if banner.open and not banner.inputHooked then
        -- Installed from a frame, never from inside the input chain itself.
        banner.inputHooked = true
        mod.hooks:wrap("input.step", function(nextStep, game, ...)
          if banner.open then
            local ok, err = pcall(takeInput, game)
            if not ok then
              banner.open = false
              log("notice input failed: " .. tostring(err))
            end
          end
          return nextStep(game, ...)
        end, 1000)
      end
      if banner.open and type(view) == "table" then
        love.graphics.push("all")
        local ok, err = pcall(drawBanner, view)
        love.graphics.pop()
        if not ok then
          banner.open = false
          log("notice could not be drawn: " .. tostring(err))
        end
      end
      return unpack(result, 1, result.n)
    end, 1000) -- outermost link: draws after (over) other mods' HUD layers
  end

  return guard
end
