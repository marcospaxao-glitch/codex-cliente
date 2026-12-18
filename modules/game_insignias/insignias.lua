-- ============================================================
-- CODEX - Insignias de ginasio (opcode 143)
-- Botao no topo (e Ctrl+Shift+I): mostra as 8 insignias, quais o
-- jogador ja conquistou, o proximo lider e as bloqueadas.
-- Servidor: data/lib/core/codexinsignias.lua
-- ============================================================
local OPCODE = 143
local HOTKEY = 'Ctrl+Shift+I'
local janela, botao = nil, nil

local TIPO_COR = {Pedra = '#c8a46a', Agua = '#5aa9ff', Eletrico = '#ffd84a', Grama = '#6bd36b',
  Veneno = '#b48cff', Psiquico = '#ff7ab8', Fogo = '#ff8a3d', Terra = '#d9a05b'}

local function send(texto)
  local protocol = g_game.getProtocolGame()
  if protocol then protocol:sendExtendedOpcode(OPCODE, texto) end
end

local function split(txt, sep)
  local t = {}
  for parte in (tostring(txt or '') .. sep):gmatch('(.-)%' .. sep) do t[#t + 1] = parte end
  return t
end

function hide()
  if janela then janela:hide() end
end

function show()
  if not janela then return end
  janela:show()
  janela:raise()
  janela:focus()
  send('REQ')
end

function toggle()
  if not janela then return end
  if janela:isVisible() then hide() else show() end
end

-- abre a badge bag (slot 8 do inventario), igual ao botao antigo
function abrirBolsa()
  local player = g_game.getLocalPlayer()
  if not player then return end
  local item = player:getInventoryItem(8)
  if item then
    if item:isContainer() then g_game.open(item) else g_game.useInventoryItem(item:getId()) end
  elseif modules.game_textmessage then
    modules.game_textmessage.displayFailureMessage('Voce nao esta com a badge bag.')
  end
end

local function montar(partes)
  local tem = tonumber(partes[2]) or 0
  local nova = partes[4] or ''
  local lista = {}
  for _, bloco in ipairs(split(partes[3] or '', ';')) do
    local c = split(bloco, '~')
    if c[1] and c[1] ~= '' then
      lista[#lista + 1] = {nome = c[2], lider = c[3], cidade = c[4], tipo = c[5], badge = tonumber(c[6]) or 0,
        retrato = tonumber(c[7]) or 0, tem = c[8] == '1'}
    end
  end
  local total = #lista
  janela:recursiveGetChildById('contagem'):setText('Voce tem ' .. tem .. ' de ' .. total .. ' insignias')
  local fundo = janela:recursiveGetChildById('barraFundo')
  local frac = total > 0 and tem / total or 0
  fundo:getChildById('barra'):setWidth(math.floor((fundo:getWidth() - 2) * frac))

  -- o proximo desafio e o primeiro lider que ainda falta (eles sao em ordem)
  local proximo = nil
  for i, b in ipairs(lista) do
    if not b.tem then proximo = i break end
  end
  local grade = janela:getChildById('grade')
  grade:destroyChildren()
  for i, b in ipairs(lista) do
    local c = g_ui.createWidget('InsCard', grade)
    local item = c:getChildById('item')
    item:setItemId(b.tem and b.badge or b.retrato)
    c:getChildById('nome'):setText(b.nome)
    c:getChildById('lider'):setText(b.lider .. ' - ' .. b.cidade)
    local est = c:getChildById('estado')
    if b.tem then
      est:setText(b.nome == nova and 'Nova!' or 'Conquistada')
      est:setColor('#6bd36b')
      c:setOn(b.nome == nova)
    elseif i == proximo then
      est:setText('Proximo desafio')
      est:setColor('#ffd84a')
      c:setOn(true)
      item:setOpacity(0.7)
    else
      est:setText('Bloqueada')
      est:setColor('#8b9ab3')
      item:setOpacity(0.35)
    end
    c:setTooltip(b.nome .. '\nLider: ' .. b.lider .. ' (' .. b.cidade .. ')\nGinasio do tipo ' .. b.tipo ..
      (b.tem and '\nConquistada!' or ''))
    c:getChildById('lider'):setColor(b.tem and (TIPO_COR[b.tipo] or '#9fb3cf') or '#9fb3cf')
  end
  local px = janela:recursiveGetChildById('proximo')
  if nova ~= '' then
    px:setText('Parabens! Voce conquistou a ' .. nova .. '.' ..
      (proximo and (' Proximo: ' .. lista[proximo].lider .. ' em ' .. lista[proximo].cidade .. '.') or ''))
    px:setColor('#6bd36b')
  elseif proximo then
    local b = lista[proximo]
    px:setText('Proximo desafio: ' .. b.lider .. ', no Ginasio de ' .. b.cidade .. ' (tipo ' .. b.tipo .. ').')
    px:setColor('#ffd84a')
  else
    px:setText('Voce tem todas as insignias de Kanto!')
    px:setColor('#6bd36b')
  end
end

local function onOpcode(protocol, opcode, buffer)
  if not janela then return end
  local partes = split(buffer, '|')
  if partes[1] == 'LISTA' or partes[1] == 'NOVA' then
    montar(partes)
    if partes[1] == 'NOVA' then
      janela:show()
      janela:raise()
    end
  end
end

local function onGameEnd() hide() end

function init()
  janela = g_ui.displayUI('insignias')
  janela:hide()
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  local tm = modules.client_topmenu
  if tm and tm.addRightGameButton then
    botao = tm.addRightGameButton('codexInsigniasButton', 'Insignias (' .. HOTKEY .. ')', '/images/topbuttons/codex/gym', toggle)
  end
  g_keyboard.bindKeyDown(HOTKEY, toggle)
  connect(g_game, {onGameEnd = onGameEnd})
end

function terminate()
  disconnect(g_game, {onGameEnd = onGameEnd})
  g_keyboard.unbindKeyDown(HOTKEY)
  pcall(function() ProtocolGame.unregisterExtendedOpcode(OPCODE) end)
  if botao then botao:destroy() botao = nil end
  if janela then janela:destroy() janela = nil end
end
