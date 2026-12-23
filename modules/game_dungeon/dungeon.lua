-- ============================================================
-- TERMINAL DE DUNGEONS (Codex) - opcode 113
-- Abre quando o jogador usa o terminal (item 34087) no jogo.
-- Abas: "Estagio 1..6" (dungeons de ondas; a antiga aba Lendarios saiu)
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
local aba = 1          -- 1..6 = estagio (a aba Lendarios saiu: agora tudo e dungeon de ondas)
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

-- etiquetas coloridas (fundo cheio + borda + texto branco) para ler bem em cima da arte
local TAGS = {
  livre     = {'#1f6b32', '#5fd35f', '#ffffff'},
  ocupada   = {'#7a1f1f', '#ff6b6b', '#ffffff'},
  sala      = {'#7a5200', '#f2c400', '#ffffff'},
  preco     = {'#1d3f6e', '#6fa8ff', '#ffffff'},
  falta     = {'#3a3f47', '#8b9ab3', '#c0c8d4'},
  breve     = {'#3a3f47', '#8b9ab3', '#c0c8d4'},
}

-- largura = texto + 8 px de cada lado; texto centralizado na etiqueta
local function medir(w)
  local ts = w:getTextSize()
  w:setWidth(math.max(20, ts.width + 16))
end

local function tag(w, tipo, texto)
  local t = TAGS[tipo]
  if texto then w:setText(texto) end
  medir(w)
  if not t then
    w:setBackgroundColor('#00000000')
    w:setBorderWidth(0)
    w:setColor('#9fb2cc')
    return
  end
  w:setBackgroundColor(t[1])
  w:setBorderWidth(1)
  w:setBorderColor(t[2])
  w:setColor(t[3])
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
    tag(rooms, 'breve', 'EM BREVE')
    price:setText('')
    enter:setEnabled(false)
    return
  end
  tag(rooms, d.free > 0 and 'livre' or 'ocupada', d.free > 0 and ('SALAS LIVRES  ' .. d.free .. '/' .. d.rooms) or 'LOTADA')
  price:setText('Entrada: ' .. d.price .. ' tokens  (voce tem ' .. tokens .. ')')
  price:setColor(tokens >= d.price and '#ffffff' or '#ff8f8f')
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

-- ------------------------------------------------------------
-- RECOMPENSAS (servidor manda no campo 18 da linha W):
--   lugar:cid,min,max,nome~cid,min,max,nome;lugar:...
-- ------------------------------------------------------------
local function lerPremios(txt)
  local p = {}
  for lugar, itens in tostring(txt or ''):gmatch('(%d+):([^;]*)') do
    local l = {}
    for cid, mn, mx, nome in (itens .. '~'):gmatch('(%d+),(%d+),(%d+),([^~]*)~') do
      l[#l + 1] = {cid = tonumber(cid), min = tonumber(mn), max = tonumber(mx), nome = nome}
    end
    p[tonumber(lugar)] = l
  end
  return p
end

local function textoQtd(it)
  if it.min == it.max then return tostring(it.min) end
  return it.min .. '-' .. it.max
end

local function iconePremio(pai, it)
  local w = g_ui.createWidget('DungeonPremioIcone', pai)
  w:getChildById('item'):setItemId(it.cid)
  w:getChildById('qtd'):setText((it.max > 1 or it.min ~= it.max) and textoQtd(it) or '')
  w:setTooltip(it.nome .. ': ' .. textoQtd(it) .. (it.min == it.max and '' or ' (sorteado)'))
  return w
end

local janelaPremios = nil
local LUGARES = {'1o lugar', '2o lugar', '3o lugar', '4o lugar'}

local function abrirPremios(d)
  if janelaPremios then janelaPremios:destroy() janelaPremios = nil end
  janelaPremios = g_ui.createWidget('DungeonPremiosJanela', rootWidget)
  janelaPremios:getChildById('titulo'):setText('Recompensas - ' .. d.name)
  local desc = (d.desc ~= '' and (d.desc .. '\n\n') or '') ..
    'O premio depende de quem mais eliminou pokemons na dungeon (ranking da equipe).'
  janelaPremios:getChildById('desc'):setText(desc)
  local lista = janelaPremios:getChildById('lista')
  local algum = false
  for i = 1, 4 do
    local l = (d.premios or {})[i]
    if l and #l > 0 then
      algum = true
      local linha = g_ui.createWidget('DungeonPremioLinha', lista)
      linha:getChildById('lugar'):setText(LUGARES[i])
      for _, it in ipairs(l) do iconePremio(linha:getChildById('itens'), it) end
    end
  end
  if not algum then
    local v = g_ui.createWidget('DungeonEmpty', lista)
    v:setText('Esta dungeon ainda nao tem recompensas configuradas.')
  end
  local fechar = function() if janelaPremios then janelaPremios:destroy() janelaPremios = nil end end
  janelaPremios:getChildById('fechar').onClick = fechar
  janelaPremios.onEscape = fechar
  janelaPremios:raise()
  janelaPremios:focus()
end

-- faixa no detalhe: premios do 1o lugar + botao "Ver todas"
local function mostrarFaixa(d, detail)
  local faixa = detail:getChildById('premiosFaixa')
  faixa:destroyChildren()
  local l = d and d.premios and d.premios[1]
  if not l or #l == 0 then faixa:hide() return end
  local r = g_ui.createWidget('DungeonPremioRotulo', faixa)
  r:setText('1o:')
  for i = 1, math.min(4, #l) do iconePremio(faixa, l[i]) end
  local b = g_ui.createWidget('DungeonBtnGold', faixa)
  b:setText('Ver todas')
  b:setWidth(70)
  b:setHeight(26)
  b:setMarginTop(5)
  b.onClick = function() abrirPremios(d) end
  faixa:show()
end

-- sala de espera: contagem local (o servidor manda os segundos quando muda)
local minhaSala = nil    -- {key, lider, fimEm, membros = {{nome, tem}}}
local salaEvento = nil

local function segundosSala()
  if not minhaSala or not minhaSala.fimEm then return nil end
  return math.max(0, math.ceil(minhaSala.fimEm - g_clock.seconds()))
end

local function desenharSala(d, detail, enter)
  local sala = detail:getChildById('sala')
  sala:show()
  detail:getChildById('premiosFaixa'):hide()
  detail:getChildById('art'):setImageSource('')
  sala:getChildById('salaTitulo'):setText('Sala de espera  ' .. #minhaSala.membros .. '/' .. d.max)
  local lista = sala:getChildById('salaLista')
  lista:destroyChildren()
  local eu = g_game.getLocalPlayer() and g_game.getLocalPlayer():getName() or ''
  local euPronto, faltam = false, {}
  for _, m in ipairs(minhaSala.membros) do
    local l = g_ui.createWidget('DungeonSalaMembro', lista)
    local lider = m.nome == minhaSala.lider
    local nome = m.nome .. (lider and ' (lider)' or '')
    if not m.tem then
      l:setText(nome .. '  - sem ticket')
      l:setColor('#ff6b6b')
    elseif m.pronto then
      l:setText('[OK]  ' .. nome .. '  - PRONTO')
      l:setColor('#5fd35f')
    else
      l:setText('[..]  ' .. nome .. '  - aguardando')
      l:setColor(lider and '#f2c400' or '#9fb2cc')
    end
    if m.nome == eu then euPronto = m.pronto end
    if not m.pronto then faltam[#faltam + 1] = m.nome end
  end
  local info = sala:getChildById('salaInfo')
  local seg = segundosSala()
  local leave = detail:getChildById('leaveButton')
  local ready = detail:getChildById('readyButton')
  leave:show()
  leave.onClick = function() send('SALASAIR|' .. d.key) end
  ready:show()
  ready:setText(euPronto and 'Nao pronto' or 'Pronto')
  ready.onClick = function() send('SALAPRONTO|' .. d.key) end
  if seg then
    info:setText('Indo para a dungeon em ' .. seg .. 's\nFique perto do terminal!')
    info:setColor('#5fd35f')
    enter:setText('Entrando...')
    enter:setEnabled(false)
    return
  end
  if d.busy then
    info:setText('A dungeon esta ocupada. Aguarde.')
    info:setColor('#ff6b6b')
  elseif #faltam > 0 then
    info:setText('Falta ficar pronto: ' .. table.concat(faltam, ', '))
    info:setColor('#9fb2cc')
  elseif d.lider then
    info:setText('Todos prontos! Clique em Iniciar.')
    info:setColor('#5fd35f')
  else
    info:setText('Todos prontos! Aguardando o lider.')
    info:setColor('#5fd35f')
  end
  if d.lider then
    enter:setText('Iniciar')
    enter:setEnabled(not d.busy and #faltam == 0)
    enter.onClick = function()
      confirmar('Iniciar dungeon', 'Iniciar a ' .. d.name .. ' com ' .. #minhaSala.membros .. ' jogador(es)?\n' ..
        'Em 15 segundos todos vao para a dungeon e cada um usa 1 ticket.', function() send('SALAINICIAR|' .. d.key) end)
    end
  else
    enter:setText('So o lider inicia')
    enter:setEnabled(false)
  end
end

local function showDetailOndas(d, detail, enter)
  local rooms, price = detail:getChildById('roomsInfo'), detail:getChildById('priceInfo')
  local rules = detail:getChildById('rules')
  rules:setText(d.waves .. ' ondas' .. (d.boss ~= '' and (' - boss ' .. d.boss) or '') .. ' - ate ' .. d.max)
  mostrarFaixa(d, detail)
  if not d.active then
    tag(rooms, 'breve', 'EM BREVE')
    price:setText('')
    enter:setEnabled(false)
    return
  end
  if d.busy then
    tag(rooms, 'ocupada', 'OCUPADA')
  elseif d.salaN > 0 then
    tag(rooms, 'sala', 'SALA DE ESPERA  ' .. d.salaN .. '/' .. d.max)
  else
    tag(rooms, 'livre', 'LIVRE')
  end
  price:setText('Entrada: 1 ticket  (voce tem ' .. d.have .. ')')
  price:setColor(d.have > 0 and '#ffffff' or '#ff8f8f')
  price:setTooltip(d.ticketName)
  if d.naSala and minhaSala and minhaSala.key == d.key then
    return desenharSala(d, detail, enter)
  end
  enter:setText('Entrar na sala')
  local cheia = d.salaN >= d.max
  enter:setEnabled(d.have > 0 and not cheia)
  if d.have <= 0 then
    enter:setTooltip('Voce precisa de 1 ' .. d.ticketName)
  elseif cheia then
    enter:setTooltip('A sala de espera esta cheia')
  end
  enter.onClick = function() send('ENTER|' .. d.key) end
end

local function showDetail(d)
  local detail = window:getChildById('detail')
  local enter = detail:getChildById('enterButton')
  detail:getChildById('ticketItem'):hide()
  detail:getChildById('sala'):hide()
  detail:getChildById('leaveButton'):hide()
  detail:getChildById('readyButton'):hide()
  detail:getChildById('premiosFaixa'):hide()
  detail:getChildById('priceInfo'):setTooltip('')
  enter:setTooltip('')
  enter:setText('Entrar')
  if not d then
    detail:getChildById('art'):setImageSource('')
    detail:getChildById('name'):setText('')
    tag(detail:getChildById('roomsInfo'), nil, aba == 0 and 'Escolha uma dungeon' or 'Nenhuma dungeon neste estagio')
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
    tag(rooms, d.free > 0 and 'livre' or 'ocupada', d.free > 0 and ('SALAS ' .. d.free .. '/' .. d.rooms) or 'LOTADA')
    tag(card:getChildById('price'), tokens >= d.price and 'preco' or 'falta', d.price .. ' TOKENS')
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
    if d.busy then
      tag(rooms, 'ocupada', 'OCUPADA')
    elseif d.salaN > 0 then
      tag(rooms, 'sala', (d.naSala and 'SUA SALA ' or 'SALA ') .. d.salaN .. '/' .. d.max)
    else
      tag(rooms, 'livre', 'LIVRE')
    end
    tag(card:getChildById('price'), d.have > 0 and 'preco' or 'falta', 'TICKET x1')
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
    tag(bottom, tokens > 0 and 'preco' or 'falta', 'Seus tokens:  ' .. tokens)
  else
    local have = ticketsDoEstagio(aba)
    tag(bottom, have > 0 and 'preco' or 'falta', 'Tickets do Estagio ' .. aba .. ':  ' .. have)
  end
  local lista = listaAtual()
  if #lista == 0 then
    local vazio = g_ui.createWidget('DungeonEmpty', listPanel)
    vazio:setText(aba == 0 and 'Nenhuma dungeon.' or ('Nenhuma dungeon no estagio ' .. aba .. ' ainda.'))
  end
  for _, d in ipairs(lista) do
    local card = g_ui.createWidget('DungeonCard', listPanel)
    if aba == 0 then cartaoLendario(card, d) else cartaoOndas(card, d) end
    local tip = d.name
    local l1 = d.premios and d.premios[1]
    if l1 and #l1 > 0 then
      local t = {}
      for _, it in ipairs(l1) do t[#t + 1] = textoQtd(it) .. 'x ' .. it.nome end
      tip = tip .. '\nRecompensa (1o lugar): ' .. table.concat(t, ', ')
    end
    card:setTooltip(tip)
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
    minhaSala = nil
    if salaEvento then removeEvent(salaEvento) salaEvento = nil end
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
      minhaSala = nil
    elseif f[1] == 'S' then
      -- S|chave|lider|segundos|Nome,tem;Nome,tem
      local seg = tonumber(f[4]) or -1
      minhaSala = {key = f[2], lider = f[3] or '', fimEm = seg >= 0 and (g_clock.seconds() + seg) or nil, membros = {}}
      for nome, tem, pronto in (f[5] or ''):gmatch('([^,;]+),(%d),?(%d?)') do
        minhaSala.membros[#minhaSala.membros + 1] = {nome = nome, tem = tem == '1', pronto = pronto == '1'}
      end
    elseif f[1] == 'W' and newOndas then
      -- W|chave|nome|estagio|ticketNome|ticketCid|tem|ocupada|max|ondas|boss|ativa|arte
      newOndas[#newOndas + 1] = {key = f[2], name = f[3], tier = tonumber(f[4]) or 1, ticketName = f[5] or 'ticket',
        ticketCid = tonumber(f[6]) or 0, have = tonumber(f[7]) or 0, busy = f[8] == '1', max = tonumber(f[9]) or 4,
        waves = tonumber(f[10]) or 1, boss = f[11] or '', active = f[12] ~= '0', art = (f[13] and f[13] ~= '') and f[13] or nil,
        salaN = tonumber(f[14]) or 0, naSala = f[15] == '1', lider = f[16] == '1',
        premios = lerPremios(f[18]), desc = f[19] or ''}
    end
  end
  if newRows then rows = newRows end
  if newOndas then ondas = newOndas end
  if newOndas and minhaSala then
    for _, d in ipairs(ondas) do
      if d.key == minhaSala.key and aba ~= d.tier then aba = d.tier selectedKey = d.key end
    end
    if aba ~= 0 then selectedKey = minhaSala.key end
  end
  if newRows or newOndas then render() end
  -- contagem da sala na tela
  if salaEvento then removeEvent(salaEvento) salaEvento = nil end
  if minhaSala and minhaSala.fimEm then
    salaEvento = cycleEvent(function()
      if not window or not window:isVisible() or not minhaSala or not minhaSala.fimEm then return end
      local d = find(minhaSala.key)
      if d and selectedKey == d.key then
        local info = window:getChildById('detail'):getChildById('sala'):getChildById('salaInfo')
        info:setText('Indo para a dungeon em ' .. segundosSala() .. 's\nFique perto do terminal!')
      end
    end, 250)
  end
end

function init()
  window = g_ui.displayUI('dungeon')
  window:hide()
  listPanel = window:getChildById('list')
  local tabs = window:getChildById('tabs')
  for i = 1, ESTAGIOS do
    local b = g_ui.createWidget('DungeonTab', tabs)
    b:setText('Estagio ' .. i)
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
  if salaEvento then removeEvent(salaEvento) salaEvento = nil end
  if janelaPremios then janelaPremios:destroy() janelaPremios = nil end
  if window then window:destroy() window = nil end
  abas = {}
end
