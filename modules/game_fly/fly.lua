-- ============================================================
-- FLY POR MAPA (igual ao Pokemon Yellow) - opcode 145
-- O servidor manda:
--   MAPA|id~nome~x~y~visitada;...   -> abre o mapa de Kanto
--   FECHA                           -> fecha (depois de voar)
-- O cliente manda:
--   IR|id                           -> voar para a cidade
-- ============================================================
local OPCODE = 145
-- mesma conta usada para desenhar images/kanto.png
local X0, Y0, ESCALA, MARGEM = 860, 560, 0.72, 24

local janela = nil

local function enviar(txt)
  local proto = g_game.getProtocolGame()
  if proto then proto:sendExtendedOpcode(OPCODE, txt) end
end

function fechar()
  if janela then janela:hide() end
end

local function abrirMapa(lista)
  if not janela then return end
  local mapa = janela:getChildById('mapa')
  mapa:destroyChildren()
  for item in lista:gmatch('[^;]+') do
    local f = {}
    for campo in (item .. '~'):gmatch('(.-)~') do f[#f + 1] = campo end
    local id, nome, x, y, visitada = tonumber(f[1]), f[2] or '?', tonumber(f[3]) or 0, tonumber(f[4]) or 0, f[5] == '1'
    local px = math.floor(MARGEM + (x - X0) * ESCALA)
    local py = math.floor(MARGEM + (y - Y0) * ESCALA)
    local botao = g_ui.createWidget('FlyCidade', mapa)
    botao:setId('cidade' .. id)
    botao:addAnchor(AnchorLeft, 'parent', AnchorLeft)
    botao:addAnchor(AnchorTop, 'parent', AnchorTop)
    botao:setMarginLeft(px - 9)
    botao:setMarginTop(py - 9)
    botao:setEnabled(visitada)
    botao:setTooltip(visitada and ('Voar para ' .. nome) or (nome .. ' (ainda nao visitada)'))
    botao.onClick = function() enviar('IR|' .. id) end
    local rotulo = g_ui.createWidget('FlyNome', mapa)
    rotulo:setText(nome)
    rotulo:setOn(not visitada)
    rotulo:addAnchor(AnchorHorizontalCenter, botao:getId(), AnchorHorizontalCenter)
    rotulo:addAnchor(AnchorTop, botao:getId(), AnchorBottom)
    rotulo:setMarginTop(1)
  end
  janela:show()
  janela:raise()
  janela:focus()
end

local function onOpcode(protocol, opcode, buffer)
  local cmd, resto = tostring(buffer or ''):match('^(%u+)|?(.*)$')
  if cmd == 'MAPA' then
    abrirMapa(resto or '')
  elseif cmd == 'FECHA' then
    fechar()
  end
end

function init()
  janela = g_ui.displayUI('fly')
  janela:hide()
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, {onGameEnd = fechar})
end

function terminate()
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  disconnect(g_game, {onGameEnd = fechar})
  if janela then janela:destroy() janela = nil end
end
