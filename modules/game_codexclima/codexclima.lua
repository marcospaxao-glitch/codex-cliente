-- CODEX - clima por cidade: o servidor manda o clima do lugar (opcode 149) e aqui
-- as particulas caem por cima do mapa (noite: vaga-lumes; o escuro e a luz do mundo do servidor). Particulas em data/particles/clima.otps.
-- Desligar: g_settings 'codexClimaOff' (opcao "Particulas do clima" / comando no console).

local OPCODE = 149
local CLIMAS = {chuva = true, neve = true, areia = true, noite = true} -- noite: vaga-lumes (o escuro vem do servidor)

local camada -- UIParticles por cima do mapa
local atual = 'limpo'
local fadeEvent

local function leve()
  return g_platform and g_platform.isMobile and g_platform.isMobile()
end

local function desligado()
  return g_settings.getBoolean('codexClimaOff', false)
end

local function pararFade()
  if fadeEvent then removeEvent(fadeEvent) fadeEvent = nil end
end

local function destruir()
  pararFade()
  if camada and not camada:isDestroyed() then camada:destroy() end
  camada = nil
end

local function criarCamada()
  local mapa = modules.game_interface and modules.game_interface.getMapPanel and modules.game_interface.getMapPanel()
  if not mapa then return nil end
  local w = UIParticles.create()
  mapa:addChild(w)
  w:setId('codexClima')
  w:fill('parent')
  w:setPhantom(true)
  w:setFocusable(false)
  w:setOpacity(0)
  return w
end

-- muda a opacidade aos poucos (entra/sai de uma cidade sem corte seco)
local function fade(alvo, depois)
  pararFade()
  local function passo()
    fadeEvent = nil
    if not camada or camada:isDestroyed() then return end
    local o = camada:getOpacity()
    local d = alvo - o
    if math.abs(d) <= 0.06 then
      camada:setOpacity(alvo)
      if depois then depois() end
      return
    end
    camada:setOpacity(o + (d > 0 and 0.06 or -0.06))
    fadeEvent = scheduleEvent(passo, 50)
  end
  passo()
end

local function aplicar(clima)
  atual = clima
  if desligado() or not CLIMAS[clima] then
    if camada then fade(0, destruir) end
    return
  end
  local efeito = 'clima-' .. clima .. (leve() and '-leve' or '')
  if camada and not camada:isDestroyed() and camada:getOpacity() > 0.05 then
    -- troca de um clima para outro: apaga, troca, acende
    fade(0, function()
      if camada then camada:setEffect(efeito) fade(1) end
    end)
    return
  end
  if not camada or camada:isDestroyed() then camada = criarCamada() end
  if not camada then return end
  camada:setEffect(efeito)
  fade(1)
end

local function onOpcode(protocol, opcode, buffer)
  local clima = tostring(buffer or ''):match('^%s*(%a+)') or 'limpo'
  if clima == atual then return end
  aplicar(clima)
end

-- liga/desliga as particulas (fica salvo)
function toggle(ligar)
  if ligar == nil then ligar = desligado() end
  g_settings.set('codexClimaOff', not ligar)
  local c = atual
  atual = 'limpo'
  if ligar then aplicar(c) else aplicar('limpo') atual = c end
  return ligar
end
_G.codexClimaToggle = toggle

local function onGameEnd()
  atual = 'limpo'
  destruir()
end

function init()
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, { onGameEnd = onGameEnd })
end

function terminate()
  disconnect(g_game, { onGameEnd = onGameEnd })
  pcall(ProtocolGame.unregisterExtendedOpcode, OPCODE)

  destruir()
end
