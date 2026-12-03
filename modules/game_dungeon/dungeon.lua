-- ============================================================
-- TERMINAL DE DUNGEONS (Codex) - opcode 113
-- Abre quando o jogador usa o terminal (item 34087) no jogo.
-- Abas: "Lendarios" (salas solo, pagas em tokens) e "Estagio 1..6"
-- (dungeons de ondas em equipe, pagas com o ticket do estagio).
-- Arte: arte/<chave>.png (cartao) e arte/<chave>_info.png (detalhe).
-- ============================================================
local OPCODE = 113
local ART = '/modules/game_dungeon/arte/'
local ESTAGIOS = 6

local window = nil
local listPanel = nil
local tokens = 0
local rows = {}        -- lendarios
local ondas = {}       -- dungeons de ondas
local selectedKey = nil
local cards = {}
local aba = 0          -- 0 = lendarios, 1..6 = estagio
local abas = {}

local function send(text)
  local protocol = g_game.getProtocolGame()
  if protocol then protocol:sendExtendedOpcode(OPCODE, text) end
end

function hide()
  if window then window:hide() end
end

function refresh()
  send('LIST')
end

local function art(key, suffix)
  local path = ART .. key .. (suffix or '') .. '.png'
  if g_resources.fileExists(path) then return path end
  return nil
end

local function listaAtual()
  if aba == 0 then return rows end
  local l = {}
  for _, d in ipairs(ondas) do
    if d.tier == aba then l[#l + 1] = d end
  end
  return l
end

local function find(key)
  for _, d in ipairs(listaAtual()) do
    if d.key == key then return d end
  end
  return nil
end

local function ticketsDoEstagio(tier)
  for _, d in ipairs(ondas) do
    if d.tier == tier then return d.have, d.ticketName end
  end
  return 0, 'Ticket dungeon estagio ' .. tier
end

local function confirmar(titulo, texto, acao)
  local box
  box = displayGeneralBox(titulo, texto, {
    {text = 'Sim', callback = function() box:destroy() acao() end},
    {text = 'Nao', callback = function() box:destroy() end},
    anchor = AnchorHorizontalCenter
  }, function() box:destroy() acao() end, function() box:destroy() end)
end

local function showDetailLendario(d, detail, enter)
  local rooms, price = detail:getChildById('roomsInfo'), detail:getChildById('priceInfo')
  detail:getChildById('rules'):setText('Sozinho - derrote e abra o bau')
  if not d.active then
    rooms:setText('Em breve')
    rooms:setColor('#6f86a8')
    price:setText('')
    enter:setEnabled(false)
    return
  end
  rooms:setText('Salas livres: ' .. d.free .. ' de ' .. d.rooms)
  rooms:setColor(d.free > 0 and '#5fd35f' or '#ff6b6b')
  price:setText('Entrada: ' .. d.price .. ' tokens')
  price:setColor(tokens >= d.price and '#dce8f5' or '#ff6b6b')
  local can = d.free > 0 and tokens >= d.price
  enter:setEnabled(can)
  if tokens < d.price then
    enter:setTooltip('Faltam ' .. (d.price - tokens) .. ' tokens')
  elseif d.free == 0 then
    enter:setTooltip('Todas as salas ocupadas')
  end
  enter.onClick = function()
    confirmar('Entrar na dungeon', 'Entrar na ' .. d.name .. ' por ' .. d.price .. ' tokens?', function() send('ENTER|' .. d.key) end)
  end
end

local function showDetailOndas(d, detail, enter)
  local rooms, price = detail:getChildById('roomsInfo'), detail:getChildById('priceInfo')
  local rules = detail:getChildById('rules')
  rules:setText('Ate ' .. d.max .. ' em party - ' .. d.waves .. ' ondas' .. (d.boss ~= '' and (' - boss ' .. d.boss) or ''))
  if not d.active then
    rooms:setText('Em breve')
    rooms:setColor('#6f86a8')
    price:setText('')
    enter:setEnabled(false)
    return
  end
  rooms:setText(d.busy and 'Ocupada - tem uma equipe dentro' or 'Livre')
  rooms:setColor(d.busy and '#ff6b6b' or '#5fd35f')
  price:setText('1x ' .. d.ticketName .. ' (voce tem ' .. d.have .. ')')
  price:setColor(d.have > 0 and '#dce8f5' or '#ff6b6b')
  local item = detail:getChildById('ticketItem')
  if d.ticketCid > 0 then
    item:setItemId(d.ticketCid)
    item:show()
  end
  enter:setEnabled(not d.busy and d.have > 0)
  if d.have <= 0 then
    enter:setTooltip('Voce precisa de 1 ' .. d.ticketName)
  elseif d.busy then
    enter:setTooltip('Espere a equipe que esta dentro terminar')
  end
  enter.onClick = function()
    confirmar('Entrar na dungeon', 'Entrar na ' .. d.name .. '?\nCada jogador da equipe (party perto de voce, ate ' .. d.max ..
      ') usa 1 ' .. d.ticketName .. '.', function() send('ENTER|' .. d.key) end)
  end
end

local function showDetail(d)
  local detail = window:getChildById('detail')
  local enter = detail:getChildById('enterButton')
  detail:getChildById('ticketItem'):hide()
  enter:setTooltip('')
  if not d then
    detail:getChildById('art'):setImageSource('')
    detail:getChildById('name'):setText('')
    detail:getChildById('roomsInfo'):setText(aba == 0 and 'Escolha uma dungeon' or 'Nenhuma dungeon neste estagio')
    detail:getChildById('roomsInfo'):setColor('#6f86a8')
    detail:getChildById('priceInfo'):setText('')
    detail:getChildById('rules'):setText('')
    enter:setEnabled(false)
    return
  end
  detail:getChildById('art'):setImageSource(art(d.art or d.key, '_info') or '')
  detail:getChildById('name'):setText(d.name:upper())
  if aba == 0 then showDetailLendario(d, detail, enter) else showDetailOndas(d, detail, enter) end
end

local function select(key)
  selectedKey = key
  for k, card in pairs(cards) do card:setOn(k == key) end
  showDetail(find(key))
end

local function cartaoLendario(card, d)
  local banner = art(d.key)
  if banner then card:getChildById('banner'):setImageSource(banner) end
  if d.active then
    local rooms = card:getChildById('rooms')
    rooms:setText(d.free > 0 and ('Salas ' .. d.free .. '/' .. d.rooms) or 'Lotada')
    rooms:setColor(d.free > 0 and '#5fd35f' or '#ff6b6b')
    local price = card:getChildById('price')
    price:setText(d.price .. ' tokens')
    if tokens < d.price then price:setBackgroundColor('#6f86a8') end
  else
    card:getChildById('rooms'):hide()
    card:getChildById('price'):hide()
    card:getChildById('shade'):show()
    card:getChildById('soon'):show()
  end
end

local function cartaoOndas(card, d)
  local banner = art(d.art or d.key)
  if banner then
    card:getChildById('banner'):setImageSource(banner)
  else
    -- sem arte: cartao com o nome
    card:getChildById('banner'):setBackgroundColor('#13243d')
    local t = card:getChildById('title')
    t:setText(d.name:upper())
    t:show()
    local st = card:getChildById('subtitle')
    st:setText(d.waves .. ' ondas' .. (d.boss ~= '' and (' - boss ' .. d.boss) or '') .. ' - ate ' .. d.max .. ' jogadores')
    st:show()
  end
  if d.active then
    local rooms = card:getChildById('rooms')
    rooms:setText(d.busy and 'Ocupada' or 'Livre')
    rooms:setColor(d.busy and '#ff6b6b' or '#5fd35f')
    local price = card:getChildById('price')
    price:setText('1 ticket')
    if d.have <= 0 then price:setBackgroundColor('#6f86a8') end
  else
    card:getChildById('rooms'):hide()
    card:getChildById('price'):hide()
    card:getChildById('shade'):show()
    card:getChildById('soon'):show()
  end
end

local function render()
  if not window then return end
  listPanel:destroyChildren()
  cards = {}
  for i, b in pairs(abas) do b:setOn(i == aba) end
  local bottom = window:getChildById('bottomBar'):getChildById('tokens')
  if aba == 0 then
    bottom:setText('Seus tokens: ' .. tokens)
  else
    local have, nome = ticketsDoEstagio(aba)
    bottom:setText(nome .. ': ' .. have)
  end
  local lista = listaAtual()
  if #lista == 0 then
    local vazio = g_ui.createWidget('DungeonEmpty', listPanel)
    vazio:setText(aba == 0 and 'Nenhuma dungeon.' or ('Nenhuma dungeon no estagio ' .. aba .. ' ainda.'))
  end
  for _, d in ipairs(lista) do
    local card = g_ui.createWidget('DungeonCard', listPanel)
    if aba == 0 then cartaoLendario(card, d) else cartaoOndas(card, d) end
    card:setTooltip(d.name)
    card.onClick = function() select(d.key) end
    cards[d.key] = card
  end
  if not selectedKey or not find(selectedKey) then
    selectedKey = lista[1] and lista[1].key or nil
  end
  select(selectedKey)
end

local function trocarAba(i)
  aba = i
  selectedKey = nil
  render()
end

-- ============================================================
-- PAINEL DENTRO DA DUNGEON DE ONDAS (H|...)
-- H|fase|nome|segundos|estagio|total|mortos|meta|boss|bossVivo|Nome,abates;Nome,abates
-- ============================================================
local hud = nil
local hudSome = nil

local function esconderHud()
  if hudSome then removeEvent(hudSome) hudSome = nil end
  if hud then hud:destroy() hud = nil end
end

local function mmss(s)
  s = math.max(0, tonumber(s) or 0)
  return string.format('%d:%02d', math.floor(s / 60), s % 60)
end

local function mostrarHud(f)
  local fase = f[2]
  if fase == 'sair' then esconderHud() return end
  if not hud then
    local mapa = modules.game_interface and modules.game_interface.getMapPanel and modules.game_interface.getMapPanel()
    if not mapa then return end
    hud = g_ui.createWidget('DungeonHud', mapa)
    hud:addAnchor(AnchorTop, 'parent', AnchorTop)
    hud:addAnchor(AnchorHorizontalCenter, 'parent', AnchorHorizontalCenter)
    hud:setMarginTop(40)
  end
  if hudSome then removeEvent(hudSome) hudSome = nil end
  local seg, est, total = tonumber(f[4]) or 0, tonumber(f[5]) or 0, tonumber(f[6]) or 0
  local mortos, meta, boss, bossVivo = tonumber(f[7]) or 0, tonumber(f[8]) or 0, f[9] or '', f[10] == '1'
  hud:getChildById('hudNome'):setText(f[3] or '')
  local faseL, tempo, barra = hud:getChildById('hudFase'), hud:getChildById('hudTempo'), hud:getChildById('hudBarra')
  barra:setOn(true)
  tempo:setColor('#ffffff')
  if fase == 'espera' then
    faseL:setText('A passagem abre em')
    faseL:setColor('#dce8f5')
    tempo:setText(mmss(seg))
    barra:setPercent(100)
    barra:setBackgroundColor('#2a4f7a')
    barra:setText('Prepare a equipe! ' .. total .. ' estagios')
  elseif fase == 'estagio' or fase == 'boss' then
    faseL:setText('Estagio ' .. est .. '/' .. total)
    faseL:setColor('#dce8f5')
    tempo:setText(mmss(seg))
    if seg <= 60 then tempo:setColor('#ff6b6b') end
    if fase == 'boss' then
      barra:setPercent(100)
      barra:setBackgroundColor('#b02a2a')
      barra:setText('BOSS ' .. boss)
    elseif meta > 0 then
      barra:setPercent(math.floor(mortos * 100 / meta))
      barra:setBackgroundColor('#2f8f2f')
      barra:setText(mortos .. '/' .. meta .. ' eliminados')
    else
      barra:setPercent(100)
      barra:setBackgroundColor('#b02a2a')
      barra:setText('Derrote o boss ' .. boss)
    end
  elseif fase == 'vitoria' then
    faseL:setText('Concluida!')
    faseL:setColor('#5fd35f')
    tempo:setText('')
    barra:setPercent(100)
    barra:setBackgroundColor('#2f8f2f')
    barra:setText(boss ~= '' and boss or 'Dungeon concluida!')
    hudSome = scheduleEvent(esconderHud, 10000)
  else -- falhou
    faseL:setText('Falhou')
    faseL:setColor('#ff6b6b')
    tempo:setText('')
    barra:setPercent(100)
    barra:setBackgroundColor('#b02a2a')
    barra:setText(boss ~= '' and boss or 'A dungeon foi reiniciada')
    hudSome = scheduleEvent(esconderHud, 6000)
  end
  -- rank
  local painel = hud:getChildById('hudRank')
  painel:destroyChildren()
  local eu = g_game.getLocalPlayer() and g_game.getLocalPlayer():getName() or ''
  local n = 0
  for nome, abates in (f[11] or ''):gmatch('([^,;]+),(%d+)') do
    n = n + 1
    local l = g_ui.createWidget('DungeonHudRank', painel)
    l:setText(n .. 'o  ' .. nome .. '  -  ' .. abates .. ' abates')
    if nome == eu then l:setColor('#f2c400') end
  end
  hud:setHeight(10 + 14 + 3 + 14 + 4 + 14 + 4 + n * 14 + 4)
end

local function onOpcode(protocol, opcode, buffer)
  buffer = tostring(buffer or '')
  if buffer:sub(1, 2) == 'H|' then
    local f = {}
    for field in (buffer .. '|'):gmatch('(.-)|') do f[#f + 1] = field end
    mostrarHud(f)
    return
  end
  if buffer == 'OPEN' then
    window:show()
    window:raise()
    window:focus()
    return
  elseif buffer == 'CLOSE' then
    hide()
    return
  end
  local newRows, newOndas = nil, nil
  for line in (buffer .. '\n'):gmatch('(.-)\n') do
    local f = {}
    for field in (line .. '|'):gmatch('(.-)|') do f[#f + 1] = field end
    if f[1] == 'D' then
      tokens = tonumber(f[2]) or 0
      newRows = {}
    elseif f[1] == 'R' and newRows then
      newRows[#newRows + 1] = {key = f[2], name = f[3], poke = f[4], price = tonumber(f[5]) or 0,
        free = tonumber(f[6]) or 0, rooms = tonumber(f[7]) or 3, active = f[8] == '1'}
    elseif f[1] == 'O' then
      newOndas = {}
    elseif f[1] == 'W' and newOndas then
      -- W|chave|nome|estagio|ticketNome|ticketCid|tem|ocupada|max|ondas|boss|ativa|arte
      newOndas[#newOndas + 1] = {key = f[2], name = f[3], tier = tonumber(f[4]) or 1, ticketName = f[5] or 'ticket',
        ticketCid = tonumber(f[6]) or 0, have = tonumber(f[7]) or 0, busy = f[8] == '1', max = tonumber(f[9]) or 4,
        waves = tonumber(f[10]) or 1, boss = f[11] or '', active = f[12] ~= '0', art = (f[13] and f[13] ~= '') and f[13] or nil}
    end
  end
  if newRows then rows = newRows end
  if newOndas then ondas = newOndas end
  if newRows or newOndas then render() end
end

function init()
  window = g_ui.displayUI('dungeon')
  window:hide()
  listPanel = window:getChildById('list')
  local tabs = window:getChildById('tabs')
  for i = 0, ESTAGIOS do
    local b = g_ui.createWidget('DungeonTab', tabs)
    b:setText(i == 0 and 'Lendarios' or ('Estagio ' .. i))
    b.onClick = function() trocarAba(i) end
    abas[i] = b
  end
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, {onGameEnd = hide})
  connect(g_game, {onGameEnd = esconderHud})
end

function terminate()
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  disconnect(g_game, {onGameEnd = hide})
  disconnect(g_game, {onGameEnd = esconderHud})
  esconderHud()
  if window then window:destroy() window = nil end
  abas = {}
end
