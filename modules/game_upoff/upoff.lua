-- ============================================================
-- CODEX - MAQUINA DE TREINO (UP off) - opcode 140
-- Duas abas: TREINO (exp, 3 slots de Pokemon) e CACA (3 slots de alvo + 3 slots de Pokemon).
-- Cada slot mostra o sprite; clicar no slot abre a lista para escolher ou trocar.
-- Servidor (data/lib/core/codexupoff.lua) manda:
--   J|abrir|treinoRest|treinoLim|premium|bonus|prazo|maxPokes|treinoMask|cacaRest|cacaLim|cacaMask|alvos(,)|nomes(,)|versaoAlvos|div|lista|maxAlvos
--     lista = slot:nome:lv:max:ganhoSozinho:novoLvSozinho:tipos(,);...
--   C|parte|total|versao|cod:nome:nMin:nMax:tipos;...       (lista de alvos)
--   P|chave|okGeral|seg|abatesTotal|exp|cod~ok~pct~forca~precisa~porHora~abates~nome/atk/def,..~item/pct,..;...  (previsao)
--   R|texto do resultado
-- Cliente manda: TREINAR|slots  CACAR|slots|alvos  CANCELAR|treino/caca  ALVOS  PREVER|slots|alvos
-- ============================================================
local OPCODE = 140
local SLOTS = 3
local janela = nil
local dados = nil
local evento = nil
local eventoPrever = nil
local prazoFim = 0
local aba = 'treino'
local sel = {treino = {}, caca = {}}   -- [aba][posicao 1..3] = slot da equipe
local alvosPos = {}                    -- [posicao 1..3] = codigo do alvo
local alvos = {lista = {}, porCod = {}, versao = -1, partes = {}, pedido = false}
local previsao = nil
local pedidoEquipe = ''
local seletor = nil                    -- {tipo = 'alvo'/'equipe', pos = n}

local NOMES_TIPO = {
  normal = 'Normal', fire = 'Fogo', water = 'Agua', grass = 'Planta', electric = 'Eletrico', ice = 'Gelo',
  fighting = 'Lutador', poison = 'Veneno', ground = 'Terra', flying = 'Voador', psychic = 'Psiquico',
  bug = 'Inseto', rock = 'Pedra', ghost = 'Fantasma', dragon = 'Dragao', dark = 'Sombrio', steel = 'Aco',
  fairy = 'Fada', crystal = 'Cristal'
}
local function nomeTipo(t) return NOMES_TIPO[t] or (t:sub(1, 1):upper() .. t:sub(2)) end
local function nomesTipos(lista)
  local t = {}
  for _, v in ipairs(lista or {}) do t[#t + 1] = nomeTipo(v) end
  return table.concat(t, '/')
end

local function fmt(n)
  local s = tostring(math.floor(tonumber(n) or 0))
  local r = s:reverse():gsub('(%d%d%d)', '%1.'):reverse()
  return (r:gsub('^%.', ''))
end

local function horas(seg)
  seg = math.max(0, math.floor(tonumber(seg) or 0))
  local h, m = math.floor(seg / 3600), math.floor(seg % 3600 / 60)
  if h > 0 then return h .. 'h' .. (m > 0 and string.format('%02d', m) or '') end
  return m .. ' min'
end

local function mult(v)
  v = math.floor((tonumber(v) or 1) * 100 + 0.5) / 100
  return 'x' .. string.format('%g', v)
end

local function split(txt, sep)
  local t = {}
  for v in (tostring(txt or '') .. sep):gmatch('(.-)' .. sep) do if v ~= '' then t[#t + 1] = v end end
  return t
end

local function send(texto)
  local protocol = g_game.getProtocolGame()
  if protocol then protocol:sendExtendedOpcode(OPCODE, texto) end
end

local function temBit(mask, slot) return math.floor((tonumber(mask) or 0) / (2 ^ (slot - 1))) % 2 == 1 end
local function sprite(nome) return '/modules/game_pokemonbar/bar_icon/' .. tostring(nome or ''):lower() .. '.png' end

local function travado() return dados and dados.prazo > 0 end
local function abaArmada(a)
  if not dados then return false end
  if a == 'treino' then return dados.tMask > 0 end
  return dados.cMask > 0
end
local function outraAba(a) return a == 'treino' and 'caca' or 'treino' end

local function pokePorSlot(slot)
  if not dados then return nil end
  for _, p in ipairs(dados.pokes) do if p.slot == slot then return p end end
  return nil
end

-- lista compacta dos escolhidos (na ordem dos slots)
local function escolhidos(a)
  local lista = {}
  for pos = 1, SLOTS do
    local p = sel[a][pos] and pokePorSlot(sel[a][pos])
    if p then lista[#lista + 1] = p end
  end
  return lista
end

local function posDoSlot(a, slot)
  for pos = 1, SLOTS do if sel[a][pos] == slot then return pos end end
  return nil
end

local function slotsTxt(a)
  local s = {}
  for _, p in ipairs(escolhidos(a)) do s[#s + 1] = p.slot end
  return table.concat(s, ',')
end

local function alvosLista()
  local lista = {}
  for pos = 1, SLOTS do
    local a = alvosPos[pos] and alvos.porCod[alvosPos[pos]]
    if a then lista[#lista + 1] = a end
  end
  return lista
end

local function chaveAlvos()
  local c = {}
  for _, a in ipairs(alvosLista()) do c[#c + 1] = a.cod end
  return table.concat(c, ',')
end

local function previsaoValida()
  return previsao and previsao.chave == chaveAlvos() and previsao.equipe == slotsTxt('caca') and #alvosLista() > 0
end

function hide()
  if janela then janela:hide() end
  if evento then removeEvent(evento) evento = nil end
end

function cancelar()
  send('CANCELAR|' .. aba)
end

function comecar()
  if aba == 'treino' then
    if #escolhidos('treino') == 0 then return end
    send('TREINAR|' .. slotsTxt('treino'))
  else
    if #escolhidos('caca') == 0 or #alvosLista() == 0 then return end
    send('CACAR|' .. slotsTxt('caca') .. '|' .. chaveAlvos())
  end
end

-- pede a previsao da caca (com um pequeno atraso para nao mandar a cada clique)
local function pedirPrevisao()
  if eventoPrever then removeEvent(eventoPrever) eventoPrever = nil end
  if #alvosLista() == 0 or #escolhidos('caca') == 0 then return end
  eventoPrever = scheduleEvent(function()
    eventoPrever = nil
    pedidoEquipe = slotsTxt('caca')
    send('PREVER|' .. pedidoEquipe .. '|' .. chaveAlvos())
  end, 250)
end

local render

-- ---------------- seletor (lista para escolher/trocar o slot) ----------------
function fecharSeletor()
  seletor = nil
  if janela then janela:getChildById('seletor'):setVisible(false) end
end

local function escolher(valor)
  if not seletor then return end
  if seletor.tipo == 'alvo' then
    for pos = 1, SLOTS do if alvosPos[pos] == valor then alvosPos[pos] = nil end end
    alvosPos[seletor.pos] = valor
  else
    local a = aba
    local antigo = posDoSlot(a, valor)
    if antigo then sel[a][antigo] = sel[a][seletor.pos] end -- troca de lugar
    sel[a][seletor.pos] = valor
  end
  previsao = nil
  fecharSeletor()
  if aba == 'caca' then pedirPrevisao() end
  render()
end

function filtrarSeletor()
  if not janela or not seletor then return end
  local s = janela:getChildById('seletor')
  local grade = s:getChildById('grade')
  local busca = s:getChildById('busca'):getText():lower()
  grade:destroyChildren()
  if seletor.tipo == 'alvo' then
    local n = 0
    for _, a in ipairs(alvos.lista) do
      if busca == '' or a.nome:lower():find(busca, 1, true) then
        n = n + 1
        if n > 120 then break end
        local w = g_ui.createWidget('UpOffOpcao', grade)
        w:getChildById('poke'):setImageSource(sprite(a.nome))
        w:getChildById('nome'):setText(a.nome)
        w:getChildById('sub'):setText('Lv ' .. a.nMin .. '-' .. a.nMax)
        w:setTooltip(a.nome .. ' (Lv ' .. a.nMin .. '-' .. a.nMax .. ', ' .. nomesTipos(a.tipos) .. ')')
        w:setOn(alvosPos[seletor.pos] == a.cod)
        w.onClick = function() escolher(a.cod) end
      end
    end
    if #alvos.lista == 0 then
      local w = g_ui.createWidget('UpOffOpcao', grade)
      w:getChildById('nome'):setText(alvos.pedido and 'Carregando...' or 'Sem alvos')
    end
  else
    for _, p in ipairs(dados.pokes) do
      if busca == '' or p.nome:lower():find(busca, 1, true) then
        local w = g_ui.createWidget('UpOffOpcao', grade)
        w:getChildById('poke'):setImageSource(sprite(p.nome))
        w:getChildById('nome'):setText(p.nome)
        local naOutra = posDoSlot(outraAba(aba), p.slot)
        local maximo = p.lv >= p.max
        local sub = 'Lv ' .. p.lv
        local pode = true
        if naOutra then
          sub = 'na aba ' .. (aba == 'treino' and 'Caca' or 'Treino')
          pode = false
        elseif aba == 'treino' and maximo then
          sub = 'Lv maximo'
          pode = false
        end
        w:getChildById('sub'):setText(sub)
        w:setTooltip(p.nome .. ' (Lv ' .. p.lv .. ', ' .. nomesTipos(p.tipos) .. ')')
        w:setOn(sel[aba][seletor.pos] == p.slot)
        w:setEnabled(pode)
        if pode then w.onClick = function() escolher(p.slot) end end
      end
    end
  end
end

local function abrirSeletor(tipo, pos)
  if abaArmada(aba) then return end
  seletor = {tipo = tipo, pos = pos}
  local s = janela:getChildById('seletor')
  s:getChildById('seletorTitulo'):setText(tipo == 'alvo' and ('Escolha o alvo ' .. pos .. ' (Pokemon selvagem para cacar)')
    or ('Escolha o Pokemon ' .. pos .. ' da ' .. (aba == 'treino' and 'equipe de treino' or 'equipe de caca')))
  s:getChildById('busca'):setText('')
  s:setVisible(true)
  s:raise()
  if tipo == 'alvo' and dados and alvos.versao ~= dados.versaoAlvos and not alvos.pedido then
    alvos.pedido = true
    alvos.partes = {}
    send('ALVOS')
  end
  filtrarSeletor()
end

-- ---------------- textos ----------------
local function atualizarPrazo()
  if not janela or not dados or not travado() then return end
  local t = janela:recursiveGetChildById('aguardandoTexto')
  local resta = math.max(0, prazoFim - g_clock.seconds())
  local partes = {}
  if dados.tMask > 0 then
    local n = {}
    for _, p in ipairs(escolhidos('treino')) do n[#n + 1] = p.nome end
    partes[#partes + 1] = 'Treino: ' .. table.concat(n, ', ')
  end
  if dados.cMask > 0 then
    local n = {}
    for _, p in ipairs(escolhidos('caca')) do n[#n + 1] = p.nome end
    partes[#partes + 1] = 'Caca (' .. (dados.alvoNome ~= '' and dados.alvoNome or '?') .. '): ' .. table.concat(n, ', ')
  end
  if resta <= 0 then
    t:setText('O prazo acabou. Escolha de novo.')
  else
    t:setText(table.concat(partes, '\n') .. '\nDeslogue aqui em ' .. string.format('%d:%02d', math.floor(resta / 60), resta % 60) .. '.')
  end
end

local function textoInfo()
  local w = janela:recursiveGetChildById('previsao')
  if aba == 'treino' then
    local lista = escolhidos('treino')
    w:setColor('#c8d6ee')
    if #lista == 0 then
      w:setText('Clique nos slots para escolher ate ' .. dados.maxPokes .. ' Pokemon.\n\nEles dividem a exp do tempo offline (1 = 100%, 2 = 60% cada, 3 = 45% cada). ' ..
        'Deslogue a ate 2 sqm da maquina em ate 5 minutos.\nPokemon no level maximo vai para a aba Caca.')
      return
    end
    local parte = dados.div[math.min(#lista, #dados.div)] or 1
    local linhas = {'Em ' .. horas(dados.restante) .. ' de treino' .. (#lista > 1 and (' (exp dividida entre ' .. #lista .. ')') or '') .. ':'}
    for _, p in ipairs(lista) do
      local txt = p.nome .. ': +' .. fmt(p.ganho * parte) .. ' exp'
      if #lista == 1 and p.novo > p.lv then txt = txt .. '  (Lv ' .. p.lv .. ' -> ' .. p.novo .. ')' end
      linhas[#linhas + 1] = txt
    end
    w:setText(table.concat(linhas, '\n'))
    return
  end
  local lista = alvosLista()
  if #lista == 0 then
    w:setColor('#9fb3cf')
    w:setText('Clique nos slots de cima para escolher ate ' .. dados.maxAlvos .. ' Pokemon selvagens e, embaixo, a sua equipe (ate ' ..
      dados.maxPokes .. ').\n\nO loot vem do alvo, como se estivessem cacando online. A forca da equipe (level e vantagem de tipo) ' ..
      'precisa chegar a 100% de cada alvo.')
    return
  end
  if #escolhidos('caca') == 0 then
    w:setColor('#c8d6ee')
    w:setText('Agora escolha a sua equipe nos slots de baixo.')
    return
  end
  if not previsaoValida() then
    w:setColor('#c8d6ee')
    w:setText('Calculando...')
    return
  end
  local p = previsao
  local linhas = {}
  for _, al in ipairs(p.alvos) do
    local a = alvos.porCod[al.cod]
    local l = {}
    for i, it in ipairs(al.loot) do
      if i > 4 then break end
      l[#l + 1] = it.nome .. ' ' .. it.pct .. '%'
    end
    linhas[#linhas + 1] = (a and a.nome or '?') .. ': ' .. (#l > 0 and table.concat(l, ', ') or 'sem loot')
  end
  if p.ok then
    linhas[#linhas + 1] = '\n' .. horas(p.seg) .. ': ~' .. p.abates .. ' abates no total, ~' .. fmt(p.exp) .. ' exp por Pokemon.'
    w:setColor('#c8d6ee')
  else
    linhas[#linhas + 1] = '\nEquipe fraca para algum alvo (precisa de 100%). Troque o alvo ou use Pokemon com vantagem de tipo.'
    w:setColor('#ffb3ab')
  end
  w:setText(table.concat(linhas, '\n'))
end

-- ---------------- slots ----------------
local function prepararSlot(w, cheio, podeMexer, onAbrir, onRemover)
  w:getChildById('vazio'):setVisible(not cheio)
  for _, id in ipairs({'retrato', 'poke', 'nome', 'linha1', 'linha2', 'linha3'}) do w:getChildById(id):setVisible(cheio) end
  local rem = w:getChildById('remover')
  rem:setVisible(cheio and podeMexer)
  rem.onClick = onRemover
  w.onClick = podeMexer and onAbrir or nil
  w:setOn(false)
end

local function renderSlots()
  local armada = abaArmada(aba)
  local det = {}
  if aba == 'caca' and previsaoValida() then
    for _, al in ipairs(previsao.alvos) do
      for _, d in ipairs(al.detalhe) do
        det[d.nome] = det[d.nome] or {}
        table.insert(det[d.nome], {cod = al.cod, atk = d.atk, def = d.def})
      end
    end
  end
  -- alvos
  local linhaA = janela:getChildById('slotsAlvos')
  linhaA:destroyChildren()
  if aba == 'caca' then
    for pos = 1, SLOTS do
      local w = g_ui.createWidget('UpOffSlot', linhaA)
      local a = alvosPos[pos] and alvos.porCod[alvosPos[pos]]
      prepararSlot(w, a ~= nil, not armada, function() abrirSeletor('alvo', pos) end,
        function() alvosPos[pos] = nil previsao = nil pedirPrevisao() render() end)
      w:getChildById('vazio'):setText(armada and '-' or '+ Escolher alvo')
      if a then
        w:getChildById('poke'):setImageSource(sprite(a.nome))
        w:getChildById('nome'):setText(a.nome)
        w:getChildById('linha1'):setText('Lv ' .. a.nMin .. '-' .. a.nMax)
        w:getChildById('linha2'):setText(nomesTipos(a.tipos))
        local l3 = w:getChildById('linha3')
        l3:setText('')
        if previsaoValida() then
          for _, al in ipairs(previsao.alvos) do
            if al.cod == a.cod then
              l3:setText('Forca ' .. al.pct .. '%' .. (al.ok and ('  ~' .. al.abates .. ' abates') or '  FRACA'))
              l3:setColor(al.ok and '#9fe0a0' or '#ff8a80')
            end
          end
        end
        w:setTooltip(a.nome .. ' (Lv ' .. a.nMin .. '-' .. a.nMax .. ', ' .. nomesTipos(a.tipos) .. ')' .. (armada and '' or '\nClique para trocar.'))
      elseif alvosPos[pos] then
        w:getChildById('vazio'):setText('Carregando...')
      end
    end
  end
  -- equipe
  local linhaE = janela:getChildById('slotsEquipe')
  linhaE:destroyChildren()
  local lista = escolhidos(aba)
  local parte = dados.div[math.max(1, math.min(#lista, #dados.div))] or 1
  for pos = 1, SLOTS do
    local w = g_ui.createWidget('UpOffSlot', linhaE)
    local p = sel[aba][pos] and pokePorSlot(sel[aba][pos])
    prepararSlot(w, p ~= nil, not armada, function() abrirSeletor('equipe', pos) end,
      function() sel[aba][pos] = nil previsao = nil if aba == 'caca' then pedirPrevisao() end render() end)
    w:getChildById('vazio'):setText(armada and '-' or '+ Escolher Pokemon')
    if p then
      w:getChildById('poke'):setImageSource(sprite(p.nome))
      w:getChildById('nome'):setText(p.nome)
      w:getChildById('linha1'):setText('Lv ' .. p.lv)
      w:getChildById('linha2'):setText(nomesTipos(p.tipos))
      local l3 = w:getChildById('linha3')
      l3:setColor('#c8d6ee')
      local dica = p.nome .. ' (Lv ' .. p.lv .. ')'
      if aba == 'treino' then
        l3:setText('+' .. fmt(p.ganho * parte) .. ' exp')
      else
        local d = det[p.nome]
        if d then
          local t, tt = {}, {}
          for _, x in ipairs(d) do
            t[#t + 1] = mult(x.atk)
            local a = alvos.porCod[x.cod]
            tt[#tt + 1] = (a and a.nome or '?') .. ': causa ' .. mult(x.atk) .. ' de dano, recebe ' .. mult(x.def)
          end
          l3:setText('Dano ' .. table.concat(t, ' '))
          dica = dica .. '\n' .. table.concat(tt, '\n')
        else
          l3:setText(p.lv >= p.max and 'Lv maximo: so loot' or '')
        end
      end
      w:setTooltip(dica .. (armada and '' or '\nClique para trocar.'))
    end
  end
end

local function renderRodape()
  local rodape = janela:getChildById('rodape')
  local armada = abaArmada(aba)
  local lista = escolhidos(aba)
  local combo = rodape:getChildById('combo')
  local bt = rodape:getChildById('comecar')
  combo:setColor('#9fb3cf')
  if aba == 'treino' then
    combo:setText('Pokemon: ' .. #lista .. ' de ' .. dados.maxPokes .. '. A exp do tempo offline e dividida entre eles.')
    bt:setText('Treinar')
    bt:setEnabled(not armada and #lista > 0 and dados.restante >= 600)
  else
    local nomes = {}
    for _, a in ipairs(alvosLista()) do nomes[#nomes + 1] = a.nome end
    if #nomes == 0 then
      combo:setText('Escolha ate ' .. dados.maxAlvos .. ' alvos e ate ' .. dados.maxPokes .. ' Pokemon.')
    elseif previsaoValida() and #lista > 0 then
      combo:setColor(previsao.ok and '#ffd84a' or '#ff8a80')
      combo:setText(table.concat(nomes, ', ') .. (previsao.ok and (': ~' .. previsao.abates .. ' abates') or ': equipe fraca'))
    else
      combo:setText('Alvos: ' .. table.concat(nomes, ', ') .. '. Pokemon: ' .. #lista .. ' de ' .. dados.maxPokes .. '.')
    end
    bt:setText('Cacar')
    bt:setEnabled(not armada and #lista > 0 and #nomes > 0 and previsaoValida() and previsao.ok and dados.cacaRestante >= 600)
  end
  rodape:setVisible(not armada)
  rodape:setHeight(armada and 0 or 62)
  rodape:setMarginBottom(armada and 6 or 14)
  local trav = travado()
  local ag = janela:getChildById('aguardando')
  ag:setVisible(trav)
  ag:setHeight(trav and 66 or 0)
  ag:setMarginTop(trav and 8 or 0)
  local canc = ag:getChildById('cancelar')
  canc:setText(armada and ('Cancelar ' .. (aba == 'treino' and 'treino' or 'caca')) or 'Cancelar')
  canc:setEnabled(armada)
  atualizarPrazo()
end

local function renderCabecalho()
  local treino = aba == 'treino'
  local rest = treino and dados.restante or dados.cacaRestante
  local lim = treino and dados.limite or dados.cacaLimite
  janela:recursiveGetChildById('tempo'):setText((treino and 'Treino hoje: ' or 'Caca hoje: ') .. horas(rest) .. ' de ' .. horas(lim))
  janela:recursiveGetChildById('premium'):setText((treino and ('Caca hoje: ' .. horas(dados.cacaRestante)) or ('Treino hoje: ' .. horas(dados.restante))) ..
    '   -   ' .. (dados.premium and ('Premium: +' .. dados.bonus .. '% exp') or ('Premium ganha +' .. dados.bonus .. '% exp')))
  local barra = janela:recursiveGetChildById('barra')
  barra:setPercent(lim > 0 and math.floor(rest * 100 / lim) or 0)
  barra:setText(horas(rest))
  janela:getChildById('abaTreino'):setOn(treino)
  janela:getChildById('abaCaca'):setOn(not treino)
  local tA, sA = janela:getChildById('tituloAlvos'), janela:getChildById('slotsAlvos')
  tA:setVisible(not treino)
  sA:setVisible(not treino)
  tA:setHeight(treino and 0 or 14)
  sA:setHeight(treino and 0 or 86)
  tA:setMarginTop(treino and 0 or 10)
  sA:setMarginTop(treino and 0 or 5)
  janela:getChildById('tituloEquipe'):setText(treino and 'Pokemon no treino (exp dividida)' or 'Sua equipe de caca')
end

render = function()
  if not janela or not dados then return end
  renderCabecalho()
  renderSlots()
  textoInfo()
  renderRodape()
end

function mudarAba(a)
  if a ~= 'treino' and a ~= 'caca' then return end
  aba = a
  fecharSeletor()
  if aba == 'caca' and dados and alvos.versao ~= dados.versaoAlvos and not alvos.pedido then
    alvos.pedido = true
    alvos.partes = {}
    send('ALVOS')
  end
  render()
  if aba == 'caca' then pedirPrevisao() end
end

-- ---------------- opcode ----------------
local function modoResultado(sim)
  janela:getChildById('resultado'):setVisible(sim)
  janela:getChildById('resultado'):setMarginTop(sim and 10 or 0)
  for _, id in ipairs({'resumo', 'abaTreino', 'abaCaca', 'tituloAlvos', 'slotsAlvos', 'tituloEquipe', 'slotsEquipe', 'infoPainel', 'rodape'}) do
    janela:getChildById(id):setVisible(not sim)
  end
  if sim then
    janela:getChildById('aguardando'):setVisible(false)
    fecharSeletor()
  else
    janela:getChildById('resultado'):setHeight(0)
    janela:setHeight(640)
  end
end

local function onOpcode(protocol, opcode, buffer)
  local f = {}
  for campo in (tostring(buffer or '') .. '|'):gmatch('(.-)|') do f[#f + 1] = campo end
  if f[1] == 'R' then
    local txt = tostring(buffer):sub(3)
    local linhas = select(2, txt:gsub('\n', '\n')) + 1
    janela:recursiveGetChildById('resultadoTexto'):setText(txt)
    modoResultado(true)
    janela:getChildById('resultado'):setHeight(24 + linhas * 15)
    janela:setHeight(math.min(640, 98 + linhas * 15))
    janela:show()
    janela:raise()
    return
  end
  if f[1] == 'C' then
    local parte, total, versao = tonumber(f[2]) or 1, tonumber(f[3]) or 1, tonumber(f[4]) or 0
    alvos.partes[parte] = f[5] or ''
    for i = 1, total do if not alvos.partes[i] then return end end
    alvos.lista, alvos.porCod = {}, {}
    for i = 1, total do
      for item in alvos.partes[i]:gmatch('[^;]+') do
        local c = split(item, ':')
        if tonumber(c[1]) then
          local a = {cod = tonumber(c[1]), nome = c[2] or '?', nMin = tonumber(c[3]) or 1, nMax = tonumber(c[4]) or 1, tipos = split(c[5], ',')}
          alvos.lista[#alvos.lista + 1] = a
          alvos.porCod[a.cod] = a
        end
      end
    end
    alvos.versao = versao
    alvos.pedido = false
    alvos.partes = {}
    if janela:isVisible() then
      if seletor and seletor.tipo == 'alvo' then filtrarSeletor() end
      if aba == 'caca' then render() pedirPrevisao() end
    end
    return
  end
  if f[1] == 'P' then
    if (f[2] or '') ~= chaveAlvos() or pedidoEquipe ~= slotsTxt('caca') then return end
    previsao = {chave = f[2], equipe = pedidoEquipe, ok = f[3] == '1', seg = tonumber(f[4]) or 0, abates = tonumber(f[5]) or 0,
      exp = tonumber(f[6]) or 0, alvos = {}}
    for item in (f[7] or ''):gmatch('[^;]+') do
      local c = split(item, '~')
      local al = {cod = tonumber(c[1]), ok = c[2] == '1', pct = tonumber(c[3]) or 0, forca = tonumber(c[4]) or 0,
        precisa = tonumber(c[5]) or 0, porHora = tonumber(c[6]) or 0, abates = tonumber(c[7]) or 0, detalhe = {}, loot = {}}
      for _, d in ipairs(split(c[8], ',')) do
        local x = split(d, '/')
        al.detalhe[#al.detalhe + 1] = {nome = x[1] or '?', atk = tonumber(x[2]) or 1, def = tonumber(x[3]) or 1}
      end
      for _, d in ipairs(split(c[9], ',')) do
        local x = split(d, '/')
        al.loot[#al.loot + 1] = {nome = x[1] or '?', pct = x[2] or '0'}
      end
      previsao.alvos[#previsao.alvos + 1] = al
    end
    if janela:isVisible() and aba == 'caca' then render() end
    return
  end
  if f[1] ~= 'J' then return end
  modoResultado(false)
  local div = {}
  for _, v in ipairs(split(f[16], ',')) do div[#div + 1] = tonumber(v) or 1 end
  if #div == 0 then div = {1} end
  dados = {restante = tonumber(f[3]) or 0, limite = tonumber(f[4]) or 1, premium = f[5] == '1', bonus = tonumber(f[6]) or 0,
    prazo = tonumber(f[7]) or 0, maxPokes = tonumber(f[8]) or 3, tMask = tonumber(f[9]) or 0,
    cacaRestante = tonumber(f[10]) or 0, cacaLimite = tonumber(f[11]) or 1, cMask = tonumber(f[12]) or 0,
    alvosCod = f[13] or '', alvoNome = (f[14] or ''):gsub(',', ', '), versaoAlvos = tonumber(f[15]) or 0, div = div, pokes = {},
    maxAlvos = tonumber(f[18]) or 3}
  prazoFim = g_clock.seconds() + dados.prazo
  for item in (f[17] or ''):gmatch('[^;]+') do
    local c = split(item, ':')
    if tonumber(c[1]) then
      dados.pokes[#dados.pokes + 1] = {slot = tonumber(c[1]), nome = c[2] or '?', lv = tonumber(c[3]) or 1, max = tonumber(c[4]) or 100,
        ganho = tonumber(c[5]) or 0, novo = tonumber(c[6]) or 1, tipos = split(c[7], ',')}
    end
  end
  -- escolhas: as do servidor (se ja escolheu) ou as do jogador nesta janela
  local function daMascara(mask)
    local t, pos = {}, 0
    for _, p in ipairs(dados.pokes) do
      if temBit(mask, p.slot) and pos < SLOTS then pos = pos + 1 t[pos] = p.slot end
    end
    return t
  end
  if dados.tMask > 0 then sel.treino = daMascara(dados.tMask) end
  if dados.cMask > 0 then
    sel.caca = daMascara(dados.cMask)
    if dados.alvosCod ~= '' then
      alvosPos = {}
      for n in dados.alvosCod:gmatch('%d+') do
        if #alvosPos < SLOTS then alvosPos[#alvosPos + 1] = tonumber(n) end
      end
    end
  end
  for _, a in ipairs({'treino', 'caca'}) do
    for pos = 1, SLOTS do
      if sel[a][pos] and not pokePorSlot(sel[a][pos]) then sel[a][pos] = nil end
    end
  end
  if f[2] == '1' then
    janela:show()
    janela:raise()
    janela:focus()
  end
  mudarAba(aba)
  if evento then removeEvent(evento) evento = nil end
  if travado() then
    evento = cycleEvent(function()
      if janela and janela:isVisible() then atualizarPrazo() end
    end, 1000)
  end
end

function init()
  janela = g_ui.displayUI('upoff')
  janela:hide()
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, { onGameEnd = hide })
end

function terminate()
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  disconnect(g_game, { onGameEnd = hide })
  if evento then removeEvent(evento) evento = nil end
  if eventoPrever then removeEvent(eventoPrever) eventoPrever = nil end
  if janela then janela:destroy() janela = nil end
end
