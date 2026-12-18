-- ============================================================
-- CODEX - Maquinas de bebidas: janela da loja (opcode 142)
-- Servidor: data/lib/core/codexbebidas.lua
--   S -> C  ABRIR|titulo|saldo|indice:clientId:nome:preco;...
--           OK|saldo|mensagem    ERRO|mensagem
--   C -> S  COMPRAR|indice|quantidade
-- ============================================================
local OPCODE = 142
local MAX = 100
local janela = nil
local itens = {}
local qtds = {}
local saldo = 0
local esperando = false

local function send(texto)
  local protocol = g_game.getProtocolGame()
  if protocol then protocol:sendExtendedOpcode(OPCODE, texto) end
end

local function fmt(n)
  local s = tostring(math.floor(tonumber(n) or 0))
  while true do
    local k
    s, k = s:gsub('^(-?%d+)(%d%d%d)', '%1.%2')
    if k == 0 then break end
  end
  return s
end

local function split(txt, sep)
  local t = {}
  for parte in (tostring(txt or '') .. sep):gmatch('(.-)%' .. sep) do t[#t + 1] = parte end
  return t
end

local function setStatus(texto, cor)
  local st = janela:recursiveGetChildById('status')
  st:setText(texto)
  st:setColor(cor or '#c8d6ee')
end

local function atualizarLinha(linha, i)
  local e = itens[i]
  local q = qtds[i] or 1
  linha:getChildById('qtd'):setText(tostring(q))
  linha:getChildById('preco'):setText(fmt(e.preco) .. ' gp cada  -  total ' .. fmt(e.preco * q) .. ' gp')
  linha:getChildById('menos'):setEnabled(q > 1)
  linha:getChildById('mais'):setEnabled(q < MAX)
  linha:getChildById('comprar'):setEnabled(not esperando and saldo >= e.preco * q)
end

local function render()
  local lista = janela:getChildById('lista')
  lista:destroyChildren()
  for i, e in ipairs(itens) do
    local linha = g_ui.createWidget('BebLinha', lista)
    linha:getChildById('item'):setItemId(e.clientId)
    linha:getChildById('nome'):setText(e.nome)
    linha:getChildById('menos').onClick = function()
      qtds[i] = math.max(1, (qtds[i] or 1) - 1)
      atualizarLinha(linha, i)
    end
    linha:getChildById('mais').onClick = function()
      qtds[i] = math.min(MAX, (qtds[i] or 1) + 1)
      atualizarLinha(linha, i)
    end
    linha:getChildById('comprar').onClick = function()
      if esperando then return end
      esperando = true
      setStatus('Comprando...')
      send('COMPRAR|' .. e.indice .. '|' .. (qtds[i] or 1))
      for j, l in ipairs(lista:getChildren()) do atualizarLinha(l, j) end
    end
    atualizarLinha(linha, i)
  end
  local n = math.max(1, #itens)
  lista:setHeight(n * 58 + (n - 1) * 6)
  janela:setHeight(43 + 10 + 32 + 10 + lista:getHeight() + 12 + 34 + 14)
  janela:recursiveGetChildById('saldo'):setText(fmt(saldo) .. ' gp')
end

function hide()
  if janela then janela:hide() end
end

local function abrir(partes)
  janela:getChildById('titulo'):setText(partes[2] ~= '' and partes[2] or 'Maquina de Bebidas')
  saldo = tonumber(partes[3]) or 0
  itens, qtds, esperando = {}, {}, false
  for _, bloco in ipairs(split(partes[4] or '', ';')) do
    local idx, cid, nome, preco = bloco:match('^(%d+):(%d+):([^:]*):(%d+)$')
    if idx then itens[#itens + 1] = {indice = tonumber(idx), clientId = tonumber(cid), nome = nome, preco = tonumber(preco)} end
  end
  render()
  setStatus('Escolha a quantidade e clique em Comprar.')
  janela:show()
  janela:raise()
  janela:focus()
end

local function onOpcode(protocol, opcode, buffer)
  if not janela then return end
  local partes = split(buffer, '|')
  if partes[1] == 'ABRIR' then
    abrir(partes)
  elseif partes[1] == 'OK' then
    esperando = false
    saldo = tonumber(partes[2]) or saldo
    render()
    setStatus(partes[3] or 'Compra feita!', '#6bd36b')
  elseif partes[1] == 'ERRO' then
    esperando = false
    render()
    setStatus(partes[2] or 'Nao foi possivel comprar.', '#ff6b6b')
  end
end

function init()
  janela = g_ui.displayUI('bebidas')
  janela:hide()
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, { onGameEnd = hide })
end

function terminate()
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  disconnect(g_game, { onGameEnd = hide })
  if janela then janela:destroy() janela = nil end
end
