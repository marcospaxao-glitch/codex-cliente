-- ============================================================
-- BARRA DE COLETA ("Minerando...") - opcode 144
-- O servidor manda:
--   INICIO|ms|texto  -> mostra a barra enchendo durante ms
--   FIM              -> completa e some
--   CANCELA          -> some na hora
-- ============================================================
local OPCODE = 144
local bar = nil
local inicio, dur = 0, 1
local evento = nil

local function mapPanel()
  local gi = modules.game_interface
  return gi and gi.getMapPanel and gi.getMapPanel() or nil
end

local function place()
  local map = mapPanel()
  if not bar or not map then return end
  local r = map:getRect()
  bar:setPosition({x = r.x + math.floor((r.width - bar:getWidth()) / 2), y = r.y + math.floor(r.height * 0.64)})
end

local function setPct(p)
  local frame = bar:getChildById('frame')
  local w = frame:getWidth() - 4
  frame:getChildById('fill'):setWidth(math.max(0, math.floor(w * math.max(0, math.min(1, p)))))
end

local function parar()
  if evento then removeEvent(evento) evento = nil end
end

local function esconder()
  parar()
  if bar then bar:hide() end
end

local function animar()
  evento = nil
  if not bar or not bar:isVisible() then return end
  local p = (g_clock.millis() - inicio) / dur
  setPct(p)
  place()
  if p < 1 then evento = scheduleEvent(animar, 40) end
end

local function onOpcode(protocol, opcode, buffer)
  local f = {}
  for campo in (tostring(buffer or '') .. '|'):gmatch('(.-)|') do f[#f + 1] = campo end
  if f[1] == 'INICIO' then
    dur = math.max(100, tonumber(f[2]) or 1000)
    inicio = g_clock.millis()
    bar:getChildById('title'):setText((f[3] and f[3] ~= '' and f[3] or 'Coletando') .. '...')
    setPct(0)
    bar:show()
    bar:raise()
    place()
    parar()
    animar()
  elseif f[1] == 'FIM' then
    parar()
    setPct(1)
    scheduleEvent(esconder, 250)
  else
    esconder()
  end
end

function init()
  g_ui.importStyle('coleta')
  bar = g_ui.createWidget('ColetaBar', rootWidget)
  bar:hide()
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, {onGameEnd = esconder})
end

function terminate()
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  disconnect(g_game, {onGameEnd = esconder})
  parar()
  if bar then bar:destroy() bar = nil end
end
