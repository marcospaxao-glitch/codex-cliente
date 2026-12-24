-- ============================================================
-- CODEX - !online em janela (opcode 146)
-- Abas: "Online" (todos logados) e "UP OFF" (deslogados na
-- Maquina de Treino). Busca por nome. Servidor: codexonline.lua
-- ============================================================
local OPCODE = 146
local janela = nil
local dados = {online = {}, upoff = {}}
local aba = 'online'

local function send(texto)
  local protocol = g_game.getProtocolGame()
  if protocol then protocol:sendExtendedOpcode(OPCODE, texto) end
end

local function split(txt, sep)
  local t = {}
  for parte in (tostring(txt or '') .. sep):gmatch('(.-)%' .. sep) do t[#t + 1] = parte end
  return t
end

local function tempoTexto(s)
  s = tonumber(s) or -1
  if s < 0 then return '-' end
  if s < 60 then return 'agora' end
  local h, m = math.floor(s / 3600), math.floor((s % 3600) / 60)
  if h >= 24 then return math.floor(h / 24) .. 'd ' .. (h % 24) .. 'h' end
  if h > 0 then return h .. 'h ' .. m .. 'min' end
  return m .. ' min'
end

function hide()
  if janela then janela:hide() end
end

function atualizar()
  send('REQ')
end

local function desenhar()
  if not janela then return end
  local abas = janela:getChildById('abas')
  abas:destroyChildren()
  for _, a in ipairs({{'online', 'Online'}, {'upoff', 'UP OFF'}}) do
    local b = g_ui.createWidget('OnAba', abas)
    b:setText(a[2] .. '  (' .. #dados[a[1]] .. ')')
    b:setOn(aba == a[1])
    b.onClick = function() aba = a[1] desenhar() end
  end

  local up = aba == 'upoff'
  local cab = janela:getChildById('cabecalho')
  cab:getChildById('cModo'):setVisible(up)
  cab:getChildById('cTempo'):setVisible(up)

  local busca = janela:recursiveGetChildById('busca'):getText():lower()
  local meu = g_game.getCharacterName and g_game.getCharacterName() or ''
  local lista = janela:getChildById('lista')
  lista:destroyChildren()
  local n = 0
  for i, p in ipairs(dados[aba]) do
    if busca == '' or p.nome:lower():find(busca, 1, true) then
      n = n + 1
      local l = g_ui.createWidget('OnLinha', lista)
      l:getChildById('pos'):setText(i .. '.')
      l:getChildById('nome'):setText(p.nome)
      l:getChildById('level'):setText(tostring(p.level))
      l:getChildById('modo'):setText(up and p.modo or '')
      l:getChildById('tempo'):setText(up and tempoTexto(p.tempo) or '')
      if p.modo and p.modo:find('Caca') then l:getChildById('modo'):setColor('#ff9a5a') end
      if p.nome == meu then
        l:setOn(true)
        l:getChildById('nome'):setColor('#ffd84a')
      end
    end
  end

  local cont = janela:recursiveGetChildById('contagem')
  if up then
    cont:setText(#dados.upoff .. ' treinando no UP OFF')
  else
    cont:setText(#dados.online .. ' jogador' .. (#dados.online == 1 and '' or 'es') .. ' online')
  end
  local vazio = janela:getChildById('vazio')
  if n == 0 then
    vazio:setText(busca ~= '' and ('Ninguem encontrado com "' .. busca .. '".') or
      (up and 'Ninguem no UP OFF agora.' or 'Ninguem online.'))
    vazio:show()
  else
    vazio:hide()
  end
  janela:recursiveGetChildById('dica'):setText(up and 'UP OFF: deslogados na Maquina de Treino' or 'Ordenado por level')
end

local function onOpcode(protocol, opcode, buffer)
  if not janela then return end
  local f = split(buffer, '|')
  if f[1] ~= 'ABRIR' and f[1] ~= 'LISTA' then return end
  dados.online, dados.upoff = {}, {}
  for _, b in ipairs(split(f[3] or '', ';')) do
    local c = split(b, '~')
    if c[1] and c[1] ~= '' then dados.online[#dados.online + 1] = {nome = c[1], level = tonumber(c[2]) or 0} end
  end
  for _, b in ipairs(split(f[5] or '', ';')) do
    local c = split(b, '~')
    if c[1] and c[1] ~= '' then
      dados.upoff[#dados.upoff + 1] = {nome = c[1], level = tonumber(c[2]) or 0, modo = c[3] or '', tempo = tonumber(c[4]) or -1}
    end
  end
  if f[1] == 'ABRIR' then
    aba = 'online'
    janela:show()
    janela:raise()
    janela:focus()
  end
  desenhar()
end

local function onGameEnd() hide() end

function init()
  janela = g_ui.displayUI('online')
  janela:hide()
  janela:recursiveGetChildById('busca').onTextChange = function() desenhar() end
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, {onGameEnd = onGameEnd})
end

function terminate()
  disconnect(g_game, {onGameEnd = onGameEnd})
  pcall(function() ProtocolGame.unregisterExtendedOpcode(OPCODE) end)
  if janela then janela:destroy() janela = nil end
end
