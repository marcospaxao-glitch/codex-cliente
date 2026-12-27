CharacterList = { }

-- private variables
local charactersWindow
local loadBox
local characterList
local errorBox
local waitingWindow
local updateWaitEvent
local resendWaitEvent
local loginEvent

-- private functions
local function tryLogin(charInfo, tries)
  tries = tries or 1

  if tries > 50 then
    return
  end

  if g_game.isOnline() then
    if tries == 1 then
      g_game.safeLogout()
    end
    loginEvent = scheduleEvent(function() tryLogin(charInfo, tries+1) end, 100)
    return
  end

  CharacterList.hide()

  g_game.loginWorld(G.account, G.password, charInfo.worldName, charInfo.worldHost, charInfo.worldPort, charInfo.characterName, G.authenticatorToken, G.sessionKey)

  loadBox = displayCancelBox(tr('Please wait'), tr('Connecting to game server...'))
  connect(loadBox, { onCancel = function()
                                  loadBox = nil
                                  g_game.cancelLogin()
                                  CharacterList.show()
                                end })

  -- save last used character
  g_settings.set('last-used-character', charInfo.characterName)
  g_settings.set('last-used-world', charInfo.worldName)
end

local function updateWait(timeStart, timeEnd)
  if waitingWindow then
    local time = g_clock.seconds()
    if time <= timeEnd then
      local percent = ((time - timeStart) / (timeEnd - timeStart)) * 100
      local timeStr = string.format("%.0f", timeEnd - time)

      local progressBar = waitingWindow:getChildById('progressBar')
      progressBar:setPercent(percent)

      local label = waitingWindow:getChildById('timeLabel')
      label:setText(tr('Trying to reconnect in %s seconds.', timeStr))

      updateWaitEvent = scheduleEvent(function() updateWait(timeStart, timeEnd) end, 1000 * progressBar:getPercentPixels() / 100 * (timeEnd - timeStart))
      return true
    end
  end

  if updateWaitEvent then
    updateWaitEvent:cancel()
    updateWaitEvent = nil
  end
end

local function resendWait()
  if waitingWindow then
    waitingWindow:destroy()
    waitingWindow = nil

    if updateWaitEvent then
      updateWaitEvent:cancel()
      updateWaitEvent = nil
    end

    if charactersWindow then
      local selected = characterList:getFocusedChild()
      if selected then
        local charInfo = { worldHost = selected.worldHost,
                           worldPort = selected.worldPort,
                           worldName = selected.worldName,
                           characterName = selected.characterName }
        tryLogin(charInfo)
      end
    end
  end
end

local function onLoginWait(message, time)
  CharacterList.destroyLoadBox()

  waitingWindow = g_ui.displayUI('waitinglist')

  local label = waitingWindow:getChildById('infoLabel')
  label:setText(message)

  updateWaitEvent = scheduleEvent(function() updateWait(g_clock.seconds(), g_clock.seconds() + time) end, 0)
  resendWaitEvent = scheduleEvent(resendWait, time * 1000)
end

function onGameLoginError(message)
  CharacterList.destroyLoadBox()
  errorBox = displayErrorBox(tr("Login Error"), message)
  errorBox.onOk = function()
    errorBox = nil
    CharacterList.showAgain()
  end
end

function onGameLoginToken(unknown)
  CharacterList.destroyLoadBox()
  -- TODO: make it possible to enter a new token here / prompt token
  errorBox = displayErrorBox(tr("Two-Factor Authentification"), 'A new authentification token is required.\nPlease login again.')
  errorBox.onOk = function()
    errorBox = nil
    EnterGame.show()
  end
end

function onGameConnectionError(message, code)
  CharacterList.destroyLoadBox()
  local text = translateNetworkError(code, g_game.getProtocolGame() and g_game.getProtocolGame():isConnecting(), message)
  errorBox = displayErrorBox(tr("Connection Error"), text)
  errorBox.onOk = function()
    errorBox = nil
    CharacterList.showAgain()
  end
end

function onGameUpdateNeeded(signature)
  CharacterList.destroyLoadBox()
  errorBox = displayErrorBox(tr("Update needed"), tr('Enter with your account again to update your client.'))
  errorBox.onOk = function()
    errorBox = nil
    CharacterList.showAgain()
  end
end

-- ============================================================
-- Cartoes dos personagens: o login do jogo so manda nome e mundo,
-- entao level, roupa, profissao e cla vem do site
-- (codex_api/chars.php, informacoes publicas).
-- ============================================================
local PROFESSIONS = { [1] = 'Engenheiro', [2] = 'Pescador', [3] = 'Aventureiro', [4] = 'Estilista' }
local infoRequest = nil

local function urlEncode(text)
  return (text:gsub('[^%w%-_%.~,]', function(c) return string.format('%%%02X', string.byte(c)) end))
end

local function parseSite(url)
  url = url or ''
  local host, port, path = url:match('^https?://([^/:]+):?(%d*)(/?.*)$')
  if not host then return nil end
  if path == '' then path = '/' end
  if path:sub(-1) ~= '/' then path = path .. '/' end
  return host, tonumber(port) or 80, path
end

local BADGES = {
  'Boulder', 'Cascade', 'Thunder', 'Rainbow', 'Soul', 'Marsh', 'Volcano', 'Earth',
  'Zephyr', 'Hive', 'Plain', 'Fog', 'Storm', 'Mineral', 'Glacier', 'Rising'
}
local PORTRAIT_PATH = '/modules/game_pokemonbar/bar_icon/'

local function portraitOf(name)
  local low = (name or ''):lower()
  local path = PORTRAIT_PATH .. low .. '.png'
  if g_resources.fileExists(path) then return path end
  if low:sub(1, 5) == 'mega ' then
    path = PORTRAIT_PATH .. low:sub(6):gsub(' [xy]$', '') .. '.png'
    if g_resources.fileExists(path) then return path end
  end
  if low:sub(1, 6) == 'shiny ' then
    path = PORTRAIT_PATH .. low:sub(7) .. '.png'
    if g_resources.fileExists(path) then return path end
  end
  return ''
end

local function quando(t)
  t = tonumber(t) or 0
  if t <= 0 then return 'nunca' end
  local hoje = os.date('%d/%m/%Y')
  local dia = os.date('%d/%m/%Y', t)
  if dia == hoje then return 'hoje, ' .. os.date('%H:%M', t) end
  if dia == os.date('%d/%m/%Y', os.time() - 86400) then return 'ontem, ' .. os.date('%H:%M', t) end
  return dia
end

local function tempoJogado(s)
  s = tonumber(s) or 0
  if s < 3600 then return math.floor(s / 60) .. ' min' end
  return math.floor(s / 3600) .. ' h'
end

local function bitOn(mask, i)
  return math.floor(mask / (2 ^ i)) % 2 == 1
end

local function setStat(win, id, caption, value)
  local w = win:recursiveGetChildById(id)
  if not w then return end
  w:getChildById('caption'):setText(caption)
  w:getChildById('value'):setText(value)
end

-- painel da direita com o personagem selecionado
function CharacterList.mostrar(widget)
  if not charactersWindow or not widget or widget:isDestroyed() then return end
  local info = widget.info or {}
  local win = charactersWindow
  local big = win:recursiveGetChildById('bigOutfit')
  local initial = win:recursiveGetChildById('bigInitial')
  if info.outfit then
    big:setOutfit(info.outfit)
    big:setVisible(true)
    initial:setVisible(false)
  else
    big:setVisible(false)
    initial:setText((widget.characterName or '?'):sub(1, 1):upper())
    initial:setVisible(true)
  end
  win:recursiveGetChildById('detName'):setText(widget.characterName or '')
  win:recursiveGetChildById('detTemplo'):setText(info.templo and info.templo ~= '' and ('Templo: ' .. info.templo) or '')
  setStat(win, 'statLevel', 'Level', info.level and tostring(info.level) or '-')
  setStat(win, 'statProf', 'Profissao', info.prof or '-')
  setStat(win, 'statCla', 'Cla', info.clan and info.clan ~= '' and info.clan or 'Sem cla')

  local equipe = win:recursiveGetChildById('equipe')
  equipe:destroyChildren()
  local team = info.team or {}
  for slot = 1, 6 do
    local cell = g_ui.createWidget('CCTeamSlot', equipe)
    local poke = team[slot]
    if poke then
      cell:getChildById('img'):setImageSource(portraitOf(poke.name))
      cell:setTooltip(poke.name .. ' (nivel ' .. poke.level .. ')')
      if slot == 1 then cell:setBorderColor('#f2c400') end
    end
  end

  local mask = tonumber(info.badges) or 0
  local regioes = {{'kanto', 0}, {'johto', 8}}
  for _, r in ipairs(regioes) do
    local box = win:recursiveGetChildById(r[1])
    box:destroyChildren()
    for i = 0, 7 do
      local dot = g_ui.createWidget('CCDot', box)
      local tem = bitOn(mask, r[2] + i)
      dot:setOn(tem)
      dot:setTooltip(BADGES[r[2] + i + 1] .. ' Badge' .. (tem and '' or ' (falta)'))
    end
  end
  local nK, nJ = 0, 0
  for i = 0, 7 do
    if bitOn(mask, i) then nK = nK + 1 end
    if bitOn(mask, 8 + i) then nJ = nJ + 1 end
  end
  win:recursiveGetChildById('kantoLabel'):setText('Kanto')
  win:recursiveGetChildById('insigniasCaption'):setText('Insignias  ' .. (nK + nJ) .. '/16')

  local partes = {}
  if info.lastlogin then partes[#partes + 1] = 'Ultimo acesso: ' .. quando(info.lastlogin) end
  if info.played and info.played > 0 then partes[#partes + 1] = 'Tempo jogado: ' .. tempoJogado(info.played) end
  win:recursiveGetChildById('infoLabel'):setText(table.concat(partes, '   -   '))
end

local function applyInfo(list, body)
  if not list or list:isDestroyed() then return end
  local byName = {}
  for _, widget in ipairs(list:getChildren()) do
    if widget.characterName then byName[widget.characterName:lower()] = widget end
  end
  for line in (body .. '\n'):gmatch('(.-)\n') do
    local f = {}
    for field in (line .. '|'):gmatch('(.-)|') do f[#f + 1] = field end
    local widget = f[1] and byName[f[1]:lower()]
    if widget and not widget:isDestroyed() then
      local info = {}
      info.level = tonumber(f[2]) or 0
      local looktype = tonumber(f[3]) or 0
      if looktype > 0 then
        info.outfit = { type = looktype, head = tonumber(f[4]) or 0, body = tonumber(f[5]) or 0,
                        legs = tonumber(f[6]) or 0, feet = tonumber(f[7]) or 0, addons = tonumber(f[8]) or 0 }
        local creature = widget:getChildById('outfitView')
        creature:setOutfit(info.outfit)
        creature:setVisible(true)
        widget:getChildById('initial'):setVisible(false)
      end
      info.prof = PROFESSIONS[tonumber(f[9]) or 0] or 'Sem profissao'
      info.clan = f[10] or ''
      info.lastlogin = tonumber(f[11])
      info.played = tonumber(f[12])
      info.templo = f[13] or ''
      info.badges = tonumber(f[14]) or 0
      info.team = {}
      for nome, nivel in (f[15] or ''):gmatch('([^:;]+):(%d+)') do
        info.team[#info.team + 1] = { name = nome, level = tonumber(nivel) or 1 }
      end
      widget.info = info
      widget:getChildById('levelLabel'):setText('Nv ' .. info.level .. '  -  ' .. info.prof)
      widget:getChildById('profLabel'):setText(info.prof)
      widget:getChildById('clanLabel'):setText(info.clan ~= '' and ('Cla: ' .. info.clan) or 'Sem cla')
      if widget:isFocused() then CharacterList.mostrar(widget) end
    end
  end
end

local function loadCardInfo(list, characters)
  -- CODEX (Redemption): usa o HTTP nativo do cliente (HTTP.get) no lugar do antigo ProtocolHttp
  infoRequest = nil
  if not EnterGame or not EnterGame.getSiteUrl or not HTTP or not g_http then
    g_logger.warning('[codex] cartoes dos personagens: HTTP indisponivel')
    return
  end
  local site = EnterGame.getSiteUrl() or ''
  if site == '' or #characters == 0 then return end
  if site:sub(-1) ~= '/' then site = site .. '/' end

  local names = {}
  for i, info in ipairs(characters) do
    if i > 20 then break end
    names[#names + 1] = info.name
  end

  -- no navegador pede no proprio site que abriu a pagina (funciona com e sem www)
  local base = site
  if g_platform.isBrowser and g_platform.isBrowser() then base = '/' end

  local pedido = {}
  infoRequest = pedido
  local antigo = HTTP.timeout
  HTTP.timeout = 10
  local ok, erro = pcall(function()
    HTTP.get(base .. 'codex_api/chars.php?names=' .. urlEncode(table.concat(names, ',')), function(data, err)
      if infoRequest ~= pedido then return end
      infoRequest = nil
      if err then g_logger.warning('[codex] cartoes dos personagens: ' .. tostring(err)) return end
      if data and data ~= '' then applyInfo(list, data) end
    end)
  end)
  HTTP.timeout = antigo
  if not ok then
    infoRequest = nil
    g_logger.warning('[codex] cartoes dos personagens: ' .. tostring(erro))
  end
end

-- public functions
function CharacterList.init()
  connect(g_game, { onLoginError = onGameLoginError })
  connect(g_game, { onLoginToken = onGameLoginToken })
  connect(g_game, { onUpdateNeeded = onGameUpdateNeeded })
  connect(g_game, { onConnectionError = onGameConnectionError })
  connect(g_game, { onGameStart = CharacterList.destroyLoadBox })
  connect(g_game, { onLoginWait = onLoginWait })
  connect(g_game, { onGameEnd = CharacterList.showAgain })

  if G.characters then
    CharacterList.create(G.characters, G.characterAccount)
  end
end

function CharacterList.terminate()
  disconnect(g_game, { onLoginError = onGameLoginError })
  disconnect(g_game, { onLoginToken = onGameLoginToken })
  disconnect(g_game, { onUpdateNeeded = onGameUpdateNeeded })
  disconnect(g_game, { onConnectionError = onGameConnectionError })
  disconnect(g_game, { onGameStart = CharacterList.destroyLoadBox })
  disconnect(g_game, { onLoginWait = onLoginWait })
  disconnect(g_game, { onGameEnd = CharacterList.showAgain })

  if charactersWindow then
    characterList = nil
    charactersWindow:destroy()
    charactersWindow = nil
  end

  if loadBox then
    g_game.cancelLogin()
    loadBox:destroy()
    loadBox = nil
  end

  if waitingWindow then
    waitingWindow:destroy()
    waitingWindow = nil
  end

  if updateWaitEvent then
    removeEvent(updateWaitEvent)
    updateWaitEvent = nil
  end

  if resendWaitEvent then
    removeEvent(resendWaitEvent)
    resendWaitEvent = nil
  end

  if loginEvent then
    removeEvent(loginEvent)
    loginEvent = nil
  end

  CharacterList = nil
end

function CharacterList.create(characters, account, otui)
  if not otui then otui = 'characterlist' end

  if charactersWindow then
    charactersWindow:destroy()
  end

  charactersWindow = g_ui.displayUI(otui)
  characterList = charactersWindow:getChildById('characters')

  -- characters
  G.characters = characters
  G.characterAccount = account

  characterList:destroyChildren()
  local accountStatusLabel = charactersWindow:getChildById('accountStatusLabel')

  local focusLabel
  for i,characterInfo in ipairs(characters) do
    local widget = g_ui.createWidget('CharacterWidget', characterList)
    for key,value in pairs(characterInfo) do
      local subWidget = widget:getChildById(key)
      if subWidget then
        if key == 'outfit' then -- it's an exception
          subWidget:setOutfit(value)
        else
          local text = value
          if subWidget.baseText and subWidget.baseTranslate then
            text = tr(subWidget.baseText, text)
          elseif subWidget.baseText then
            text = string.format(subWidget.baseText, text)
          end
          subWidget:setText(text)
        end
      end
    end

    -- these are used by login
    widget.characterName = characterInfo.name
    widget.worldName = characterInfo.worldName
    widget.worldHost = characterInfo.worldIp
    widget.worldPort = characterInfo.worldPort

    connect(widget, { onDoubleClick = function () CharacterList.doLogin() return true end } )
    connect(widget, { onFocusChange = function(self, focused) if focused then CharacterList.mostrar(self) end end })
    if g_settings.get('last-used-character') == characterInfo.name then
      widget:getChildById('ultimo'):setVisible(true)
      widget:getChildById('ultimo'):setTooltip('Ultimo personagem usado')
    end
    widget:getChildById('initial'):setText((characterInfo.name or '?'):sub(1, 1):upper())

    if i == 1 or (g_settings.get('last-used-character') == widget.characterName and g_settings.get('last-used-world') == widget.worldName) then
      focusLabel = widget
    end
  end

  local countLabel = charactersWindow:getChildById('countLabel')
  if countLabel then countLabel:setText(#characters .. (#characters == 1 and ' personagem' or ' personagens')) end

  loadCardInfo(characterList, characters)

  if focusLabel then
    characterList:focusChild(focusLabel, KeyboardFocusReason)
    CharacterList.mostrar(focusLabel)
    addEvent(function() characterList:ensureChildVisible(focusLabel) end)
  end

  -- account
  local status = ''
  if account.status == AccountStatus.Frozen then
    status = tr(' (Frozen)')
  elseif account.status == AccountStatus.Suspended then
    status = tr(' (Suspended)')
  end

  if account.subStatus == SubscriptionStatus.Free then
    accountStatusLabel:setText(('%s%s'):format('Gratuita', status))
  elseif account.subStatus == SubscriptionStatus.Premium then
    if account.premDays == 0 or account.premDays == 65535 then
      accountStatusLabel:setText(('%s%s'):format('Premium', status))
    else
      accountStatusLabel:setText(('%s%s'):format('Premium (' .. account.premDays .. ' dias)', status))
    end
  end

  if account.premDays > 0 and account.premDays <= 7 then
    accountStatusLabel:setOn(true)
  else
    accountStatusLabel:setOn(false)
  end

  CharacterList.layoutCelular(#characters)
end

-- CODEX celular em pe: a janela (720 de largura) passava das bordas.
-- Lista de personagens em cima, ocupando a largura; detalhe embaixo.
-- Tela estreita: os quadros (Level, Profissao, Cla) descem para baixo da foto.
local celularGeometria = false
function CharacterList.layoutCelular(qtd)
  if not charactersWindow then return end
  if not (type(codexCelular) == 'function' and codexCelular()) then return end
  if not celularGeometria then
    celularGeometria = true
    connect(rootWidget, { onGeometryChange = function()
      if charactersWindow and G.characters and not g_game.isOnline() then
        scheduleEvent(function() pcall(CharacterList.layoutCelular, #G.characters) end, 50)
      end
    end })
  end
  local W, H = rootWidget:getWidth(), rootWidget:getHeight()
  if H <= W or W >= 740 then return end -- deitado: o layout normal cabe
  qtd = math.max(1, qtd or 1)
  local w = charactersWindow
  local function filho(id) return w:getChildById(id) end
  local function ancorar(widget, regras)
    if not widget then return end
    widget:breakAnchors()
    for _, r in ipairs(regras) do widget:addAnchor(r[1], r[2], r[3]) end
    return widget
  end
  local largura = W - 12
  local estreita = largura < 500
  local altLista = math.min(qtd * 48 + (qtd - 1) * 6, 162)
  local altDetalhe = estreita and 380 or 250
  w:breakAnchors()
  w:addAnchor(AnchorHorizontalCenter, 'parent', AnchorHorizontalCenter)
  w:addAnchor(AnchorVerticalCenter, 'parent', AnchorVerticalCenter)
  w:setSize({ width = largura, height = math.min(H - 16, 48 + altLista + 8 + 28 + 12 + altDetalhe + 10 + 1 + 10 + 36 + 14) })

  local lista = ancorar(filho('characters'), { { AnchorTop, 'parent', AnchorTop }, { AnchorLeft, 'parent', AnchorLeft }, { AnchorRight, 'parent', AnchorRight } })
  lista:setHeight(altLista)
  lista:setWidth(largura - 28 - 16)
  lista:setMarginRight(16)
  lista:setMarginBottom(0)
  local criar = ancorar(filho('createButton'), { { AnchorTop, 'characters', AnchorBottom }, { AnchorLeft, 'parent', AnchorLeft }, { AnchorRight, 'parent', AnchorRight } })
  criar:setMarginTop(8)
  criar:setMarginBottom(0)
  if filho('divisor') then filho('divisor'):hide() end
  local det = ancorar(filho('detalhe'), { { AnchorTop, 'createButton', AnchorBottom }, { AnchorLeft, 'parent', AnchorLeft }, { AnchorRight, 'parent', AnchorRight }, { AnchorBottom, 'separator', AnchorTop } })
  det:setMarginTop(12)
  det:setMarginLeft(0)
  if estreita and det then
    local nivel = det:getChildById('statLevel')
    nivel:breakAnchors()
    nivel:addAnchor(AnchorTop, 'detTemplo', AnchorBottom)
    nivel:addAnchor(AnchorLeft, 'parent', AnchorLeft)
    nivel:setMarginTop(12)
    nivel:setMarginLeft(0)
    for _, id in ipairs({ 'statProf', 'statCla' }) do
      local st = det:getChildById(id)
      if st then st:addAnchor(AnchorTop, 'statLevel', AnchorTop) end
    end
    -- palco e nome no meio, em cima
    local palco = det:getChildById('palco')
    palco:breakAnchors()
    palco:addAnchor(AnchorTop, 'parent', AnchorTop)
    palco:addAnchor(AnchorHorizontalCenter, 'parent', AnchorHorizontalCenter)
  end
end

function CharacterList.destroy()
  CharacterList.hide(true)

  if charactersWindow then
    characterList = nil
    charactersWindow:destroy()
    charactersWindow = nil
  end
end

function CharacterList.show()
  if loadBox or errorBox or not charactersWindow then return end
  charactersWindow:show()
  charactersWindow:raise()
  charactersWindow:focus()
end

function CharacterList.hide(showLogin)
  showLogin = showLogin or false
  charactersWindow:hide()

  if showLogin and EnterGame and not g_game.isOnline() then
    EnterGame.show()
  end
end

function CharacterList.showAgain()
  if characterList and characterList:hasChildren() then
    CharacterList.show()
  end
end

function CharacterList.isVisible()
  if charactersWindow and charactersWindow:isVisible() then
    return true
  end
  return false
end

function CharacterList.doLogin()
  local selected = characterList:getFocusedChild()
  if selected then
    local charInfo = { worldHost = selected.worldHost,
                       worldPort = selected.worldPort,
                       worldName = selected.worldName,
                       characterName = selected.characterName }
    charactersWindow:hide()
    if loginEvent then
      removeEvent(loginEvent)
      loginEvent = nil
    end
    tryLogin(charInfo)
  else
    displayErrorBox(tr('Error'), tr('You must select a character to login!'))
  end
end

function CharacterList.criarPersonagem()
  local site = EnterGame and EnterGame.getSiteUrl and EnterGame.getSiteUrl() or ''
  if site == '' then
    displayInfoBox('Criar personagem', 'Crie o personagem pelo site do Codex.')
    return
  end
  if site:sub(-1) ~= '/' then site = site .. '/' end
  g_platform.openUrl(site .. 'createcharacter.php')
end

function CharacterList.destroyLoadBox()
  if loadBox then
    loadBox:destroy()
    loadBox = nil
  end
end

function CharacterList.cancelWait()
  if waitingWindow then
    waitingWindow:destroy()
    waitingWindow = nil
  end

  if updateWaitEvent then
    removeEvent(updateWaitEvent)
    updateWaitEvent = nil
  end

  if resendWaitEvent then
    removeEvent(resendWaitEvent)
    resendWaitEvent = nil
  end

  CharacterList.destroyLoadBox()
  CharacterList.showAgain()
end
