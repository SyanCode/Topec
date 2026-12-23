-- Topec Tuning : peinture, performances, pièces et réglages sauvegardés pour la voiture du joueur.
-- N'utilise que l'API Lua publique de ViceHook (lua-api.md, dans le zip de ViceHook).
--
-- Dans GTA VI, tout l'aspect d'un véhicule est une liste de "pièces" (peinture, jantes, néons, carrosserie, moteur...),
-- chacune un identifiant de 32 bits. L'API Lua ne donne pas le catalogue : le mod retient donc les pièces des voitures
-- dans lesquelles le joueur monte, et permet de les monter ailleurs.

local MENU_KEY = "PAGEUP"   -- F1 à F10 sont prises par VODKA, larp et ViceMenu
local CHECK_EVERY = 250     -- ms entre deux regards sur la voiture du joueur
local MAX_UNDO = 20
local MAX_KNOWN = 10        -- voitures dont on garde l'état d'origine et les performances
local MAX_LIBRARY = 2000

local COLOURS = {
  {"Noir", 0x0A0A0A}, {"Blanc", 0xF5F5F5}, {"Argent", 0xB4B8BC}, {"Gris foncé", 0x3C4044}, {"Rouge", 0xC00F1A},
  {"Bordeaux", 0x5A0E1C}, {"Orange", 0xF06A10}, {"Jaune", 0xF5C800}, {"Vert citron", 0x8EDB1E}, {"Vert anglais", 0x0F4A2A},
  {"Turquoise", 0x17B8B0}, {"Bleu ciel", 0x5FB4EE}, {"Bleu", 0x1446C8}, {"Bleu nuit", 0x0B1640}, {"Violet", 0x6A22B8},
  {"Rose", 0xFF4FA3}, {"Or", 0xC9A03A}, {"Marron", 0x5C3A21},
}
local POWER = {1.0, 1.25, 1.5, 2.0, 3.0, 5.0, 10.0}
local SPEED = {0.0, 10.0, 25.0, 50.0, 75.0, 100.0}

-- Une voiture connue : {car, model, parts, full, undo = {{parts, full}...}, power, speed, tyres}
-- parts/full : ses pièces la première fois qu'on l'a vue. power et speed : index dans POWER et SPEED.
local known, cur = {}, nil
local spawned   -- {car, build} : la voiture que "Faire apparaître" vient de créer
local builds = vh.store.get("builds", {})     -- {name, model = "0x..", parts, full, power, speed, tyres, auto, plate}
local library = vh.store.get("library", {})   -- {id, from, name}
local inLibrary = {}
for _, p in ipairs(library) do inLibrary[p.id] = p end

local home = vh.page("Topec Tuning")
local paintPage = vh.page("Peinture")
local perfPage = vh.page("Performances")
local partsPage = vh.page("Pièces montées")
local libPage = vh.page("Bibliothèque de pièces")
local groupPage = vh.page("Pièces vues")
local partPage = vh.page("Pièce")
local buildsPage = vh.page("Mes réglages")
local buildPage = vh.page("Réglage")
local refresh, showBuilds, showLibrary, showParts   -- définies plus bas

-- ---- outils -------------------------------------------------------------------------------------------------

-- Un natif que le jeu ne gère pas est une erreur, et une erreur éteint tout le mod : on la montre une fois à la place.
local broken = {}
local function native(name, ...)
  local ok, result = pcall(vh.native, name, ...)
  if ok then return result, true end
  if not broken[name] then
    broken[name] = true
    vh.log(name .. ": " .. tostring(result))
    vh.notify("Topec : fonction indisponible (" .. name .. "), voir ViceHook.log")
  end
  return nil, false
end

local function me() return native("PLAYER::PLAYER_PED_ID") end
local function myCar()
  local p = me()
  return p and native("PED::GET_VEHICLE_PED_IS_USING", p, false)
end
local function modelText(key) return string.format("0x%X", key) end   -- 64 bits : en texte, jamais en nombre JSON
local function modelKey(text) return math.tointeger(tonumber(text)) end
local function modelLabel(key) return vh.model_name(key) or modelText(key) end
local function partLabel(id)
  local p = inLibrary[id]
  return p and p.name or string.format("Pièce 0x%08X", id)
end
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
local function indexOf(list, value)
  for i, v in ipairs(list) do if v == value then return i end end
end

local function saveBuilds() vh.store.set("builds", builds) end
local function saveLibrary() vh.store.set("library", library) end

-- ---- la voiture ---------------------------------------------------------------------------------------------

-- L'état de la voiture où est le joueur, ou nil avec un message.
local function need()
  refresh()
  if not cur then vh.notify("Topec : monte d'abord dans un véhicule") end
  return cur
end

local function learn(state)
  local parts, full = vh.vehicle_parts(state.car)
  if not full then return end
  local from, added = modelLabel(state.model), false
  for _, id in ipairs(parts) do
    if not inLibrary[id] and #library < MAX_LIBRARY then
      local p = {id = id, from = from}
      library[#library + 1], inLibrary[id], added = p, p, true
    end
  end
  if added then saveLibrary() end
end

-- Met exactement ces pièces sur la voiture : enlève les autres, puis ajoute celles qui manquent.
local function putParts(car, parts)
  local want, have, missing = {}, {}, 0
  for _, id in ipairs(parts) do want[id] = true end
  for _, id in ipairs((vh.vehicle_parts(car))) do
    if want[id] then have[id] = true else vh.remove_part(car, id) end
  end
  for _, id in ipairs(parts) do
    if not have[id] and not vh.add_part(car, id) then missing = missing + 1 end
  end
  if missing > 0 then vh.notify("Topec : " .. missing .. " pièces refusées par le jeu") end
end

local function remember(state)
  state.undo[#state.undo + 1] = (vh.vehicle_parts(state.car))
  if #state.undo > MAX_UNDO then table.remove(state.undo, 1) end
end

local function addPart(state, id, label)
  remember(state)
  if vh.add_part(state.car, id) then
    vh.notify("Topec : " .. label)
    return true
  end
  table.remove(state.undo)
  vh.notify("Topec : le jeu refuse cette pièce")
  return false
end

local function applyPower(state) native("VEHICLE::SET_VEHICLE_CHEAT_POWER_INCREASE", state.car, POWER[state.power]) end
local function applySpeed(state) native("VEHICLE::MODIFY_VEHICLE_TOP_SPEED", state.car, SPEED[state.speed]) end
local function applyTyres(state) native("VEHICLE::SET_VEHICLE_TYRES_CAN_BURST", state.car, not state.tyres) end

local function setPerf(state, power, speed, tyres)
  state.power = POWER[power] and power or 1
  state.speed = SPEED[speed] and speed or 1
  state.tyres = tyres == true
  applyPower(state)
  applySpeed(state)
  applyTyres(state)
end

local function applyBuild(state, build)
  remember(state)
  putParts(state.car, build.parts)
  setPerf(state, build.power, build.speed, build.tyres)
end

-- ---- les pages ----------------------------------------------------------------------------------------------

local slot = 1
local function paint(rgb, name)
  local state = need()
  if not state then return end
  local part, colour = vh.paint_nearest(slot, rgb)
  if not part then return vh.notify("Topec : " .. tostring(colour)) end
  addPart(state, part, string.format("%s (teinte du jeu : #%06X)", name, colour))
end

local function buildPaint()
  paintPage:clear()
  paintPage:choice("Zone", {"1 (carrosserie)", "2", "3", "4", "5"}, slot, function(i) slot = i end)
  paintPage:action("Couleur par code hexa", function()
    if not need() then return end
    vh.ask_text("Couleur RRGGBB, ex. FF6600", "", function(text)
      text = trim(text)
      if not text:find("^%x%x%x%x%x%x$") then return vh.notify("Topec : il faut 6 chiffres hexa, ex. FF6600") end
      paint(tonumber(text, 16), "#" .. text:upper())
    end)
  end)
  for _, c in ipairs(COLOURS) do paintPage:action(c[1], function() paint(c[2], c[1]) end) end
end

local function buildPerf()
  perfPage:clear()
  if not cur then return perfPage:info("Monte dans un véhicule") end
  local state = cur
  local power, speed = {}, {}
  for i, v in ipairs(POWER) do power[i] = i == 1 and "Origine" or string.format("x%g", v) end
  for i, v in ipairs(SPEED) do speed[i] = i == 1 and "Origine" or string.format("+%d %%", v) end
  perfPage:choice("Puissance moteur", power, state.power, function(i) state.power = i applyPower(state) end)
  perfPage:choice("Vitesse max", speed, state.speed, function(i) state.speed = i applySpeed(state) end)
  perfPage:toggle("Pneus increvables", state.tyres, function(on) state.tyres = on applyTyres(state) end)
end

local function showPart(id)
  partPage:clear()
  partPage:title(partLabel(id))
  partPage:action("Monter", function()
    local state = need()
    if state then addPart(state, id, partLabel(id) .. " montée") end
  end)
  partPage:action("Retirer", function()
    local state = need()
    if not state then return end
    if not indexOf(vh.vehicle_parts(state.car), id) then return vh.notify("Topec : pièce absente de cette voiture") end
    remember(state)
    vh.remove_part(state.car, id)
    vh.notify("Topec : " .. partLabel(id) .. " retirée")
  end)
  partPage:action("Donner un nom", function()
    vh.ask_text("Nom de la pièce", "", function(text)
      text = trim(text)
      if text == "" then return end
      local p = inLibrary[id]
      if not p then
        p = {id = id, from = "Ajoutées à la main"}
        library[#library + 1], inLibrary[id] = p, p
      end
      p.name = text
      saveLibrary()
      showPart(id)
    end)
  end)
  partPage:info(string.format("Identifiant : 0x%08X", id))
  partPage:open()
end

function showParts()
  local state = need()
  if not state then return end
  local parts, full = vh.vehicle_parts(state.car)
  partsPage:clear()
  if not full then partsPage:info("Liste partielle : ViceHook ne sait pas lire cette version du jeu") end
  if #parts == 0 then partsPage:info("Aucune pièce") end
  for _, id in ipairs(parts) do partsPage:action(partLabel(id), function() showPart(id) end) end
  partsPage:open()
end

local function showGroup(from)
  groupPage:clear()
  groupPage:title(from)
  for _, p in ipairs(library) do
    if p.from == from then groupPage:action(partLabel(p.id), function() showPart(p.id) end) end
  end
  groupPage:open()
end

function showLibrary()
  if cur then learn(cur) end
  libPage:clear()
  libPage:action("Entrer un identifiant", function()
    vh.ask_text("Identifiant, ex. 0xC2526BAE", "", function(text)
      local id = math.tointeger(tonumber(trim(text)))
      if not id or id <= 0 or id > 0xFFFFFFFF then return vh.notify("Topec : identifiant invalide") end
      showPart(id)
    end)
  end)
  local count, order = {}, {}
  for _, p in ipairs(library) do
    if not count[p.from] then count[p.from] = 0 order[#order + 1] = p.from end
    count[p.from] = count[p.from] + 1
  end
  table.sort(order)
  for _, from in ipairs(order) do
    libPage:action(string.format("%s (%d)", from, count[from]), function() showGroup(from) end)
  end
  if #order == 0 then libPage:info("Vide : monte dans des voitures pour la remplir") end
  libPage:open()
end

local function showBuild(b)
  buildPage:clear()
  buildPage:title(b.name)
  buildPage:action("Appliquer à ma voiture", function()
    local state = need()
    if not state then return end
    if modelText(state.model) ~= b.model then
      return vh.notify("Topec : réglage prévu pour " .. modelLabel(modelKey(b.model)))
    end
    applyBuild(state, b)
    buildPerf()
    vh.notify("Topec : " .. b.name .. " appliqué")
  end)
  buildPage:action("Faire apparaître", function()
    local p = me()
    if not p then return end
    local at = native("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", p, {x = 0, y = 5, z = 0})
    local heading = native("ENTITY::GET_ENTITY_HEADING", p)
    if not at or not heading then return end
    local car = vh.spawn_vehicle(modelKey(b.model), at, heading)
    if not car then return vh.notify("Topec : le jeu refuse ce modèle") end
    if b.plate then vh.vehicle_plate_set(car, b.plate) end   -- possible seulement juste après la création
    spawned = {car = car, build = b}   -- refresh() l'applique dès que le joueur est à bord
    native("PED::SET_PED_INTO_VEHICLE", p, car, -1)
    refresh()
  end)
  buildPage:toggle("Appliquer en montant dans ce modèle", b.auto == true, function(on)
    if on then
      for _, o in ipairs(builds) do if o.model == b.model then o.auto = false end end
    end
    b.auto = on
    saveBuilds()
  end)
  buildPage:action("Plaque : " .. (b.plate or "celle du jeu"), function()
    vh.ask_text("Plaque, 8 caractères max", b.plate or "", function(text)
      text = trim(text):upper()
      if text ~= "" and (#text > 8 or text:find("[^A-Z0-9 ]")) then
        return vh.notify("Topec : 8 lettres ou chiffres au maximum")
      end
      b.plate = text ~= "" and text or nil
      saveBuilds()
      showBuild(b)
      vh.notify("Topec : la plaque sera posée par Faire apparaître")
    end)
  end)
  buildPage:action("Renommer", function()
    vh.ask_text("Nom du réglage", "", function(text)
      text = trim(text)
      if text == "" then return end
      b.name = text
      saveBuilds()
      showBuilds()
      showBuild(b)
    end)
  end)
  buildPage:action("Supprimer", function()
    local i = indexOf(builds, b)
    if i then table.remove(builds, i) end
    saveBuilds()
    showBuilds()
    vh.notify("Topec : " .. b.name .. " supprimé")
  end)
  buildPage:info("Modèle : " .. modelLabel(modelKey(b.model)))
  buildPage:open()
end

function showBuilds()
  buildsPage:clear()
  buildsPage:action("Sauvegarder ma voiture", function()
    if not need() then return end
    vh.ask_text("Nom du réglage", modelLabel(cur.model), function(text)
      local state = need()   -- la voiture au moment de valider
      if not state then return end
      local parts, full = vh.vehicle_parts(state.car)
      if not full then return vh.notify("Topec : pièces illisibles sur cette version du jeu, rien de sauvegardé") end
      text = trim(text)
      if text == "" then text = modelLabel(state.model) end
      builds[#builds + 1] = {name = text, model = modelText(state.model), parts = parts, power = state.power,
        speed = state.speed, tyres = state.tyres, auto = false}
      saveBuilds()
      showBuilds()
      vh.notify("Topec : " .. text .. " sauvegardé")
    end)
  end)
  if #builds == 0 then buildsPage:info("Rien de sauvegardé") end
  for _, b in ipairs(builds) do
    buildsPage:action(b.name .. " (" .. modelLabel(modelKey(b.model)) .. ")", function() showBuild(b) end)
  end
  buildsPage:open()
end

local function buildHome()
  home:clear()
  home:info(cur and "Véhicule : " .. modelLabel(cur.model) or "À pied : monte dans un véhicule")
  home:link("Peinture", paintPage)
  home:link("Performances", perfPage)
  home:action("Pièces montées", showParts)
  home:action("Bibliothèque de pièces", showLibrary)
  home:action("Mes réglages", showBuilds)
  home:action("Réparer et nettoyer", function()
    local state = need()
    if not state then return end
    native("VEHICLE::SET_VEHICLE_FIXED", state.car)
    native("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", state.car, 1000.0)
    native("VEHICLE::SET_VEHICLE_DIRT_LEVEL", state.car, 0.0)
    vh.notify("Topec : véhicule réparé")
  end)
  home:action("Annuler la dernière pièce", function()
    local state = need()
    if not state then return end
    local parts = table.remove(state.undo)
    if not parts then return vh.notify("Topec : rien à annuler") end
    putParts(state.car, parts)
    vh.notify("Topec : annulé")
  end)
  home:action("Remettre d'origine", function()
    local state = need()
    if not state then return end
    remember(state)
    putParts(state.car, state.parts)
    setPerf(state, 1, 1, false)
    buildPerf()
    vh.notify("Topec : voiture d'origine")
  end)
  home:info(MENU_KEY .. " ouvre ce menu")
end

-- ---- suivi de la voiture ------------------------------------------------------------------------------------

function refresh()
  local car = myCar()
  if car == (cur and cur.car) then return end
  cur = nil
  if car then
    for i = #known, 1, -1 do
      if known[i].car == car then cur = known[i]
      elseif not native("ENTITY::DOES_ENTITY_EXIST", known[i].car) then table.remove(known, i) end
    end
    if not cur then
      cur = {car = car, model = vh.model_key(car), parts = (vh.vehicle_parts(car)), undo = {}, power = 1, speed = 1,
        tyres = false}
      known[#known + 1] = cur
      if #known > MAX_KNOWN then table.remove(known, 1) end
      learn(cur)
      local build = spawned and spawned.car == car and spawned.build
      for _, b in ipairs(builds) do
        if not build and b.auto and b.model == modelText(cur.model) then build = b end
      end
      if build then
        applyBuild(cur, build)
        vh.notify("Topec : " .. build.name .. " appliqué")
      end
    end
  end
  buildHome()
  buildPerf()
end

local nextCheck = 0
vh.on_frame(function()
  local now = vh.ticks()
  if now >= nextCheck then
    nextCheck = now + CHECK_EVERY
    refresh()
  end
  -- Le bonus de puissance de GTA ne dure qu'une image : on le redonne tant que le joueur est dans la voiture.
  if cur and cur.power > 1 and native("ENTITY::DOES_ENTITY_EXIST", cur.car) then applyPower(cur) end
end)

buildPaint()
buildHome()
buildPerf()
vh.hotkey(MENU_KEY, function()
  refresh()
  home:open()
end)
