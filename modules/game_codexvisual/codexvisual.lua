-- ============================================================
-- CODEX - VISUAIS NO PERSONAGEM (opcode 134)
-- O servidor diz quais pecas (asas, chapeu...) cada jogador usa e o
-- cliente desenha com o sistema "paperdoll" por cima/baixo do outfit.
--   R|id:looktype:frente(NLSO):ordem|...   registra as pecas
--   V|creatureId|id,id,...                  pecas de um jogador
--   J|C:n:nome:usando|P:id:cat:livre:idCliente:nome|...  janela
-- ============================================================
local OPCODE = 134
local HOTKEY = 'Ctrl+Shift+V'

local registrados = {}   -- [id] = true
local estados = {}       -- [creatureId] = {id, id}
local janela = nil
local topButton = nil
local cats, pecas = {}, {}
local catAtual = 1

local function send(t)
  local p = g_game.getProtocolGame()
  if p then p:sendExtendedOpcode(OPCODE, t) end
end

local function temPaperdoll()
  return g_paperdolls ~= nil and Creature.attachPaperdoll ~= nil
end

-- ---------------- pecas no mapa ----------------
local function registrar(campos)
  if not temPaperdoll() then return end
  local mudou = {}
  for _, c in ipairs(campos) do
    local id, look, frente, ordem = c:match('^(%d+):(%d+):([01]+):(%d+)$')
    id, look = tonumber(id), tonumber(look)
    local assinatura = c
    if id and look and registrados[id] ~= assinatura then
      -- a peca ja pode estar registrada (outro login, ou o servidor mudou a "frente"):
      -- reaproveita e atualiza, em vez de ignorar
      local pd = nil
      if registrados[id] then pd = g_paperdolls.getById(id) end
      if not pd then pd = g_paperdolls.register(id, look) end
      if not pd then pd = g_paperdolls.getById(id) end -- modulo recarregado: ja existia no cliente
      if pd then
        pd:setPriority(tonumber(ordem) or 1)
        for d = 0, 3 do pd:setOnTopByDir(d, frente:sub(d + 1, d + 1) == '1') end
        pd:setCanDrawOnUI(true)
        if registrados[id] then mudou[id] = true end
      end
      registrados[id] = assinatura
    end
  end
  -- quem ja estava com a peca recebe a copia nova (com a frente/atras atualizada)
  if next(mudou) then
    for cid in pairs(estados) do
      local criatura = g_map.getCreatureById(cid)
      if criatura then
        for id in pairs(mudou) do
          if criatura:getPaperdollById(id) then
            criatura:detachPaperdollById(id)
            local base = g_paperdolls.getById(id)
            if base then criatura:attachPaperdoll(base:clone()) end
          end
        end
      end
    end
  end
end

local function aplicar(cid)
  if not temPaperdoll() then return end
  local criatura = g_map.getCreatureById(cid)
  if not criatura then return end
  local quer = {}
  for _, id in ipairs(estados[cid] or {}) do quer[id] = true end
  for _, pd in ipairs(criatura:getPaperdolls() or {}) do
    local id = pd:getId()
    if registrados[id] and not quer[id] then criatura:detachPaperdollById(id) end
  end
  for id in pairs(quer) do
    if registrados[id] and not criatura:getPaperdollById(id) then
      local base = g_paperdolls.getById(id)
      if base then criatura:attachPaperdoll(base:clone()) end
    end
  end
end

local function onAppear(criatura)
  if estados[criatura:getId()] then aplicar(criatura:getId()) end
end

-- ---------------- janela ----------------
function hide()
  if janela then janela:hide() end
  if topButton then topButton:setOn(false) end
end

local function desenhar()
  if not janela then return end
  local barra = janela:getChildById('cats')
  barra:destroyChildren()
  for i, c in ipairs(cats) do
    local b = g_ui.createWidget('VisualCat', barra)
    b:setText(c.nome)
    b:setWidth(math.max(60, math.floor((barra:getWidth() - 4 * (#cats - 1)) / math.max(1, #cats))))
    b:setOn(i == catAtual)
    b.onClick = function() catAtual = i desenhar() end
  end
  local lista = janela:getChildById('lista')
  lista:destroyChildren()
  local usando = cats[catAtual] and cats[catAtual].usando or 0
  local n = 0
  for _, p in ipairs(pecas) do
    if p.cat == catAtual then
      n = n + 1
      local l = g_ui.createWidget('VisualLinha', lista)
      l:getChildById('nome'):setText(p.nome)
      local est, acao = l:getChildById('estado'), l:getChildById('acao')
      if not p.livre then
        est:setText('Bloqueado') est:setColor('#6f86a8')
        acao:setText('Usar') acao:setEnabled(false)
      elseif p.id == usando then
        est:setText('Usando') est:setColor('#5fd35f')
        l:setOn(true)
        acao:setText('Tirar')
        acao.onClick = function() send('TIRAR|' .. catAtual) end
      else
        est:setText('Disponivel') est:setColor('#dce8f5')
        acao:setText('Usar')
        acao.onClick = function() send('USAR|' .. p.id) end
      end
    end
  end
  if n == 0 then
    local v = g_ui.createWidget('VisualVazio', lista)
    v:setText('Nenhum visual deste tipo ainda.')
  end
  janela:getChildById('rodape'):getChildById('tirar'):setEnabled(usando > 0)
  local previa = janela:recursiveGetChildById('previa')
  local eu = g_game.getLocalPlayer()
  if eu then previa:setCreature(eu) end
end

local function abrirJanela(campos)
  cats, pecas = {}, {}
  for _, c in ipairs(campos) do
    local tipo = c:sub(1, 1)
    if tipo == 'C' then
      local i, nome, usando = c:match('^C:(%d+):([^:]*):(%d+)$')
      if i then cats[tonumber(i)] = {nome = nome, usando = tonumber(usando)} end
    elseif tipo == 'P' then
      local id, cat, livre, _, nome = c:match('^P:(%d+):(%d+):([01]):(%d+):(.*)$')
      if id then pecas[#pecas + 1] = {id = tonumber(id), cat = tonumber(cat), livre = livre == '1', nome = nome} end
    end
  end
  table.sort(pecas, function(a, b) if a.livre ~= b.livre then return a.livre end return a.nome < b.nome end)
  if not cats[catAtual] then catAtual = 1 end
  janela:show() janela:raise() janela:focus()
  if topButton then topButton:setOn(true) end
  desenhar()
end

function toggle()
  if janela and janela:isVisible() then hide() else send('ABRIR') end
end

-- ---------------- opcode ----------------
local function onOpcode(protocol, opcode, buffer)
  buffer = tostring(buffer or '')
  local campos = {}
  for c in (buffer .. '|'):gmatch('(.-)|') do campos[#campos + 1] = c end
  local tipo = table.remove(campos, 1)
  if tipo == 'R' then
    registrar(campos)
    for cid in pairs(estados) do aplicar(cid) end
  elseif tipo == 'V' then
    local cid = tonumber(campos[1])
    if not cid then return end
    local ids = {}
    for id in (campos[2] or ''):gmatch('%d+') do ids[#ids + 1] = tonumber(id) end
    estados[cid] = ids
    aplicar(cid)
  elseif tipo == 'J' then
    abrirJanela(campos)
  end
end

local function onGameEnd()
  estados = {}
  hide()
end

function init()
  janela = g_ui.displayUI('codexvisual')
  janela:hide()
  ProtocolGame.registerExtendedOpcode(OPCODE, onOpcode)
  connect(Creature, { onAppear = onAppear })
  connect(g_game, { onGameEnd = onGameEnd })
  janela:getChildById('rodape'):getChildById('tirar').onClick = function() send('TIRAR|' .. catAtual) end
  g_keyboard.bindKeyDown(HOTKEY, toggle)
  local ok, button = pcall(function()
    return modules.client_topmenu.addRightGameToggleButton('codexVisualButton',
      'Visuais (' .. HOTKEY .. ')', '/images/topbuttons/codex/visual', toggle)
  end)
  if ok then topButton = button end
  if not temPaperdoll() then g_logger.warning('[visuais] este cliente nao tem o sistema de paperdoll') end
end

function terminate()
  ProtocolGame.unregisterExtendedOpcode(OPCODE)
  disconnect(Creature, { onAppear = onAppear })
  disconnect(g_game, { onGameEnd = onGameEnd })
  g_keyboard.unbindKeyDown(HOTKEY)
  if topButton then topButton:destroy() topButton = nil end
  if janela then janela:destroy() janela = nil end
end
