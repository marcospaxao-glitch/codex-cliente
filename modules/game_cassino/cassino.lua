-- ============================================================
-- CODEX - Cassino (opcode 147). Servidor: data/lib/core/codexcassino.lua
-- Abas: Caca-niquel | Fichas | Premios
-- ============================================================
local OPCODE = 147
local janela = nil
local cfg = {simbolos = {}, premios = {}, pacotes = {}, apostas = {}, preco = 0, fruta = {1, 3}}
local aba = 'caca'
local girando = false
local giroEvento = nil
local fichas, dinheiro = 0, 0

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

-- desenha um simbolo (item, pokemon ou imagem) num CsSimbolo
local function desenhar(w, s)
  local item, poke, img = w:getChildById('item'), w:getChildById('poke'), w:getChildById('img')
  item:hide() poke:hide() img:hide()
  if not s then return end
  if s.tipo == 'item' then
    item:setItemId(tonumber(s.valor) or 0) item:show()
  elseif s.tipo == 'poke' then
    poke:setOutfit({type = tonumber(s.valor) or 0}) poke:show()
  else
    img:setImageSource('/modules/game_cassino/images/' .. s.valor) img:show()
  end
end

function hide()
  if janela then janela:hide() end
end

local function avisar(t, cor)
  if not janela then return end
  local a = janela:getChildById('aviso')
  a:setText(t or '')
  a:setColor(cor or '#9fb3cf')
end

local function atualizarSaldo()
  if not janela then return end
  janela:recursiveGetChildById('fichas'):setText('Fichas: ' .. fmt(fichas))
  janela:recursiveGetChildById('dinheiro'):setText('Dinheiro: ' .. fmt(dinheiro))
end

local function trocarAba(nova)
  aba = nova
  local abas = janela:getChildById('abas')
  for _, b in ipairs(abas:getChildren()) do b:setOn(b.aba == aba) end
  janela:getChildById('pCaca'):setVisible(aba == 'caca')
  janela:getChildById('pFichas'):setVisible(aba == 'fichas')
  janela:getChildById('pPremios'):setVisible(aba == 'premios')
  janela:getChildById('rolagemPremios'):setVisible(aba == 'premios')
end

local function travarApostas(v)
  for _, b in ipairs(janela:recursiveGetChildById('apostas'):getChildren()) do b:setEnabled(not v) end
end

local function montar()
  -- abas
  local abas = janela:getChildById('abas')
  abas:destroyChildren()
  for _, a in ipairs({{'caca', 'Caca-niquel'}, {'fichas', 'Fichas'}, {'premios', 'Premios'}}) do
    local b = g_ui.createWidget('CsAba', abas)
    b:setText(a[2]) b.aba = a[1]
    b.onClick = function() trocarAba(a[1]) end
  end
  -- rolos
  local rolos = janela:recursiveGetChildById('rolos')
  rolos:destroyChildren()
  for i = 1, 3 do
    local r = g_ui.createWidget('CsRolo', rolos)
    r:setId('rolo' .. i)
    desenhar(r:getChildById('simbolo'), cfg.simbolos[#cfg.simbolos])
  end
  -- apostas
  local ap = janela:recursiveGetChildById('apostas')
  ap:destroyChildren()
  for _, v in ipairs(cfg.apostas) do
    local b = g_ui.createWidget('CsBtnGold', ap)
    b:setText('Apostar ' .. v)
    b:setWidth(110)
    b.onClick = function()
      if girando then return end
      if fichas < v then avisar('Voce nao tem fichas suficientes. Compre na aba Fichas.', '#ff8080') return end
      girando = true
      travarApostas(true)
      avisar('')
      janela:recursiveGetChildById('resultado'):setText('')
      local t = 0
      local function rodar()
        if not janela or not girando then return end
        t = t + 1
        for i = 1, 3 do
          local r = janela:recursiveGetChildById('rolo' .. i)
          if r and not r.parado then
            desenhar(r:getChildById('simbolo'), cfg.simbolos[math.random(#cfg.simbolos)])
          end
        end
        giroEvento = scheduleEvent(rodar, 80)
      end
      for i = 1, 3 do janela:recursiveGetChildById('rolo' .. i).parado = false end
      rodar()
      -- se o servidor nao responder, destrava
      scheduleEvent(function()
        if girando and janela and not janela.respostaGiro then
          girando = false
          travarApostas(false)
        end
      end, 5000)
      janela.respostaGiro = nil
      send('GIRAR|' .. v)
    end
  end
  -- tabela de pagamentos
  local tab = janela:recursiveGetChildById('tabela')
  tab:destroyChildren()
  for _, s in ipairs(cfg.simbolos) do
    local l = g_ui.createWidget('CsTabelaLinha', tab)
    for k = 1, 3 do desenhar(l:getChildById('s' .. k), s) end
    l:getChildById('paga'):setText('x' .. s.paga)
  end
  local fruta
  for _, s in ipairs(cfg.simbolos) do if s.id == 'fruta' then fruta = s end end
  if fruta then
    local l = g_ui.createWidget('CsTabelaLinha', tab)
    desenhar(l:getChildById('s1'), fruta) desenhar(l:getChildById('s2'), fruta)
    l:getChildById('paga'):setText('x' .. cfg.fruta[2])
    l = g_ui.createWidget('CsTabelaLinha', tab)
    desenhar(l:getChildById('s1'), fruta)
    l:getChildById('paga'):setText('x' .. cfg.fruta[1])
  end
  -- pacotes de fichas
  local pf = janela:getChildById('pFichas')
  pf:destroyChildren()
  for _, q in ipairs(cfg.pacotes) do
    local p = g_ui.createWidget('CsPacote', pf)
    p:getChildById('qtd'):setText(fmt(q) .. ' fichas')
    p:getChildById('preco'):setText('Custa ' .. fmt(q * cfg.preco))
    p:getChildById('comprar').onClick = function() send('COMPRAR|' .. q) end
  end
  local dica = g_ui.createWidget('Label', pf)
  dica:setText('1 ficha = ' .. fmt(cfg.preco) .. ' de dinheiro (da mochila ou do banco).')
  dica:setColor('#8b9ab3')
  dica:setTextAlign(AlignCenter)
  -- premios
  local pp = janela:getChildById('pPremios')
  pp:destroyChildren()
  for _, pr in ipairs(cfg.premios) do
    local row = g_ui.createWidget('CsPremio', pp)
    desenhar(row:getChildById('icone'), pr)
    row:getChildById('nome'):setText(pr.nome)
    row:getChildById('preco'):setText(fmt(pr.preco) .. ' fichas')
    row:getChildById('trocar').onClick = function() send('TROCAR|' .. pr.idx) end
  end
end

local function pararRolos(res, ganho)
  local tempos = {500, 900, 1300}
  for i = 1, 3 do
    scheduleEvent(function()
      if not janela then return end
      local r = janela:recursiveGetChildById('rolo' .. i)
      if not r then return end
      r.parado = true
      desenhar(r:getChildById('simbolo'), cfg.simbolos[res[i]])
      if i == 3 then
        girando = false
        if giroEvento then removeEvent(giroEvento) giroEvento = nil end
        travarApostas(false)
        local lbl = janela:recursiveGetChildById('resultado')
        if ganho > 0 then
          lbl:setText('Voce ganhou ' .. fmt(ganho) .. ' fichas!')
          lbl:setColor('#6bd36b')
        else
          lbl:setText('Nao foi dessa vez...')
          lbl:setColor('#9fb3cf')
        end
        atualizarSaldo()
      end
    end, tempos[i])
  end
end

local function onOpcode(protocol, opcode, buffer)
  if not janela then return end
  local f = split(buffer, '|')
  if f[1] == 'INIT' then
    cfg.preco = tonumber(f[2]) or 0
    cfg.pacotes, cfg.apostas, cfg.simbolos, cfg.premios = {}, {}, {}, {}
    for _, v in ipairs(split(f[3], ',')) do if tonumber(v) then cfg.pacotes[#cfg.pacotes + 1] = tonumber(v) end end
    for _, v in ipairs(split(f[4], ',')) do if tonumber(v) then cfg.apostas[#cfg.apostas + 1] = tonumber(v) end end
    for _, b in ipairs(split(f[5], ';')) do
      local c = split(b, '~')
      if c[1] ~= '' then cfg.simbolos[#cfg.simbolos + 1] = {id = c[1], tipo = c[2], valor = c[3], paga = tonumber(c[4]) or 0} end
    end
    for _, b in ipairs(split(f[6], ';')) do
      local c = split(b, '~')
      if c[1] ~= '' then
        cfg.premios[#cfg.premios + 1] = {idx = tonumber(c[1]), tipo = c[2], valor = c[3], nome = c[4], preco = tonumber(c[5]) or 0}
      end
    end
    local fr = split(f[7] or '', ',')
    cfg.fruta = {tonumber(fr[1]) or 1, tonumber(fr[2]) or 3}
    girando = false
    montar()
    trocarAba('caca')
    avisar('Escolha a aposta e boa sorte!')
    janela:show() janela:raise() janela:focus()
  elseif f[1] == 'SALDO' then
    fichas, dinheiro = tonumber(f[2]) or 0, tonumber(f[3]) or 0
    if not girando then atualizarSaldo() end
  elseif f[1] == 'GIRO' then
    janela.respostaGiro = true
    local r = split(f[2], ',')
    local res = {tonumber(r[1]) or 1, tonumber(r[2]) or 1, tonumber(r[3]) or 1}
    fichas = tonumber(f[4]) or fichas
    pararRolos(res, tonumber(f[3]) or 0)
  elseif f[1] == 'AVISO' then
    local erro = (f[2] or ''):find('Faltam') or (f[2] or ''):find('insuficiente') or (f[2] or ''):find('nao ')
    avisar(f[2], erro and '#ff8080' or '#6bd36b')
    if girando and (f[2] or ''):find('fichas suficientes') then
      girando = false
      if giroEvento then removeEvent(giroEvento) giroEvento = nil end
      travarApostas(false)
    end
  end
end

local function onGameEnd() hide() end

function init()
  janela = g_ui.displayUI('cassino')
  janela:hide()
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(g_game, {onGameEnd = onGameEnd})
end

function terminate()
  disconnect(g_game, {onGameEnd = onGameEnd})
  pcall(function() ProtocolGame.unregisterExtendedOpcode(OPCODE) end)
  if giroEvento then removeEvent(giroEvento) giroEvento = nil end
  if janela then janela:destroy() janela = nil end
end
