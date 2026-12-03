-- Connects a tournament cabinet to the venue's control room and runs the
-- commands it sends. Everything a tournament needs lives in this module and in
-- Modules/Tournament/: the theme's own files and SyncStart are untouched, and
-- without Save/TournamentCabinet.ini nothing here runs.
--
--   [TournamentCabinet]
--   Host=192.168.1.20
--   Port=3003
--   Key=<the venue's cabinet key>
--
-- Host must also be in HttpAllowHosts in Preferences.ini.
--
-- The cabinet says who it is with its id and the venue's cabinet key, then
-- reports the lobby the control room put it in, its screen and the players on
-- its pads. The control room matches those names with the players SyncStart
-- lists. Each command answers "applied", "queued" (it acts later, usually on
-- song select) or "failed" with a reason.
--
-- Every file in Modules/Tournament/ is called with the shared `tournament`
-- table and returns any of:
--
--   commands = { [name] = function(payload) return status, message end }
--   side     = function(player) return { fields added to that side's report } end
--   screens  = { [ScreenName] = actor }, as a module returns

local CONFIG_PATH = "Save/TournamentCabinet.ini"
local CABINET_ID_PATH = "Save/CabinetId.txt"
local CABINET_ID_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
local CABINET_ID_LENGTH = 4
local PARTS = THEME:GetCurrentThemeDirectory() .. "Modules/Tournament/"

local ReadText = function(path)
	local file = RageFileUtil.CreateRageFile()
	local text = nil
	if file:Open(path, 1) then
		text = file:Read()
		file:Close()
	else
		file:ClearError()
	end
	file:destroy()
	return text
end

-- Read as text: IniFile would turn a key made of digits into a number.
local ReadConfig = function()
	local values = {}
	for line in (ReadText(CONFIG_PATH) or ""):gmatch("[^\r\n]+") do
		local name, value = line:match("^%s*(%w+)%s*=%s*(.-)%s*$")
		if name then
			values[name] = value
		end
	end
	if values.Host and values.Host ~= "" and values.Key and values.Key ~= "" then
		return { host = values.Host, port = tonumber(values.Port) or 3003, key = values.Key }
	end
	if next(values) ~= nil then
		Warn("[TournamentModule] " .. CONFIG_PATH .. " needs Host and Key")
	end
	return nil
end

local config = ReadConfig()
if config == nil then
	return {}
end

-- Stored as plain text for the same reason: an id such as 2345 stays a string.
local CabinetId = function()
	local id = (ReadText(CABINET_ID_PATH) or ""):match("^%s*([A-Z2-9]+)%s*$")
	if id ~= nil and #id == CABINET_ID_LENGTH then
		return id
	end

	-- Cabinets booted in the same second still differ by their uptime in milliseconds.
	math.randomseed(Year() * 31622400 + DayOfYear() * 86400 + Hour() * 3600 + Minute() * 60 + Second() + math.floor(GetTimeSinceStart() * 1000))
	local characters = {}
	for i = 1, CABINET_ID_LENGTH do
		local index = math.random(1, #CABINET_ID_ALPHABET)
		characters[i] = CABINET_ID_ALPHABET:sub(index, index)
	end
	id = table.concat(characters)

	local file = RageFileUtil.CreateRageFile()
	if file:Open(CABINET_ID_PATH, 2) then
		file:Write(id)
		file:Close()
	else
		Warn("[TournamentModule] Cannot store the cabinet id: " .. file:GetError())
		file:ClearError()
	end
	file:destroy()
	return id
end

local tournament = {
	cabinetId = CabinetId(),
	-- The control room's lobby this cabinet belongs to, set by ConnectLobby. The
	-- cabinet may be out of it on SyncStart while nobody is seated on its pads.
	lobbyCode = nil,
}

tournament.TopScreenName = function()
	local screen = SCREENMAN:GetTopScreen()
	return screen and screen:GetName() or "NoScreen"
end

tournament.OnSongSelect = function()
	return tournament.TopScreenName() == "ScreenSelectMusic"
end

-- Sides with a local profile; a guest is never part of a tournament lobby.
tournament.Players = function()
	local players = {}
	for player in ivalues(GAMESTATE:GetHumanPlayers()) do
		if PROFILEMAN:IsPersistentProfile(player) then
			players[#players+1] = player
		end
	end
	return players
end

-- -----------------------------------------------------------------------
-- Parts

local commands = {}
local sideProviders = {}
local screens = {}

for file in ivalues(FILEMAN:GetDirListing(PARTS)) do
	if file:match("%.lua$") then
		local chunk, loadError = loadfile(PARTS .. file)
		local ok, part = false, loadError
		if chunk then
			ok, part = pcall(chunk, tournament)
		end
		if not ok then
			lua.ReportScriptError("[TournamentModule] " .. file .. ": " .. tostring(part))
		elseif type(part) == "table" then
			for name, handler in pairs(part.commands or {}) do
				commands[name] = handler
			end
			sideProviders[#sideProviders+1] = part.side
			for screenName, actor in pairs(part.screens or {}) do
				screens[screenName] = screens[screenName] or Def.ActorFrame{}
				table.insert(screens[screenName], actor)
			end
		end
	end
end

local RunCommand = function(name, payload)
	local handler = commands[name]
	if handler == nil then
		return "failed", "This cabinet has no " .. tostring(name) .. " command"
	end
	local ok, status, message = pcall(handler, type(payload) == "table" and payload or {})
	if not ok then
		lua.ReportScriptError("[TournamentModule] " .. tostring(name) .. ": " .. tostring(status))
		return "failed", tostring(status)
	end
	return status or "applied", message
end

-- -----------------------------------------------------------------------
-- Connection

local connected = false

-- A theme reload loads this module again: the old socket must not keep
-- reconnecting and replacing the new one.
if TournamentModuleSocket ~= nil then
	TournamentModuleSocket:Close()
end

local Send = function(event, data)
	if connected then
		TournamentModuleSocket:Send(JsonEncode({ event = event, data = data }))
	end
end

tournament.Report = function()
	local sides = {}
	for player in ivalues(tournament.Players()) do
		local side = {}
		for provider in ivalues(sideProviders) do
			local ok, fields = pcall(provider, player)
			if ok and type(fields) == "table" then
				for key, value in pairs(fields) do
					side[key] = value
				end
			elseif not ok then
				lua.ReportScriptError("[TournamentModule] side fields: " .. tostring(fields))
			end
		end
		side.playerId = ToEnumShortString(player)
		side.playerName = PROFILEMAN:GetProfile(player):GetDisplayName()
		sides[#sides+1] = side
	end
	local lobby = GetLobbyState()
	Send("state", {
		lobbyCode = tournament.lobbyCode,
		inLobby = lobby.inLobby and lobby.code == tournament.lobbyCode,
		screenName = tournament.TopScreenName(),
		sides = sides,
	})
end

TournamentModuleSocket = NETWORK:WebSocket{
	url = ("ws://%s:%d/cabinets"):format(config.host, config.port),
	pingInterval = 15,
	automaticReconnect = true,
	onMessage = function(msg)
		local msgType = ToEnumShortString(msg.type)
		if msgType == "Open" then
			connected = true
			Send("hello", { cabinetId = tournament.cabinetId, key = config.key })
			tournament.Report()
		elseif msgType == "Message" then
			local message = JsonDecode(msg.data)
			if type(message) == "table" and message.event == "command" and type(message.data) == "table" then
				local status, reason = RunCommand(message.data.command, message.data.payload)
				Send("result", { id = message.data.id, status = status, message = reason })
			end
		elseif msgType == "Close" or msgType == "Error" then
			connected = false
			MESSAGEMAN:Broadcast("TournamentDisconnected")
			if msg.reason then
				Trace("[TournamentModule] " .. msgType .. ": " .. tostring(msg.reason))
			end
		end
	end,
}

-- Module actors live in ScreenSystemLayer and keep receiving messages on every
-- screen, so this one reports every change wherever the cabinet is.
local Reporter = Def.Actor{
	ScreenChangedMessageCommand = tournament.Report,
	LobbyStatusChangedMessageCommand = tournament.Report,
	PlayerJoinedMessageCommand = tournament.Report,
	PlayerUnjoinedMessageCommand = tournament.Report,
	PlayerProfileSetMessageCommand = tournament.Report,
	TournamentChangedMessageCommand = tournament.Report,
}
screens.ScreenSelectMusic = screens.ScreenSelectMusic or Def.ActorFrame{}
table.insert(screens.ScreenSelectMusic, Reporter)

return screens
