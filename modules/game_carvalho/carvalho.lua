-- ============================================================
-- CODEX - Professor Carvalho: janela do pokemon inicial (opcode 141)
-- Servidor: data/lib/core/codexcarvalho.lua
--   S -> C  ABRIR|nivel|Kanto=Bulbasaur:planta,Charmander:fogo,...;Johto=...
--           FEITO|mensagem   ERRO|mensagem
--   C -> S  ESCOLHER|Nome
-- ============================================================
local OPCODE = 141
local janela = nil
local regioes = {}       -- {{nome, lista = {{nome, tipo}}}}
local nivel = 5
local atual = 1          -- regiao aberta
local escolhido = nil    -- nome do pokemon
local terminado = false

local CORES = {planta = '#6bd36b', fogo = '#ff8a3d', agua = '#5aa9ff'}
local NOMES_TIPO = {planta = 'Planta', fogo = 'Fogo', agua = 'Agua'}

local function send(texto)
  local protocol = g_game.getProtocolGame()
  if protocol then protocol:sendExtendedOpcode(OPCODE, texto) end
end

local function sprite(nome) return '/modules/game_pokemonbar/bar_icon/' .. tostring(nome or ''):lower() .. '.png' end

local function split(txt, sep)
  local t = {}
  for parte in (tostring(txt or '') .. sep):gmatch('(.-)' .. sep:gsub('%p', '%%%0')) do t[#t + 1] = parte end
  return t
end

local function setStatus(texto, cor)
  local st = janela:recursiveGetChildById('status')
  st:setText(texto)
  st:setColor(cor or '#c8d6ee')
end

local function atualizarRodape()
  local btn = janela:recursiveGetChildById('confirmar')
  if terminado then
    btn:setText('Fechar')
    btn:setEnabled(true)
    return
  end
  btn:setText('Confirmar')
  btn:setEnabled(escolhido ~= nil)
  if escolhido then
    local tipo
    for _, r in ipairs(regioes) do for _, p in ipairs(r.lista) do if p[1] == escolhido then tipo = p[2] end end end
    setStatus(escolhido .. ' (' .. (NOMES_TIPO[tipo] or tipo or '') .. '), nivel ' .. nivel .. '. Clique em Confirmar para levar.', '#ffd84a')
  else
    setStatus('Escolha uma regiao e depois o seu pokemon.')
  end
end

local renderCards

local function renderAbas()
  local painel = janela:getChildById('abas')
  painel:destroyChildren()
  for i, r in ipairs(regioes) do
    local b = g_ui.createWidget('CarvAba', painel)
    b:setText(r.nome)
    b:setOn(i == atual)
    b.onClick = function()
      atual = i
      renderAbas()
      renderCards()
    end
  end
end

renderCards = function()
  local painel = janela:getChildById('cards')
  painel:destroyChildren()
  local r = regioes[atual]
  if not r then return end
  for _, p in ipairs(r.lista) do
    local nome, tipo = p[1], p[2]
    local c = g_ui.createWidget('CarvCard', painel)
    c:getChildById('poke'):setImageSource(sprite(nome))
    c:getChildById('nome'):setText(nome)
    local t = c:getChildById('tipo')
    t:setText(NOMES_TIPO[tipo] or tipo)
    t:setColor(CORES[tipo] or '#9fb3cf')
    c:setOn(escolhido == nome)
    local b = c:getChildById('escolher')
    b:setText(escolhido == nome and 'Escolhido' or 'Escolher')
    b:setEnabled(not terminado)
    b.onClick = function()
      escolhido = nome
      renderCards()
      atualizarRodape()
    end
  end
end

function hide()
  if janela then janela:hide() end
end

function confirmar()
  if terminado then hide() return end
  if not escolhido then return end
  janela:recursiveGetChildById('confirmar'):setEnabled(false)
  setStatus('Aguarde...')
  send('ESCOLHER|' .. escolhido)
end

local function abrir(buffer)
  local partes = split(buffer, '|')
  nivel = tonumber(partes[2]) or 5
  regioes = {}
  for _, bloco in ipairs(split(partes[3] or '', ';')) do
    local nome, resto = bloco:match('^([^=]+)=(.*)$')
    if nome then
      local lista = {}
      for _, item in ipairs(split(resto, ',')) do
        local n, t = item:match('^([^:]+):(.*)$')
        if n then lista[#lista + 1] = {n, t} end
      end
      regioes[#regioes + 1] = {nome = nome, lista = lista}
    end
  end
  atual, escolhido, terminado = 1, nil, false
  renderAbas()
  renderCards()
  atualizarRodape()
  janela:show()
  janela:raise()
  janela:focus()
end

local function onOpcode(protocol, opcode, buffer)
  if not janela then return end
  local cmd, resto = tostring(buffer):match('^(%u+)|?(.*)$')
  if cmd == 'ABRIR' then
    abrir(buffer)
  elseif cmd == 'FEITO' then
    terminado = true
    renderCards()
    atualizarRodape()
    setStatus(resto, '#6bd36b')
  elseif cmd == 'ERRO' then
    atualizarRodape()
    setStatus(resto, '#ff6b6b')
  end
end

function init()
  janela = g_ui.displayUI('carvalho')
  janela:hide()
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, { onGameEnd = hide })
end

function terminate()
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  disconnect(g_game, { onGameEnd = hide })
  if janela then janela:destroy() janela = nil end
end
