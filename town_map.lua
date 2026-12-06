-- Native regional maps plus a standard YES/NO prompt. No custom destinations.
return function(mod, installCursor, guard)
  local guarded = guard and guard.fn or function(fn) return fn end
  local probe = guard and guard.probe or function(fn) return fn end
  local maps = {}

  local function owns(store, item)
    local count = store and store[item]
    return type(count) == "number" and count > 0
  end

  function maps.hasRedMap(save)
    return save ~= nil and ((save.flags or {}).EVENT_GOT_TOWN_MAP == true
      or owns(save.inventory, "TOWN_MAP") or owns(save.pcItems, "TOWN_MAP"))
  end

  function maps.hasGen2Map(game)
    local save = game and game.save
    if not save then return false end
    local world = game.world
    local id = world and world.engineFlagId and world:engineFlagId("ENGINE_MAP_CARD", 1) or 1
    return (save.engineFlags or {})[id] == true
      or (save.pokegearFlags or {}).map == true
  end

  local function confirm(game, map, name, travel)
    if game.stack:top() ~= map then return end
    name = tostring(name):gsub("[\n\v\f]", " ")
    game.stack:push(mod.ui.TextBox.new(game, "FLY to\n" .. name .. "?", nil, {
      choice = guarded(function(yes)
        -- The native TextBox removes both prompt and choice before this call.
        -- NO (including B) leaves the same map and selection on the stack.
        if not yes or game.stack:top() ~= map then return end
        game.stack:pop()
        if not travel() then
          game.stack:push(map)
          game.stack:push(mod.ui.TextBox.new(game, "Can't FLY there\nright now!"))
        end
      end, nil, "FLY prompt"),
    }))
  end

  -- Both native viewers share the same input order. Keep each generation's
  -- destination lookup separate; only cursor movement and A/B handling belong
  -- here.
  local function wrapMapUpdate(game, map, selectTravel)
    local nativeMapUpdate = map.update
    local update = probe(nativeMapUpdate)
    map.update = guarded(function(self, dt)
      local input = game.input
      if self.freeCursor and not input:wasPressed("b") then
        if self:moveFreeCursor(input) then return end
      end
      if game.stack:top() == self and input:wasPressed("a") and not input:wasPressed("b") then
        if selectTravel(self) then return end
      end
      return update(self, dt)
    end, nativeMapUpdate, "map")
  end

  function maps.red(game)
    if not maps.hasRedMap(game.save) then return end
    local map = mod.ui.push(game, "TownMap", {})
    -- Keep the viewer's complete location list and native route-name banner.
    -- Ask the native picker for destinations, but never display that picker.
    local picker = mod.world:canFly()
      and require("src.ui.TownMap").new(game, { fly = true })
    map.travelPoints = picker and picker.flyMapIds or {}
    installCursor(map, 1)
    wrapMapUpdate(game, map, function(self)
      local loc = self.freeCursor and self.hoverLocation or self.locs[self.sel]
      for _, id in ipairs(self.travelPoints) do
        if loc and self.byMap[id] == loc then
          confirm(game, self, loc.name, function()
            -- API rechecks requirements, outdoor source and visited towns.
            return mod.world:flyTo(id)
          end)
          return true
        end
      end
    end)
    return map
  end

  function maps.gen2(game, world, mon, unlocked, gear, active)
    if not maps.hasGen2Map(game) then return false end
    local FieldMoves = require("src.world.gen2.FieldMoves")
    local points = world:flyPoints()
    local canTravel = #points > 0 and unlocked() and mon ~= nil
      and world:acceptsMenuInput() and FieldMoves.flyFromMenu(world:fieldContext(mon)).ok
    local map
    local opts = {
      save = game.save, currentLandmark = world:currentLandmarkId(),
      townMap = true,
      onFly = guarded(function(spawn)
        if active and not active() then return end
        if not canTravel or not map or game.stack:top() ~= map then return end
        for _, row in ipairs(points) do
          if row.spawn == spawn then
            confirm(game, map, row.name or row.landmark, function()
              if not unlocked() or not world:acceptsMenuInput() then return false end
              local user = FieldMoves.partyMoveUser(game.save.party, "FLY",
                { save = game.save, data = game.data })
              if not user or not FieldMoves.flyFromMenu(world:fieldContext(user)).ok then
                return false
              end
              -- flyTo alone resolves a spawn; validate against the current
              -- native region/visited list again before starting its animation.
              for _, current in ipairs(world:flyPoints()) do
                if current.spawn == spawn then
                  -- Normal Pokégear sits above START. Confirmed travel closes
                  -- that parent; ordinary browsing/cancel keeps native return.
                  local parent = game.stack:top()
                  if gear and getmetatable(parent) == require("src.ui.gen2.StartMenu") then parent:close() end
                  map:stopRadio()
                  return world:flyTo(spawn, user)
                end
              end
              return false
            end)
            return
          end
        end
      end, nil, "FLY"),
      onClose = function()
        if map and game.stack:top() == map then game.stack:pop() end
      end,
    }
    if gear then
      map = gear
      map.onFly = opts.onFly
    else
      map = mod.ui.push(game, "Gen2Pokegear", opts)
    end
    map.travelPoints = canTravel and points or {}
    installCursor(map, 2)
    local rawUpdate = map.update
    local nativeUpdate = probe(rawUpdate)
    wrapMapUpdate(game, map, function(self)
      local index = self:mapCursorIndex()
      for _, row in ipairs(self.travelPoints) do
        if row.index == index then
          self.onFly(row.spawn)
          return true
        end
      end
    end)
    if gear then
      local rawStop, rawSwitch, rawClose = map.stopRadio, map.switchCard, map.onClose
      local stopRadio, switchCard, close = probe(rawStop), probe(rawSwitch), probe(rawClose)
      -- Native strip paging can preview/tune radio without passing through its
      -- exit handler. Every device transition must release that radio state.
      map.stopRadio = guarded(function(self)
        local playing = self.radioMusicPlaying
        stopRadio(self)
        if active() and (playing == "enterMap" or playing == "restartMap") then
          -- Resolve native map/SpecialMapMusic/Surf policy rather than assuming
          -- the map header's raw music field is a directly playable song.
          world:playMapMusic()
        end
      end, rawStop, "Pokegear radio")
      map.switchCard = guarded(function(self, ...)
        if not active() then return switchCard(self, ...) end
        self:stopRadio()
        local changed = switchCard(self, ...)
        if changed then self.mode = "strip" end
        return changed
      end, rawSwitch, "Pokegear")
      map.onClose = guarded(function(...)
        if active() then map:stopRadio() end
        if close then return close(...) end
      end, rawClose, "Pokegear")
      local mapUpdate = map.update
      map.update = guarded(function(self, dt)
        if not active() then return nativeUpdate(self, dt) end
        local input = game.input
        if not input then return nativeUpdate(self, dt) end
        -- Previewing any tab never enters it. In particular, native PHONE's
        -- strip shortcut must not auto-enter and pass arrows on to MAP.
        if self.mode == "strip" then
          self.iconTimer = ((self.iconTimer or 0) + 1) % 32
          local direction = input:wasPressed("left") and -1 or input:wasPressed("right") and 1
          if direction then
            self:stopRadio()
            self.cardIndex = ((self.cardIndex - 1 + direction) % #self.cards) + 1
          elseif input:wasPressed("b") then
            if self.onClose then self.onClose() end
          elseif input:wasPressed("a") then
            self.mode = "card"
          end
          return
        end
        local card = self:card()
        local phoneBusy = card and card.id == "phone" and (self.call or self.phoneSubmenu)
        if not phoneBusy and input:wasPressed("b") then
          self:stopRadio()
          self.mode = "strip"
          self.cursorHeld, self.cursorTicks = nil, 0
          return
        end
        if self.mode ~= "card" or not card or card.id ~= "map" then
          return nativeUpdate(self, dt)
        end
        return mapUpdate(self, dt)
      end, rawUpdate, "Pokegear map")
    end
    return true
  end

  return maps
end
