-- ============================================================
-- CODEX - EQUIPAMENTOS DO TREINADOR (opcode 148)
-- Servidor: data/lib/core/codexequip.lua
-- Janela estilo Ragnarok, o equipamento so aparece aqui (nao no boneco).
-- ============================================================
local OPCODE = 148
local HOTKEY = 'Ctrl+Shift+E'

local janela = nil
local botaoTopo = nil
local nomesSlot = {'Chapeu', 'Oculos', 'Mascara', 'Acessorio', 'Pokegear', 'Roupa', 'Luvas', 'Mochila', 'Calcado', 'Acessorio'}
local slots = {}          -- [n] = {id, cid, nome, refino, encaixes, gemas = {nomes}, gemCids = {}, bonus = {}}
local widgets = {}        -- [n] = widget do espaco
local sel = 1
local refino = {chance = {}, preco = {}, max = 10, pedraCid = 0, pedraNome = 'Pedra de Refino', pedras = 0, tirarGema = 0}
local modoLista = nil     -- 'pecas' | 'gemas'
local mudandoExibir = false
local vendo = nil         -- nome do jogador cujos equipamentos estou vendo (nil = os meus)
local slotsOutro = {}
local function dados() return vendo and slotsOutro or slots end

local function send(t)
  local p = g_game.getProtocolGame()
  if p then p:sendExtendedOpcode(OPCODE, t) end
end

local function split(txt, sep)
  local t = {}
  for parte in (tostring(txt or '') .. sep):gmatch('(.-)%' .. sep) do t[#t + 1] = parte end
  return t
end

local function fmt(n)
  local s = tostring(math.floor(tonumber(n) or 0))
  return (s:reverse():gsub('(%d%d%d)', '%1.'):reverse():gsub('^%.', ''))
end

local function w(id) return janela and janela:recursiveGetChildById(id) end

local function setItem(caixa, cid)
  local it = caixa and caixa:getChildById('item')
  if not it then return end
  cid = tonumber(cid) or 0
  if cid > 0 then it:setItemId(cid) it:show() else it:hide() end
end

local function avisar(txt, ok)
  local a = w('aviso')
  if not a then return end
  a:setText(txt or '')
  a:setColor(ok == true and '#72e6a0' or (ok == false and '#ff8f8f' or '#9fb3cf'))
end

function hide()
  if janela then janela:hide() end
end

function show()
  if not janela then return end
  vendo = nil
  janela:show() janela:raise() janela:focus()
  send('OPEN')
end

function toggle()
  if janela and janela:isVisible() then hide() else show() end
end

-- ---------------- desenho ----------------
local function nomeComRefino(s)
  if not s then return '' end
  return ((s.refino or 0) > 0 and ('+' .. s.refino .. ' ') or '') .. s.nome
end

local function atualizarSlots()
  for n, wd in pairs(widgets) do
    local s = dados()[n]
    wd:setOn(n == sel)
    setItem(wd:getChildById('caixa'), s and s.cid or 0)
    wd:getChildById('nome'):setText(s and nomeComRefino(s) or '')
    wd:getChildById('nome'):setColor(s and ((s.refino or 0) >= 7 and '#ff9f40' or ((s.refino or 0) > 0 and '#ffd84a' or '#e8f0ff')) or '#e8f0ff')
    wd:getChildById('tipo'):setText(nomesSlot[n] or '')
    wd:setTooltip(s and (nomeComRefino(s) .. '\n' .. table.concat(s.bonus, '\n')) or ('Espaco vazio: ' .. (nomesSlot[n] or '') .. '\nClique para equipar'))
  end
end

local function atualizarDetalhe()
  if not janela then return end
  local s = dados()[sel]
  local temPeca = s ~= nil
  w('detalhe'):setVisible(modoLista == nil)
  local meu = vendo == nil
  for _, id in ipairs({'bRefinar', 'bEncaixar', 'bTirarGema', 'bTrocar', 'bRemover', 'dRefino', 'exibir'}) do
    local x = w(id) if x then x:setVisible(meu) end
  end
  w('titulo'):setText(meu and 'Equipamentos' or ('Equipamentos de ' .. vendo))
  w('lista'):setVisible(modoLista ~= nil)
  setItem(w('dCaixa'), temPeca and s.cid or 0)
  w('dNome'):setText(temPeca and nomeComRefino(s) or ('Espaco vazio: ' .. (nomesSlot[sel] or '')))
  w('bTrocar'):setText(temPeca and 'Trocar' or 'Equipar')
  w('bRemover'):setEnabled(temPeca)
  if not temPeca then
    w('dSub'):setText(vendo and 'Nada equipado aqui.' or 'Clique em Equipar para ver as pecas da sua mochila que servem aqui.')
    w('dGemas'):setText('')
    w('dBonus'):setText('')
    w('dRefino'):setText('')
    setItem(w('g1'), 0) setItem(w('g2'), 0)
    w('g1'):setVisible(false) w('g2'):setVisible(false)
    w('bRefinar'):setEnabled(false) w('bEncaixar'):setEnabled(false) w('bTirarGema'):setEnabled(false)
    return
  end
  w('dSub'):setText(nomesSlot[sel] .. ' | Refino +' .. (s.refino or 0) .. '/' .. refino.max ..
    ' | ' .. (s.encaixes > 0 and (s.encaixes .. (s.encaixes == 1 and ' encaixe' or ' encaixes')) or 'sem encaixe'))
  w('g1'):setVisible(s.encaixes >= 1) w('g2'):setVisible(s.encaixes >= 2)
  setItem(w('g1'), s.gemCids[1] or 0) setItem(w('g2'), s.gemCids[2] or 0)
  w('dGemas'):setText('Encaixes: ' .. #s.gemas .. '/' .. s.encaixes)
  w('g1'):setTooltip(s.gemas[1] or 'Encaixe vazio')
  w('g2'):setTooltip(s.gemas[2] or 'Encaixe vazio')
  w('dBonus'):setText(#s.bonus > 0 and table.concat(s.bonus, '\n') or 'Sem bonus')
  local prox = (s.refino or 0) + 1
  if prox > refino.max then
    w('dRefino'):setText('Refino maximo alcancado.')
    w('bRefinar'):setEnabled(false)
  else
    w('dRefino'):setText('Refino para +' .. prox .. ': ' .. (refino.chance[prox] or 0) .. '% de chance\n' ..
      'Custo: ' .. fmt(refino.preco[prox] or 0) .. ' + 1 ' .. refino.pedraNome .. ' (voce tem ' .. refino.pedras .. ')')
    w('bRefinar'):setEnabled(true)
  end
  w('bEncaixar'):setEnabled(#s.gemas < s.encaixes)
  w('bTirarGema'):setEnabled(#s.gemas > 0 and refino.tirarGema > 0)
  w('bTirarGema'):setTooltip(refino.tirarGema > 0 and ('A ultima gema volta para a mochila. Custa ' .. fmt(refino.tirarGema) .. '.') or 'As gemas nao podem ser retiradas.')
end

local function selecionar(n)
  sel = n
  modoLista = nil
  atualizarSlots()
  atualizarDetalhe()
  if not dados()[n] and not vendo then
    modoLista = 'pecas'
    w('lTitulo'):setText('Pecas para: ' .. (nomesSlot[n] or ''))
    w('lItens'):destroyChildren()
    atualizarDetalhe()
    send('CAND|' .. n)
  end
end

local function mostrarLista(titulo, entradas, aoClicar, vazio)
  local box = w('lItens')
  box:destroyChildren()
  w('lTitulo'):setText(titulo)
  if #entradas == 0 then
    local l = g_ui.createWidget('Label', box)
    l:setText(vazio)
    l:setColor('#9fb3cf')
    l:setFont('verdana-11px-antialised')
    l:setTextWrap(true)
    l:setHeight(40)
    return
  end
  for _, e in ipairs(entradas) do
    local linha = g_ui.createWidget('EqLinha', box)
    setItem(linha:getChildById('caixa'), e.cid)
    linha:getChildById('nome'):setText(e.nome)
    linha:getChildById('bonus'):setText(e.bonus)
    linha:setTooltip(e.nome .. '\n' .. e.bonus:gsub(', ', '\n'))
    linha.onClick = function() aoClicar(e) end
  end
end

-- ---------------- mensagens do servidor ----------------
local function onOpcode(protocol, opcode, buffer)
  local p = split(buffer, '|')
  local cmd = p[1]
  if cmd == 'L' then
    local n = split(p[2], ';')
    for i = 1, #n do if n[i] ~= '' then nomesSlot[i] = n[i] end end
  elseif cmd == 'R' then
    refino.chance = {} refino.preco = {}
    for _, v in ipairs(split(p[2], ',')) do refino.chance[#refino.chance + 1] = tonumber(v) or 0 end
    for _, v in ipairs(split(p[3], ',')) do refino.preco[#refino.preco + 1] = tonumber(v) or 0 end
    refino.max = tonumber(p[4]) or 10
    refino.pedraCid = tonumber(p[5]) or 0
    refino.pedraNome = p[6] or 'Pedra de Refino'
    refino.pedras = tonumber(p[7]) or 0
    refino.tirarGema = tonumber(p[8]) or 0
  elseif cmd == 'V' then
    local cb = w('exibir')
    if cb then mudandoExibir = true cb:setChecked(p[2] == '1') mudandoExibir = false end
  elseif cmd == 'P' then
    refino.pedras = tonumber(p[2]) or 0
  elseif cmd == 'W' then
    vendo = p[2]
    slotsOutro = {}
    modoLista = nil
    sel = 1
  elseif cmd == 'S' or cmd == 'XS' then
    local alvoSlots = {}
    if cmd == 'S' then slots = alvoSlots else slotsOutro = alvoSlots end
    for i = 2, #p do
      local c = split(p[i], '~')
      local n = tonumber(c[1])
      if n and c[2] and c[2] ~= '' then
        local gn, gc = {}, {}
        for _, g in ipairs(split(c[7], ',')) do if g ~= '' then gn[#gn + 1] = g end end
        for _, g in ipairs(split(c[8], ',')) do if g ~= '' then gc[#gc + 1] = tonumber(g) end end
        local bonus = {}
        for _, b in ipairs(split(c[9], ';')) do if b ~= '' then bonus[#bonus + 1] = b end end
        alvoSlots[n] = {id = tonumber(c[2]), cid = tonumber(c[3]), nome = c[4], refino = tonumber(c[5]) or 0,
          encaixes = tonumber(c[6]) or 0, gemas = gn, gemCids = gc, bonus = bonus}
      end
    end
    if modoLista == 'gemas' then modoLista = nil end
    if modoLista == 'pecas' and dados()[sel] then modoLista = nil end
    if cmd == 'S' and vendo then return end
    atualizarSlots()
    atualizarDetalhe()
  elseif cmd == 'T' or cmd == 'XT' then
    if (cmd == 'T') == (vendo ~= nil) then return end
    local linhas = {}
    for _, b in ipairs(split(p[2], ';')) do if b ~= '' then linhas[#linhas + 1] = b end end
    w('tTexto'):setText(#linhas > 0 and table.concat(linhas, '\n') or 'Nenhum equipamento com bonus.')
    local sets = {}
    for _, b in ipairs(split(p[3], ';')) do if b ~= '' then sets[#sets + 1] = b end end
    w('tSets'):setText(table.concat(sets, '  |  '))
  elseif cmd == 'C' then
    local slot = tonumber(p[2])
    if slot ~= sel then return end
    local entradas = {}
    for i = 3, #p do
      local c = split(p[i], '~')
      if c[1] and c[1] ~= '' then
        local r = tonumber(c[4]) or 0
        entradas[#entradas + 1] = {chave = c[1] .. '#' .. r .. '#' .. (c[5] or ''), cid = tonumber(c[2]),
          nome = (r > 0 and ('+' .. r .. ' ') or '') .. c[3], bonus = (c[6] or ''):gsub(';', ', ')}
      end
    end
    modoLista = 'pecas'
    atualizarDetalhe()
    mostrarLista('Pecas para: ' .. (nomesSlot[slot] or ''), entradas, function(e)
      send('EQUIP|' .. slot .. '|' .. e.chave)
    end, 'Voce nao tem nenhuma peca de ' .. (nomesSlot[slot] or '') .. ' na mochila.')
  elseif cmd == 'G' then
    local slot = tonumber(p[2])
    local entradas = {}
    for i = 3, #p do
      local c = split(p[i], '~')
      if c[1] and c[1] ~= '' then
        entradas[#entradas + 1] = {id = c[1], cid = tonumber(c[2]), nome = c[3], bonus = (c[4] or ''):gsub(';', ', ')}
      end
    end
    modoLista = 'gemas'
    atualizarDetalhe()
    mostrarLista('Escolha a gema ou carta', entradas, function(e)
      send('SOCKET|' .. slot .. '|' .. e.id)
    end, 'Voce nao tem gemas nem cartas na mochila.')
  elseif cmd == 'M' then
    avisar(p[3], p[2] == '1')
  elseif cmd == 'OPEN' then
    if janela and not janela:isVisible() then janela:show() janela:raise() end
  end
end

-- ---------------- montar ----------------
local function montar()
  janela = g_ui.displayUI('codexequip')
  janela:hide()
  local esq, dir = janela:recursiveGetChildById('colEsq'), janela:recursiveGetChildById('colDir')
  for n = 1, 10 do
    local wd = g_ui.createWidget(n <= 5 and 'EqSlotE' or 'EqSlotD', n <= 5 and esq or dir)
    wd.onClick = function() selecionar(n) end
    widgets[n] = wd
  end
  w('fechar').onClick = hide
  w('g1'):setPhantom(false) w('g2'):setPhantom(false)   -- para mostrar o nome da gema/carta
  janela.onEscape = hide
  w('bRefinar').onClick = function() send('REFINE|' .. sel) end
  w('bEncaixar').onClick = function()
    modoLista = 'gemas'
    w('lItens'):destroyChildren()
    w('lTitulo'):setText('Escolha a gema ou carta')
    atualizarDetalhe()
    send('GEMS|' .. sel)
  end
  w('bTirarGema').onClick = function() send('UNSOCKET|' .. sel) end
  w('bRemover').onClick = function() send('UNEQUIP|' .. sel) end
  w('bTrocar').onClick = function()
    modoLista = 'pecas'
    w('lItens'):destroyChildren()
    w('lTitulo'):setText('Pecas para: ' .. (nomesSlot[sel] or ''))
    atualizarDetalhe()
    send('CAND|' .. sel)
  end
  w('bVoltar').onClick = function() modoLista = nil atualizarDetalhe() end
  w('exibir').onCheckChange = function(_, marcado)
    if not mudandoExibir then send('SHOW|' .. (marcado and '1' or '0')) end
  end
  atualizarSlots()
  atualizarDetalhe()
end

local function onGameEnd()
  hide()
  slots = {}
  vendo = nil
  slotsOutro = {}
end

function init()
  montar()
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  local tm = modules.client_topmenu
  if tm and tm.addRightGameButton then
    botaoTopo = tm.addRightGameButton('codexEquipButton', 'Equipamentos (' .. HOTKEY .. ')', '/images/topbuttons/codex/equipamentos', toggle)
  end
  g_keyboard.bindKeyDown(HOTKEY, toggle)
  connect(g_game, {onGameEnd = onGameEnd})
  -- menu do botao direito no personagem: "Ver Equipamentos"
  local gi = modules.game_interface
  if gi and gi.addMenuHook then
    gi.addMenuHook('codexequip', 'Ver Equipamentos', function(_, _, _, criatura)
      if not criatura then return end
      if criatura:isLocalPlayer() then show() return end
      send('VIEW|' .. criatura:getId())
    end, function(_, _, _, criatura)
      return criatura ~= nil and criatura:isPlayer()
    end)
  end
end

function terminate()
  disconnect(g_game, {onGameEnd = onGameEnd})
  g_keyboard.unbindKeyDown(HOTKEY)
  local gi = modules.game_interface
  if gi and gi.removeMenuHook then pcall(gi.removeMenuHook, 'codexequip') end
  pcall(function() ProtocolGame.unregisterExtendedOpcode(OPCODE) end)
  if botaoTopo then botaoTopo:destroy() botaoTopo = nil end
  if janela then janela:destroy() janela = nil end
  widgets = {}
end
