-- ============================================================
-- CODEX - MAQUINA DE TREINO (UP off) - opcode 140
-- Duas abas: TREINO (exp, ate 3 Pokemon) e CACA (loot de um alvo, ate 3 Pokemon).
-- Servidor (data/lib/core/codexupoff.lua) manda:
--   J|abrir|treinoRest|treinoLim|premium|bonus|prazo|maxPokes|treinoMask|cacaRest|cacaLim|cacaMask|alvos(,)|nomes(,)|versaoAlvos|div|lista|maxAlvos
--     lista = slot:nome:lv:max:ganhoSozinho:novoLvSozinho:tipos(,);...
--   C|parte|total|versao|cod:nome:nMin:nMax:tipos;...       (lista de alvos)
--   P|chave|okGeral|seg|abatesTotal|exp|cod~ok~pct~forca~precisa~porHora~abates~nome/atk/def,..~item/pct,..;...  (previsao)
--   R|texto do resultado
-- Cliente manda: TREINAR|slots  CACAR|slots|alvos  CANCELAR|treino/caca  ALVOS  PREVER|slots|alvos
-- ============================================================
local OPCODE = 140
local janela = nil
local dados = nil
local evento = nil
local eventoPrever = nil
local prazoFim = 0
local aba = 'treino'
local escolha = {treino = {}, caca = {}}   -- [aba][slot] = true
local alvos = {lista = {}, versao = -1, partes = {}, pedido = false}
local alvosSel = {}       -- codigos escolhidos (ate maxAlvos), na ordem
local function chaveAlvos() return table.concat(alvosSel, ',') end
local function alvoEscolhido(cod)
  for _, c in ipairs(alvosSel) do if c == cod then return true end end
  return false
end
local previsao = nil       -- ultima previsao do servidor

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

function hide()
  if janela then janela:hide() end
  if evento then removeEvent(evento) evento = nil end
end

local function travado() return dados and dados.prazo > 0 end
local function abaArmada(a)
  if not dados then return false end
  if a == 'treino' then return dados.tMask > 0 end
  return dados.cMask > 0
end
local function outraAba(a) return a == 'treino' and 'caca' or 'treino' end

local function escolhidos(a)
  local lista = {}
  if not dados then return lista end
  for _, p in ipairs(dados.pokes) do
    if escolha[a][p.slot] then lista[#lista + 1] = p end
  end
  return lista
end

local function slotsTxt(a)
  local s = {}
  for _, p in ipairs(escolhidos(a)) do s[#s + 1] = p.slot end
  return table.concat(s, ',')
end

function cancelar()
  send('CANCELAR|' .. aba)
end

function comecar()
  if aba == 'treino' then
    if #escolhidos('treino') == 0 then return end
    send('TREINAR|' .. slotsTxt('treino'))
  else
    if #escolhidos('caca') == 0 or #alvosSel == 0 then return end
    send('CACAR|' .. slotsTxt('caca') .. '|' .. chaveAlvos())
  end
end

-- pede a previsao da caca (com um pequeno atraso para nao mandar a cada clique)
local function pedirPrevisao()
  if eventoPrever then removeEvent(eventoPrever) eventoPrever = nil end
  if #alvosSel == 0 or #escolhidos('caca') == 0 then
    previsao = nil
    return
  end
  eventoPrever = scheduleEvent(function()
    eventoPrever = nil
    send('PREVER|' .. slotsTxt('caca') .. '|' .. chaveAlvos())
  end, 250)
end

local function alvoPorCod(cod)
  for _, a in ipairs(alvos.lista) do if a.cod == cod then return a end end
  return nil
end

-- ---------------- textos ----------------
local function atualizarPrazo()
  if not janela or not dados or not travado() then return end
  local t = janela:recursiveGetChildById('aguardandoTexto')
  local resta = math.max(0, prazoFim - g_clock.seconds())
  local partes = {}
  local tr = escolhidos('treino')
  if #tr > 0 then
    local n = {}
    for _, p in ipairs(tr) do n[#n + 1] = p.nome end
    partes[#partes + 1] = 'Treino: ' .. table.concat(n, ', ')
  end
  local cc = escolhidos('caca')
  if #cc > 0 then
    local n = {}
    for _, p in ipairs(cc) do n[#n + 1] = p.nome end
    partes[#partes + 1] = 'Caca (' .. (dados.alvoNome ~= '' and dados.alvoNome or '?') .. '): ' .. table.concat(n, ', ')
  end
  if resta <= 0 then
    t:setText('O prazo acabou. Escolha de novo.')
  else
    t:setText(table.concat(partes, '\n') .. '\nDeslogue aqui em ' .. string.format('%d:%02d', math.floor(resta / 60), resta % 60) .. '.')
  end
end

local function previsaoValida()
  return previsao and previsao.chave == chaveAlvos() and #alvosSel > 0
end

local function textoPrevisao()
  local w = janela:recursiveGetChildById('previsao')
  if #alvosSel == 0 then
    w:setColor('#9fb3cf')
    w:setText('Escolha na lista ate ' .. (dados and dados.maxAlvos or 3) .. ' Pokemon para cacar (o tempo e dividido entre eles).\n\nA forca da equipe (level e vantagem de tipo) precisa chegar a 100% de cada alvo.')
    return
  end
  local linhas = {}
  if #escolhidos('caca') == 0 or not previsaoValida() then
    for _, cod in ipairs(alvosSel) do
      local a = alvoPorCod(cod)
      if a then linhas[#linhas + 1] = a.nome .. '  (Lv ' .. a.nMin .. '-' .. a.nMax .. ', ' .. nomesTipos(a.tipos) .. ')' end
    end
    linhas[#linhas + 1] = #escolhidos('caca') == 0 and '\nEscolha os Pokemon da equipe abaixo.' or '\nCalculando...'
    w:setColor('#c8d6ee')
    w:setText(table.concat(linhas, '\n'))
    return
  end
  local p = previsao
  w:setColor(p.ok and '#c8d6ee' or '#ff8a80')
  for _, al in ipairs(p.alvos) do
    local a = alvoPorCod(al.cod)
    local nome = a and a.nome or '?'
    if al.ok then
      linhas[#linhas + 1] = nome .. ': forca ' .. al.pct .. '%, ~' .. al.abates .. ' abates'
    else
      linhas[#linhas + 1] = nome .. ': forca ' .. al.pct .. '% (FRACA, precisa de 100%)'
    end
    if #al.loot > 0 then
      local l = {}
      for i, it in ipairs(al.loot) do
        if i > 4 then break end
        l[#l + 1] = it.nome .. ' ' .. it.pct .. '%'
      end
      linhas[#linhas + 1] = '   ' .. table.concat(l, ', ')
    end
  end
  if p.ok then
    linhas[#linhas + 1] = horas(p.seg) .. ': ~' .. p.abates .. ' abates, ~' .. fmt(p.exp) .. ' exp por Pokemon'
  end
  w:setText(table.concat(linhas, '\n'))
end

local renderCards

-- ---------------- lista de alvos ----------------
function filtrarAlvos()
  if not janela then return end
  local painel = janela:recursiveGetChildById('alvos')
  local busca = janela:recursiveGetChildById('busca'):getText():lower()
  painel:destroyChildren()
  local n = 0
  for _, a in ipairs(alvos.lista) do
    if busca == '' or a.nome:lower():find(busca, 1, true) then
      n = n + 1
      if n > 150 then break end
      local w = g_ui.createWidget('UpOffAlvo', painel)
      w:setText(a.nome .. '  ' .. a.nMin .. '-' .. a.nMax)
      w:setTooltip(a.nome .. ' (Lv ' .. a.nMin .. '-' .. a.nMax .. ', ' .. nomesTipos(a.tipos) .. ')')
      w:setOn(alvoEscolhido(a.cod))
      w.onClick = function()
        if abaArmada('caca') then return end
        if alvoEscolhido(a.cod) then
          for i, c in ipairs(alvosSel) do if c == a.cod then table.remove(alvosSel, i) break end end
        elseif #alvosSel < (dados and dados.maxAlvos or 3) then
          alvosSel[#alvosSel + 1] = a.cod
        else
          return
        end
        previsao = nil
        w:setOn(alvoEscolhido(a.cod))
        renderCards()
        pedirPrevisao()
        textoPrevisao()
        renderRodape()
      end
    end
  end
  if #alvos.lista == 0 then
    local w = g_ui.createWidget('UpOffAlvo', painel)
    w:setText(alvos.pedido and 'Carregando...' or 'Sem alvos.')
  end
end

-- ---------------- cartoes ----------------
renderCards = function()
  local lista = janela:getChildById('lista')
  local trav = abaArmada(aba)
  local rest = aba == 'treino' and dados.restante or dados.cacaRestante
  local semTempo = rest < 600
  local sel = escolhidos(aba)
  local sobem = 0
  for _, p in ipairs(sel) do if p.lv < p.max then sobem = sobem + 1 end end
  local det = {}
  if aba == 'caca' and previsaoValida() then
    for _, al in ipairs(previsao.alvos) do
      local a = alvoPorCod(al.cod)
      for _, d in ipairs(al.detalhe) do
        det[d.nome] = det[d.nome] or {}
        table.insert(det[d.nome], (a and a.nome or '?') .. ' ' .. mult(d.atk) .. '/' .. mult(d.def))
      end
    end
  end
  for _, c in ipairs(lista:getChildren()) do
    local p = c.poke
    if p then
      local on = escolha[aba][p.slot] and true or false
      local naOutra = escolha[outraAba(aba)][p.slot] and true or false
      local maximo = p.lv >= p.max
      c:setOn(on)
      local info, extra = c:getChildById('info'), c:getChildById('extra')
      local pode = true
      if naOutra then
        info:setText('Esta na aba ' .. (aba == 'treino' and 'Caca' or 'Treino'))
        extra:setText('')
        pode = false
      elseif aba == 'treino' then
        extra:setText('')
        if maximo then
          info:setText('Level maximo: use na aba Caca')
          pode = false
        elseif semTempo and not trav then
          info:setText('Limite de treino de hoje acabou')
        else
          local n = sobem + (on and 0 or 1)
          n = math.max(1, math.min(n, #dados.div))
          local parte = dados.div[n] or 1
          local txt = 'Em ' .. horas(dados.restante) .. ': +' .. fmt(p.ganho * parte) .. ' exp'
          if n > 1 then
            txt = txt .. '  (dividida entre ' .. n .. ')'
          elseif p.novo > p.lv then
            txt = txt .. '  (Lv ' .. p.lv .. ' -> ' .. p.novo .. ')'
          end
          info:setText(txt)
        end
      else
        info:setText(maximo and 'Level maximo (so ganha loot)' or 'Ganha um pouco de exp por abate')
        local d = det[p.nome]
        if d and on then
          extra:setText('Causa/recebe: ' .. table.concat(d, ', '))
          extra:setTooltip('Dano que causa / dano que recebe de cada alvo (vantagem de tipo)')
        elseif #alvosSel > 0 and on then
          extra:setText('')
        else
          extra:setText('Tipo: ' .. nomesTipos(p.tipos))
        end
      end
      local botao = c:getChildById('botao')
      botao:setOn(on)
      botao:setText(on and 'Escolhido' or 'Escolher')
      botao:setEnabled(not trav and pode and not (semTempo and not on) and (on or #sel < dados.maxPokes))
    end
  end
end

function renderRodape()
  if not janela or not dados then return end
  local rodape = janela:getChildById('rodape')
  local trav = travado()
  local jaArmada = abaArmada(aba)
  local sel = escolhidos(aba)
  local combo = rodape:getChildById('combo')
  local bt = rodape:getChildById('comecar')
  combo:setColor('#9fb3cf')
  if aba == 'treino' then
    combo:setText('Escolhidos ' .. #sel .. ' de ' .. dados.maxPokes .. '. A exp do tempo offline e dividida entre eles.')
    bt:setText(#sel > 0 and ('Treinar (' .. #sel .. '/' .. dados.maxPokes .. ')') or 'Treinar')
    bt:setEnabled(not jaArmada and #sel > 0 and dados.restante >= 600)
  else
    local nomes = {}
    for _, cod in ipairs(alvosSel) do
      local a = alvoPorCod(cod)
      if a then nomes[#nomes + 1] = a.nome end
    end
    if #nomes == 0 then
      combo:setText('Escolha ate ' .. dados.maxAlvos .. ' alvos na lista e ate ' .. dados.maxPokes .. ' Pokemon.')
    elseif previsaoValida() and #sel > 0 then
      combo:setColor(previsao.ok and '#ffd84a' or '#ff8a80')
      combo:setText(table.concat(nomes, ', ') .. (previsao.ok and (': ~' .. previsao.abates .. ' abates') or ': equipe fraca para algum alvo'))
    else
      combo:setText('Alvos: ' .. table.concat(nomes, ', ') .. '. Pokemon: ' .. #sel .. ' de ' .. dados.maxPokes .. '.')
    end
    bt:setText(#sel > 0 and ('Cacar (' .. #sel .. '/' .. dados.maxPokes .. ')') or 'Cacar')
    bt:setEnabled(not jaArmada and #sel > 0 and #nomes > 0 and previsaoValida() and previsao.ok
      and dados.cacaRestante >= 600)
  end
  rodape:setVisible(not jaArmada)
  rodape:setHeight(jaArmada and 0 or 62)
  rodape:setMarginBottom(jaArmada and 6 or 14)
  local ag = janela:getChildById('aguardando')
  ag:setVisible(trav)
  ag:setHeight(trav and 66 or 0)
  ag:setMarginTop(trav and 8 or 0)
  local canc = ag:getChildById('cancelar')
  canc:setText(jaArmada and ('Cancelar ' .. (aba == 'treino' and 'treino' or 'caca')) or 'Cancelar')
  canc:setEnabled(jaArmada)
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
  janela:getChildById('dica'):setText(treino
    and ('Ate ' .. dados.maxPokes .. ' Pokemon dividem a exp do tempo offline. Deslogue a ate 2 sqm da maquina em ate 5 minutos.')
    or ('Ate ' .. dados.maxPokes .. ' Pokemon cacam o alvo como se estivessem online: o loot vem do alvo e a quantidade de abates depende da forca da equipe.'))
  local painel = janela:getChildById('alvoPainel')
  painel:setVisible(not treino)
  painel:setHeight(treino and 0 or 156)
  painel:setMarginTop(treino and 0 or 8)
end

local function render()
  if not janela or not dados then return end
  renderCabecalho()
  local lista = janela:getChildById('lista')
  lista:destroyChildren()
  for _, p in ipairs(dados.pokes) do
    local c = g_ui.createWidget('UpOffCard', lista)
    c.poke = p
    c:getChildById('poke'):setImageSource('/modules/game_pokemonbar/bar_icon/' .. p.nome:lower() .. '.png')
    c:getChildById('nome'):setText(p.nome)
    c:getChildById('nivel'):setText('Lv ' .. p.lv)
    c:getChildById('tipos'):setText(nomesTipos(p.tipos))
    c:getChildById('botao').onClick = function()
      if abaArmada(aba) then return end
      if escolha[aba][p.slot] then
        escolha[aba][p.slot] = nil
      elseif #escolhidos(aba) < dados.maxPokes and not escolha[outraAba(aba)][p.slot] then
        escolha[aba][p.slot] = true
      end
      if aba == 'caca' then pedirPrevisao() textoPrevisao() end
      renderCards()
      renderRodape()
    end
  end
  if #dados.pokes == 0 then
    local l = g_ui.createWidget('Label', lista)
    l:setFont('verdana-11px-antialised')
    l:setColor('#6f86a8')
    l:setText('Nenhum Pokemon na equipe.')
  end
  renderCards()
  renderRodape()
  if aba == 'caca' then textoPrevisao() end
end

function mudarAba(a)
  if a ~= 'treino' and a ~= 'caca' then return end
  aba = a
  if aba == 'caca' and dados and alvos.versao ~= dados.versaoAlvos and not alvos.pedido then
    alvos.pedido = true
    alvos.partes = {}
    send('ALVOS')
  end
  render()
  if aba == 'caca' then filtrarAlvos() pedirPrevisao() end
end

-- ---------------- opcode ----------------
local function modoResultado(sim)
  janela:getChildById('resultado'):setVisible(sim)
  janela:getChildById('resultado'):setMarginTop(sim and 10 or 0)
  for _, id in ipairs({'lista', 'listaBarra', 'dica', 'resumo', 'rodape', 'abaTreino', 'abaCaca'}) do
    janela:getChildById(id):setVisible(not sim)
  end
  if sim then
    janela:getChildById('alvoPainel'):setVisible(false)
    janela:getChildById('aguardando'):setVisible(false)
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
    local completo = true
    for i = 1, total do if not alvos.partes[i] then completo = false end end
    if completo then
      alvos.lista = {}
      for i = 1, total do
        for item in alvos.partes[i]:gmatch('[^;]+') do
          local c = split(item, ':')
          if tonumber(c[1]) then
            alvos.lista[#alvos.lista + 1] = {cod = tonumber(c[1]), nome = c[2] or '?', nMin = tonumber(c[3]) or 1,
              nMax = tonumber(c[4]) or 1, tipos = split(c[5], ',')}
          end
        end
      end
      alvos.versao = versao
      alvos.pedido = false
      alvos.partes = {}
      if janela:isVisible() and aba == 'caca' then filtrarAlvos() textoPrevisao() renderRodape() end
    end
    return
  end
  if f[1] == 'P' then
    if (f[2] or '') ~= chaveAlvos() then return end
    previsao = {chave = f[2], ok = f[3] == '1', seg = tonumber(f[4]) or 0, abates = tonumber(f[5]) or 0, exp = tonumber(f[6]) or 0, alvos = {}}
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
    if janela:isVisible() and aba == 'caca' then textoPrevisao() renderCards() renderRodape() end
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
  local existe = {}
  for _, p in ipairs(dados.pokes) do existe[p.slot] = true end
  if dados.tMask > 0 then
    escolha.treino = {}
    for _, p in ipairs(dados.pokes) do if temBit(dados.tMask, p.slot) then escolha.treino[p.slot] = true end end
  end
  if dados.cMask > 0 then
    escolha.caca = {}
    for _, p in ipairs(dados.pokes) do if temBit(dados.cMask, p.slot) then escolha.caca[p.slot] = true end end
    if dados.alvosCod ~= '' then
      alvosSel = {}
      for n in dados.alvosCod:gmatch('%d+') do alvosSel[#alvosSel + 1] = tonumber(n) end
    end
  end
  for _, a in ipairs({'treino', 'caca'}) do
    for slot in pairs(escolha[a]) do if not existe[slot] then escolha[a][slot] = nil end end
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
