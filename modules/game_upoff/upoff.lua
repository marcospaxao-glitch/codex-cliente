-- ============================================================
-- CODEX - MAQUINA DE TREINO (UP off) - opcode 140
-- Janela no padrao do Manager. O servidor (data/lib/core/codexupoff.lua) manda:
--   J|abrir|restante|limite|premium|bonus|escolhidos(bits)|prazo|maxPokes|config|lista
--     config = divisao(1,0.6,..)~lootChance~lootLevelMax~comboTipo~variadoMin~variadoChance~lootHoras
--     lista  = slot:nome:lv:max:ganhoSozinho:novoLvSozinho:tipos(,):loot(,);...
--   R|texto do resultado
-- Cliente manda: TREINAR|slot,slot,...  |  CANCELAR
-- ============================================================
local OPCODE = 140
local janela = nil
local dados = nil
local evento = nil
local prazoFim = 0
local escolha = {}   -- [slot] = true

local NOMES_TIPO = {
  normal = 'Normal', fire = 'Fogo', water = 'Agua', grass = 'Planta', electric = 'Eletrico', ice = 'Gelo',
  fighting = 'Lutador', poison = 'Veneno', ground = 'Terra', flying = 'Voador', psychic = 'Psiquico',
  bug = 'Inseto', rock = 'Pedra', ghost = 'Fantasma', dragon = 'Dragao', dark = 'Sombrio', steel = 'Aco',
  fairy = 'Fada', crystal = 'Cristal'
}
local function nomeTipo(t) return NOMES_TIPO[t] or (t:sub(1, 1):upper() .. t:sub(2)) end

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

local function send(texto)
  local protocol = g_game.getProtocolGame()
  if protocol then protocol:sendExtendedOpcode(OPCODE, texto) end
end

function hide()
  if janela then janela:hide() end
  if evento then removeEvent(evento) evento = nil end
end

function cancelar()
  send('CANCELAR')
end

local function slotsEscolhidos()
  local lista = {}
  if not dados then return lista end
  for _, p in ipairs(dados.pokes) do
    if escolha[p.slot] then lista[#lista + 1] = p end
  end
  return lista
end

function comecar()
  local lista = slotsEscolhidos()
  if #lista == 0 then return end
  local s = {}
  for _, p in ipairs(lista) do s[#s + 1] = p.slot end
  send('TREINAR|' .. table.concat(s, ','))
end

-- mesmas regras do servidor (U.combos)
local function combos(lista)
  local n = #lista
  if n < 2 then return nil, false end
  local comum
  for _, tp in ipairs(lista[1].tipos) do
    local todos = true
    for i = 2, n do
      local tem = false
      for _, t2 in ipairs(lista[i].tipos) do if t2 == tp then tem = true end end
      if not tem then todos = false break end
    end
    if todos then comum = tp break end
  end
  local variada = false
  if n >= dados.cfg.variadoMin then
    variada = true
    local visto = {}
    for _, p in ipairs(lista) do
      for _, tp in ipairs(p.tipos) do
        if visto[tp] then variada = false end
        visto[tp] = true
      end
    end
  end
  return comum, variada
end

local function atualizarPrazo()
  if not janela or not dados or dados.aguardando == 0 then return end
  local t = janela:recursiveGetChildById('aguardandoTexto')
  local resta = math.max(0, prazoFim - g_clock.seconds())
  local nomes = {}
  for _, p in ipairs(dados.pokes) do if escolha[p.slot] then nomes[#nomes + 1] = p.nome end end
  if resta <= 0 then
    t:setText('O prazo acabou. Escolha os Pokemon de novo.')
  else
    t:setText(table.concat(nomes, ', ') .. (#nomes > 1 and ' estao prontos' or ' esta pronto') ..
      ' para treinar.\nDeslogue aqui em ' .. string.format('%d:%02d', math.floor(resta / 60), resta % 60) .. '.')
  end
end

local render

local function renderCards()
  local lista = janela:getChildById('lista')
  local travado = dados.aguardando > 0
  local semTempo = dados.restante < 600
  local sel = slotsEscolhidos()
  -- quem ainda sobe divide a exp
  local sobem = 0
  for _, p in ipairs(sel) do if p.lv < p.max then sobem = sobem + 1 end end
  local comum = combos(sel)
  for _, c in ipairs(lista:getChildren()) do
    local p = c.poke
    if p then
      local on = escolha[p.slot] and true or false
      local maximo = p.lv >= p.max
      c:setOn(on)
      local info = c:getChildById('info')
      if semTempo and not travado then
        info:setText('Limite de hoje acabou')
      elseif maximo then
        info:setText('Level maximo: treina so pelo loot (+' .. math.floor((dados.cfg.lootMax - 1) * 100 + 0.5) .. '%)')
      else
        local n = sobem
        if not on then n = n + 1 end
        n = math.max(1, math.min(n, #dados.cfg.div))
        local parte = dados.cfg.div[n] or 1
        local txt = 'Em ' .. horas(dados.restante) .. ': +' .. fmt(p.ganho * parte) .. ' exp'
        if n > 1 then
          txt = txt .. '  (dividida com ' .. (n - 1) .. ')'
        elseif p.novo > p.lv then
          txt = txt .. '  (Lv ' .. p.lv .. ' -> ' .. p.novo .. ')'
        end
        info:setText(txt)
      end
      local chance = dados.cfg.lootChance * (maximo and dados.cfg.lootMax or 1) * ((on and comum) and dados.cfg.comboTipo or 1)
      local ciclos = math.floor(dados.restante / (dados.cfg.lootHoras * 3600))
      local lootTxt = #p.loot > 0 and table.concat(p.loot, ', ') or 'sem loot comum'
      if #p.loot > 0 and ciclos > 0 then
        lootTxt = lootTxt .. '  (' .. ciclos .. 'x ' .. math.floor(chance + 0.5) .. '%)'
      end
      c:getChildById('loot'):setText('Loot: ' .. lootTxt)
      c:getChildById('loot'):setTooltip('Loot: ' .. lootTxt)
      local botao = c:getChildById('botao')
      botao:setOn(on)
      botao:setText(on and 'Escolhido' or 'Escolher')
      botao:setEnabled(not travado and not semTempo and (on or #sel < dados.maxPokes))
    end
  end
end

local function renderRodape()
  local rodape = janela:getChildById('rodape')
  local travado = dados.aguardando > 0
  rodape:setVisible(not travado)
  rodape:setHeight(travado and 0 or 62)
  local sel = slotsEscolhidos()
  local comum, variada = combos(sel)
  local partes = {}
  if comum then
    partes[#partes + 1] = 'Equipe ' .. nomeTipo(comum) .. ': +' .. math.floor((dados.cfg.comboTipo - 1) * 100 + 0.5) .. '% de loot'
  end
  if variada then
    partes[#partes + 1] = 'Equipe variada: sorteio extra (' .. dados.cfg.variadoChance .. '%)'
  end
  local combo = rodape:getChildById('combo')
  if #partes > 0 then
    combo:setColor('#ffd84a')
    combo:setText('Combo: ' .. table.concat(partes, '  /  '))
  else
    combo:setColor('#9fb3cf')
    combo:setText('Escolhidos ' .. #sel .. ' de ' .. dados.maxPokes .. '. Combos: 2+ do mesmo tipo = +' ..
      math.floor((dados.cfg.comboTipo - 1) * 100 + 0.5) .. '% loot; ' .. dados.cfg.variadoMin .. '+ de tipos diferentes = sorteio extra.')
  end
  local bt = rodape:getChildById('comecar')
  bt:setText(#sel > 0 and ('Treinar (' .. #sel .. '/' .. dados.maxPokes .. ')') or 'Treinar')
  bt:setEnabled(#sel > 0 and dados.restante >= 600)
end

render = function()
  if not janela or not dados then return end
  janela:recursiveGetChildById('tempo'):setText('Hoje ainda pode treinar: ' .. horas(dados.restante) .. ' de ' .. horas(dados.limite))
  janela:recursiveGetChildById('premium'):setText((dados.premium and ('Premium ativo: +' .. dados.bonus .. '% de exp')
    or ('Premium ganha +' .. dados.bonus .. '% de exp')) .. '  -  treinam juntos: ' .. dados.maxPokes)
  local barra = janela:recursiveGetChildById('barra')
  barra:setPercent(dados.limite > 0 and math.floor(dados.restante * 100 / dados.limite) or 0)
  barra:setText(horas(dados.restante))
  local ag = janela:getChildById('aguardando')
  ag:setVisible(dados.aguardando > 0)
  ag:setHeight(dados.aguardando > 0 and 56 or 0)
  ag:setMarginTop(dados.aguardando > 0 and 10 or 0)
  atualizarPrazo()
  local lista = janela:getChildById('lista')
  lista:destroyChildren()
  for _, p in ipairs(dados.pokes) do
    local c = g_ui.createWidget('UpOffCard', lista)
    c.poke = p
    c:getChildById('poke'):setImageSource('/modules/game_pokemonbar/bar_icon/' .. p.nome:lower() .. '.png')
    c:getChildById('nome'):setText(p.nome)
    c:getChildById('nivel'):setText('Lv ' .. p.lv)
    local tps = {}
    for _, t in ipairs(p.tipos) do tps[#tps + 1] = nomeTipo(t) end
    c:getChildById('tipos'):setText(table.concat(tps, ' / '))
    c:getChildById('botao').onClick = function()
      if dados.aguardando > 0 then return end
      if escolha[p.slot] then
        escolha[p.slot] = nil
      elseif #slotsEscolhidos() < dados.maxPokes then
        escolha[p.slot] = true
      end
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
end

local function modoResultado(sim)
  janela:getChildById('resultado'):setVisible(sim)
  janela:getChildById('resultado'):setHeight(sim and 130 or 0)
  janela:getChildById('resultado'):setMarginTop(sim and 10 or 0)
  janela:getChildById('lista'):setVisible(not sim)
  janela:getChildById('listaBarra'):setVisible(not sim)
  janela:getChildById('dica'):setVisible(not sim)
  janela:getChildById('resumo'):setVisible(not sim)
  janela:getChildById('rodape'):setVisible(not sim)
  janela:setHeight(sim and 204 or 590)
end

local function split(txt, sep)
  local t = {}
  for v in (tostring(txt or '') .. sep):gmatch('(.-)' .. sep) do if v ~= '' then t[#t + 1] = v end end
  return t
end

local function onOpcode(protocol, opcode, buffer)
  local f = {}
  for campo in (tostring(buffer or '') .. '|'):gmatch('(.-)|') do f[#f + 1] = campo end
  if f[1] == 'R' then
    -- resultado do treino ao logar: janela so com o resumo
    local txt = tostring(buffer):sub(3)
    local linhas = select(2, txt:gsub('\n', '\n')) + 1
    janela:recursiveGetChildById('resultadoTexto'):setText(txt)
    modoResultado(true)
    janela:getChildById('resultado'):setHeight(24 + linhas * 15)
    janela:setHeight(98 + linhas * 15)
    janela:show()
    janela:raise()
    return
  end
  if f[1] ~= 'J' then return end
  modoResultado(false)
  local cfg = split(f[10], '~')
  local div = {}
  for _, v in ipairs(split(cfg[1], ',')) do div[#div + 1] = tonumber(v) or 1 end
  if #div == 0 then div = {1} end
  dados = {restante = tonumber(f[3]) or 0, limite = tonumber(f[4]) or 1, premium = f[5] == '1', bonus = tonumber(f[6]) or 0,
    aguardando = tonumber(f[7]) or 0, maxPokes = tonumber(f[9]) or 3, pokes = {},
    cfg = {div = div, lootChance = tonumber(cfg[2]) or 25, lootMax = tonumber(cfg[3]) or 1, comboTipo = tonumber(cfg[4]) or 1,
      variadoMin = tonumber(cfg[5]) or 3, variadoChance = tonumber(cfg[6]) or 0, lootHoras = tonumber(cfg[7]) or 3}}
  prazoFim = g_clock.seconds() + (tonumber(f[8]) or 0)
  for item in (f[11] or ''):gmatch('[^;]+') do
    local c = split(item, ':')
    if tonumber(c[1]) then
      dados.pokes[#dados.pokes + 1] = {slot = tonumber(c[1]), nome = c[2] or '?', lv = tonumber(c[3]) or 1, max = tonumber(c[4]) or 100,
        ganho = tonumber(c[5]) or 0, novo = tonumber(c[6]) or 1, tipos = split(c[7], ','), loot = split(c[8], ',')}
    end
  end
  -- escolha atual: a do servidor (se ja escolheu) ou a do jogador nesta janela
  if dados.aguardando > 0 then
    escolha = {}
    for _, p in ipairs(dados.pokes) do
      if math.floor(dados.aguardando / (2 ^ (p.slot - 1))) % 2 == 1 then escolha[p.slot] = true end
    end
  else
    local existe = {}
    for _, p in ipairs(dados.pokes) do existe[p.slot] = true end
    for slot in pairs(escolha) do if not existe[slot] then escolha[slot] = nil end end
  end
  render()
  if f[2] == '1' then
    janela:show()
    janela:raise()
    janela:focus()
  end
  if evento then removeEvent(evento) evento = nil end
  if dados.aguardando > 0 then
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
  if janela then janela:destroy() janela = nil end
end
