-- ============================================================
-- CODEX - MAQUINA DE TREINO (UP off) - opcode 140
-- Janela no padrao do Manager. O servidor (data/lib/core/codexupoff.lua)
-- manda: J|abrir|restanteSeg|limiteSeg|premium|bonus|aguardandoSlot|prazoSeg|slot:nome:lv:max:ganho:novoLv;...
-- Cliente manda: TREINAR|slot  |  CANCELAR
-- ============================================================
local OPCODE = 140
local janela = nil
local dados = nil
local evento = nil
local prazoFim = 0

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

local function atualizarPrazo()
  if not janela or not dados or dados.aguardando == 0 then return end
  local t = janela:recursiveGetChildById('aguardandoTexto')
  local resta = math.max(0, prazoFim - g_clock.seconds())
  local nome = ''
  for _, p in ipairs(dados.pokes) do if p.slot == dados.aguardando then nome = p.nome end end
  if resta <= 0 then
    t:setText('O prazo acabou. Escolha o Pokemon de novo.')
  else
    t:setText(nome .. ' esta pronto para treinar.\nDeslogue aqui em ' .. string.format('%d:%02d', math.floor(resta / 60), resta % 60) .. '.')
  end
end

local function render()
  if not janela or not dados then return end
  janela:recursiveGetChildById('tempo'):setText('Hoje ainda pode treinar: ' .. horas(dados.restante) .. ' de ' .. horas(dados.limite))
  janela:recursiveGetChildById('premium'):setText(dados.premium and ('Premium ativo: +' .. dados.bonus .. '% de exp')
    or ('Premium ganha +' .. dados.bonus .. '% de exp'))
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
  local semTempo = dados.restante < 600
  for _, p in ipairs(dados.pokes) do
    local c = g_ui.createWidget('UpOffCard', lista)
    c:getChildById('poke'):setImageSource('/modules/game_pokemonbar/bar_icon/' .. p.nome:lower() .. '.png')
    c:getChildById('nome'):setText(p.nome)
    c:getChildById('nivel'):setText('Lv ' .. p.lv)
    local info = c:getChildById('info')
    local botao = c:getChildById('botao')
    c:setOn(dados.aguardando == p.slot)
    if p.lv >= p.max then
      info:setText('Level maximo')
      botao:setEnabled(false)
    elseif semTempo then
      info:setText('Limite de hoje acabou')
      botao:setEnabled(false)
    else
      local txt = 'Em ' .. horas(dados.restante) .. ': +' .. fmt(p.ganho) .. ' exp'
      if p.novo > p.lv then txt = txt .. '  (Lv ' .. p.lv .. ' -> ' .. p.novo .. ')' end
      info:setText(txt)
      if dados.aguardando == p.slot then
        botao:setText('Escolhido')
        botao:setEnabled(false)
      end
      botao.onClick = function() send('TREINAR|' .. p.slot) end
    end
  end
  if #dados.pokes == 0 then
    local l = g_ui.createWidget('Label', lista)
    l:setFont('verdana-11px-antialised')
    l:setColor('#6f86a8')
    l:setText('Nenhum Pokemon na equipe.')
  end
end

local function onOpcode(protocol, opcode, buffer)
  local f = {}
  for campo in (tostring(buffer or '') .. '|'):gmatch('(.-)|') do f[#f + 1] = campo end
  if f[1] == 'R' then
    -- resultado do treino ao logar: janela so com o resumo
    local txt = tostring(buffer):sub(3)
    if not dados then dados = {restante = 0, limite = 1, premium = false, bonus = 0, aguardando = 0, pokes = {}} end
    janela:recursiveGetChildById('resultadoTexto'):setText(txt)
    janela:getChildById('resultado'):setVisible(true)
    janela:getChildById('resultado'):setHeight(76)
    janela:getChildById('resultado'):setMarginTop(10)
    janela:getChildById('lista'):setVisible(false)
    janela:getChildById('listaBarra'):setVisible(false)
    janela:getChildById('dica'):setVisible(false)
    janela:getChildById('resumo'):setVisible(false)
    janela:setHeight(150)
    janela:show()
    janela:raise()
    return
  end
  if f[1] ~= 'J' then return end
  janela:getChildById('resultado'):setVisible(false)
  janela:getChildById('resultado'):setHeight(0)
  janela:getChildById('resultado'):setMarginTop(0)
  janela:getChildById('lista'):setVisible(true)
  janela:getChildById('listaBarra'):setVisible(true)
  janela:getChildById('dica'):setVisible(true)
  janela:getChildById('resumo'):setVisible(true)
  janela:setHeight(520)
  dados = {restante = tonumber(f[3]) or 0, limite = tonumber(f[4]) or 1, premium = f[5] == '1', bonus = tonumber(f[6]) or 0,
    aguardando = tonumber(f[7]) or 0, pokes = {}}
  prazoFim = g_clock.seconds() + (tonumber(f[8]) or 0)
  for item in (f[9] or ''):gmatch('[^;]+') do
    local slot, nome, lv, mx, ganho, novo = item:match('^(%d+):(.-):(%d+):(%d+):(%d+):(%d+)$')
    if slot then
      dados.pokes[#dados.pokes + 1] = {slot = tonumber(slot), nome = nome, lv = tonumber(lv), max = tonumber(mx), ganho = tonumber(ganho), novo = tonumber(novo)}
    end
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
