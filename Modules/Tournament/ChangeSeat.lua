-- Seats the players the control room calls to this cabinet's pads.
--
-- "assignSeats" { seats = { { playerId, profile = { displayName, hubPlayerId } | null } } }
-- loads, on each named side, the local profile whose TournamentHub.ini carries
-- the seat's hubPlayerId. A side left without a profile is emptied: unjoined
-- when the other side holds a player, a guest otherwise, since the engine keeps
-- one human. A guest is never in the lobby, so ConnectLobby takes a cabinet
-- with nobody seated out of it. Seats apply only on ScreenSelectMusic: a
-- command received anywhere else waits there, and a newer one replaces it.
--
-- Each called side shows a callout box and song select holds this cabinet's
-- input until every called side has pressed Start to check in. Check-in never
-- waits for other cabinets. A missing profile keeps its callout, without a
-- check-in, for as long as the seat lasts.

local tournament = ...

local BORDER = 4
local MARGIN = 8
local WIDTH = _screen.w / 2 - 2 * (BORDER + MARGIN)
local HEIGHT = 200
local NAME_ZOOM = 2.4

-- seats["P1"] = { name, hubPlayerId, checkedIn, missing }
-- checkedIn is nil for a missing profile, which is never checked in.
local seats = {}
local queuedSeats = nil
local holding = false
local inputScreen = nil

local SeatOf = function(player)
	return seats[ToEnumShortString(player)]
end

local IsCalled = function(player)
	local seat = SeatOf(player)
	return GAMESTATE:IsHumanPlayer(player) and seat ~= nil and seat.checkedIn ~= nil
end

local IsAwaitingCheckIn = function(player)
	return IsCalled(player) and SeatOf(player).checkedIn == false
end

local AnySideAwaitingCheckIn = function()
	return IsAwaitingCheckIn(PLAYER_1) or IsAwaitingCheckIn(PLAYER_2)
end

local OnSongSelect = function()
	local screen = SCREENMAN:GetTopScreen()
	return screen ~= nil and screen:GetName() == "ScreenSelectMusic"
end

local SetInputRedirected = function(redirected)
	for player in ivalues(PlayerNumber) do
		SCREENMAN:set_input_redirected(player, redirected)
	end
end

-- -----------------------------------------------------------------------
-- Input hold

local UpdateInputHold

local CheckInInput = function(event)
	if not holding or event.type ~= "InputEventType_FirstPress" or event.GameButton ~= "Start" or not event.PlayerNumber then
		return false
	end
	if not IsAwaitingCheckIn(event.PlayerNumber) then
		return false
	end

	SeatOf(event.PlayerNumber).checkedIn = true
	MESSAGEMAN:Broadcast("LobbySeatsChanged")
	UpdateInputHold()
	MESSAGEMAN:Broadcast("TournamentChanged")
	return false
end

-- The core releases redirection whenever its own lock clears, so the hold is
-- re-applied on every LobbySyncChanged; releasing it never frees the core's lock.
UpdateInputHold = function()
	if not OnSongSelect() then
		holding = false
		return
	end

	if tournament.lobbyCode ~= nil and AnySideAwaitingCheckIn() then
		holding = true
		SetInputRedirected(true)
		local screen = SCREENMAN:GetTopScreen()
		-- Input callbacks are dropped with their screen, so each screen gets one.
		if screen ~= inputScreen then
			screen:AddInputCallback(CheckInInput)
			inputScreen = screen
		end
	elseif holding then
		holding = false
		if not GetLobbyState().waiting then
			SetInputRedirected(false)
		end
	end
end

-- -----------------------------------------------------------------------
-- Seats

local ReadHubPlayerId = function(dir)
	local path = dir .. "TournamentHub.ini"
	if not FILEMAN:DoesFileExist(path) then
		return nil
	end
	local section = IniFile.ReadFile(path)["TournamentHub"] or {}
	return tonumber(section.PlayerId)
end

-- Every profile is copied onto the cabinet before the event, so the index is
-- built once.
local profileIdsByHubPlayer = nil

local LocalProfileIdOf = function(hubPlayerId)
	if profileIdsByHubPlayer == nil then
		profileIdsByHubPlayer = {}
		for id in ivalues(PROFILEMAN:GetLocalProfileIDs()) do
			local hubId = ReadHubPlayerId(PROFILEMAN:LocalProfileIDToDir(id))
			if hubId ~= nil then
				profileIdsByHubPlayer[hubId] = id
			end
		end
	end
	return profileIdsByHubPlayer[hubPlayerId]
end

-- A join on song select loads the side's default local profile, so a guest
-- joins with none.
local JoinAsGuest = function(player)
	PREFSMAN:SetPreference("DefaultLocalProfileID" .. ToEnumShortString(player), "")
	GAMESTATE:JoinPlayer(player)
	return GAMESTATE:IsSideJoined(player)
end

local SeatGuest = function(player)
	if PROFILEMAN:IsPersistentProfile(player) then
		-- The engine must always keep a human player.
		local other = OtherPlayer[player]
		if not GAMESTATE:IsSideJoined(other) and not JoinAsGuest(other) then
			return false
		end
		GAMESTATE:UnjoinPlayer(player)
	end

	if not GAMESTATE:IsSideJoined(player) and not JoinAsGuest(player) then
		return false
	end

	MESSAGEMAN:Broadcast("PlayerProfileSet", { Player = player })
	return true
end

local SeatProfile = function(player, profileId)
	if not GAMESTATE:IsSideJoined(player) and not JoinAsGuest(player) then
		return false
	end
	local result = SCREENMAN:GetTopScreen():SetLocalProfile(player, PROFILEMAN:GetLocalProfileIndexFromID(profileId))
	if result ~= 0 then
		lua.ReportScriptError(("[ChangeSeat] SetLocalProfile(%s, %s) returned %d"):format(ToEnumShortString(player), profileId, result))
	end
	return result == 0
end

local HoldsPlayer = function(player)
	return GAMESTATE:IsHumanPlayer(player) and PROFILEMAN:IsPersistentProfile(player)
end

local EmptySide = function(player)
	if HoldsPlayer(OtherPlayer[player]) then
		if GAMESTATE:IsSideJoined(player) then
			GAMESTATE:UnjoinPlayer(player)
		end
		return
	end
	SeatGuest(player)
end

local SeatSides = function(queued)
	local empty = {}
	-- Profiles first, so a side left empty can be unjoined beside them.
	for player in ivalues({ PLAYER_1, PLAYER_2 }) do
		local pn = ToEnumShortString(player)
		local seat = queued[pn]
		if seat ~= nil then
			local profile = seat.profile
			local hubPlayerId = profile and tonumber(profile.hubPlayerId)
			local profileId = hubPlayerId and LocalProfileIdOf(hubPlayerId)
			if profileId ~= nil and SeatProfile(player, profileId) then
				seats[pn] = { name = profile.displayName, hubPlayerId = hubPlayerId, checkedIn = false }
			else
				if profile ~= nil then
					Trace(("[ChangeSeat] No local profile for hub player %s (%s) on %s"):format(tostring(profile.hubPlayerId), profile.displayName, pn))
					seats[pn] = { name = profile.displayName, missing = true }
				else
					seats[pn] = nil
				end
				empty[#empty+1] = player
			end
		end
	end
	for player in ivalues(empty) do
		EmptySide(player)
	end
end

local QueueSeats = function(assignments)
	if type(assignments) ~= "table" then
		return
	end

	local queued = {}
	for assignment in ivalues(assignments) do
		if type(assignment) == "table" and (assignment.playerId == "P1" or assignment.playerId == "P2") then
			local profile = assignment.profile
			if type(profile) ~= "table" or type(profile.displayName) ~= "string" or profile.displayName == "" then
				profile = nil
			end
			queued[assignment.playerId] = { profile = profile }
		end
	end
	queuedSeats = queued
end

local ApplyQueuedSeats = function()
	if queuedSeats == nil or not OnSongSelect() then
		return
	end

	local queued = queuedSeats
	queuedSeats = nil
	tournament.seating = true
	local ok, problem = pcall(SeatSides, queued)
	tournament.seating = false
	if not ok then
		lua.ReportScriptError("[ChangeSeat] " .. tostring(problem))
	end

	MESSAGEMAN:Broadcast("LobbySeatsChanged")
	UpdateInputHold()
	MESSAGEMAN:Broadcast("TournamentSeatsApplied")
	MESSAGEMAN:Broadcast("TournamentChanged")
end

local ClearSeat = function(player)
	local pn = ToEnumShortString(player)
	if seats[pn] == nil then
		return
	end
	seats[pn] = nil
	MESSAGEMAN:Broadcast("LobbySeatsChanged")
end

local commands = {
	assignSeats = function(payload)
		QueueSeats(payload.seats)
		if not OnSongSelect() then
			return "queued"
		end
		ApplyQueuedSeats()
	end,
}

-- Providers run on every send, so the id of a profile that was not seated by
-- a command is read once per profile directory.
local hubPlayerIdsByDir = {}

local HubPlayerIdOf = function(player)
	local seat = SeatOf(player)
	if seat ~= nil and seat.hubPlayerId ~= nil then
		return seat.hubPlayerId
	end
	if not PROFILEMAN:IsPersistentProfile(player) then
		return nil
	end
	local dir = PROFILEMAN:GetProfileDir(player == PLAYER_1 and "ProfileSlot_Player1" or "ProfileSlot_Player2")
	if hubPlayerIdsByDir[dir] == nil then
		hubPlayerIdsByDir[dir] = ReadHubPlayerId(dir) or false
	end
	return hubPlayerIdsByDir[dir] or nil
end

local SideFields = function(player)
	local seat = SeatOf(player)
	return { checkedIn = seat and seat.checkedIn, hubPlayerId = HubPlayerIdOf(player) }
end

-- -----------------------------------------------------------------------
-- Callout
-- &START; is drawn by the fonts as the green Start button.

local QueueRefresh = function(self)
	if self.refreshQueued then return end
	self.refreshQueued = true
	self:queuecommand("Refresh")
end

local CalloutShown = function()
	return tournament.lobbyCode ~= nil and AnySideAwaitingCheckIn()
end

local Callout = function(player)
	local pn = ToEnumShortString(player)

	return Def.ActorFrame{
		InitCommand=function(self)
			self:xy(_screen.cx + (player == PLAYER_1 and -1 or 1) * _screen.w / 4, _screen.cy):visible(false)
		end,
		ModuleCommand=QueueRefresh,
		LobbyStatusChangedMessageCommand=QueueRefresh,
		LobbySeatsChangedMessageCommand=QueueRefresh,
		TournamentChangedMessageCommand=QueueRefresh,
		RefreshCommand=function(self)
			self.refreshQueued = false

			local seat = SeatOf(player)
			local missing = seat ~= nil and seat.missing == true
			local shown = tournament.lobbyCode ~= nil and (missing or (CalloutShown() and IsCalled(player)))
			self:visible(shown)
			if not shown then return end

			self:GetChild("Name"):settext(seat.name:upper())
			self:GetChild("Missing"):visible(missing)
			self:GetChild("Prompt"):visible(not missing and not seat.checkedIn)
			self:GetChild("CheckedIn"):visible(not missing and seat.checkedIn)
		end,

		Def.Quad{
			InitCommand=function(self)
				self:zoomto(WIDTH + BORDER * 2, HEIGHT + BORDER * 2):diffuse(PlayerColor(player))
			end,
		},

		Def.Quad{
			InitCommand=function(self)
				self:zoomto(WIDTH, HEIGHT):diffuse(0, 0, 0, 1)
			end,
		},

		LoadFont("Common Normal")..{
			InitCommand=function(self)
				self:settext(("%s  -  CABINET %s"):format(pn, tournament.cabinetId))
				self:AddAttribute(0, { Length = #pn, Diffuse = PlayerColor(player) })
				self:y(-HEIGHT / 2 + 18):zoom(0.9):diffuse(0.75, 0.75, 0.75, 1)
			end,
		},

		LoadFont("Common Normal")..{
			Name="Name",
			InitCommand=function(self)
				self:y(-HEIGHT / 2 + 58):zoom(NAME_ZOOM):maxwidth((WIDTH - 30) / NAME_ZOOM)
			end,
		},

		Def.Quad{
			InitCommand=function(self)
				self:y(-HEIGHT / 2 + 96):zoomto(90, 3):diffuse(PlayerColor(player))
			end,
		},

		LoadFont("Common Bold")..{
			Name="Prompt",
			Text="PRESS &START; TO CHECK IN",
			InitCommand=function(self)
				self:y(HEIGHT / 2 - 36):zoom(0.5):maxwidth((WIDTH - 30) / 0.5)
				self:pulse():effectmagnitude(1, 1.05, 1):effectperiod(0.9)
			end,
		},

		LoadFont("Common Bold")..{
			Name="Missing",
			Text="PROFILE MISSING",
			InitCommand=function(self)
				self:y(HEIGHT / 2 - 40):zoom(0.9):diffuse(color("1,0.3,0.3,1")):visible(false)
			end,
		},

		LoadFont("Common Bold")..{
			Name="CheckedIn",
			Text="CHECKED IN!",
			InitCommand=function(self)
				self:y(HEIGHT / 2 - 40):zoom(0.9):diffuse(color("0.3,1,0.3,1")):visible(false)
			end,
		},
	}
end

-- -----------------------------------------------------------------------
-- Screens

-- Module actors live in ScreenSystemLayer and keep receiving messages on every
-- screen, so seats are cleared whenever a side is unjoined.
local SeatsFrame = Def.ActorFrame{
	ModuleCommand=function(self)
		ApplyQueuedSeats()
		UpdateInputHold()
		QueueRefresh(self)
	end,
	LobbyStatusChangedMessageCommand=function(self)
		UpdateInputHold()
		QueueRefresh(self)
	end,
	TournamentChangedMessageCommand=function(self)
		UpdateInputHold()
		QueueRefresh(self)
	end,
	LobbySyncChangedMessageCommand=function(self)
		UpdateInputHold()
	end,
	LobbySeatsChangedMessageCommand=QueueRefresh,
	-- A missing profile's seat outlasts the unjoin that emptied its side.
	PlayerUnjoinedMessageCommand=function(self, params)
		local seat = SeatOf(params.Player)
		if seat ~= nil and not seat.missing then
			ClearSeat(params.Player)
		end
		UpdateInputHold()
	end,
	-- SetLocalProfile leaves the other side a guest when it takes that side's
	-- profile, so the seat that profile filled there is gone.
	PlayerProfileSetMessageCommand=function(self, params)
		local seat = SeatOf(params.Player)
		if seat ~= nil and seat.hubPlayerId ~= nil and not PROFILEMAN:IsPersistentProfile(params.Player) then
			ClearSeat(params.Player)
			UpdateInputHold()
		end
	end,
	RefreshCommand=function(self)
		self.refreshQueued = false
		self:GetChild("Dim"):visible(CalloutShown())
	end,

	Def.Quad{
		Name="Dim",
		InitCommand=function(self)
			self:FullScreen():diffuse(0, 0, 0, 0.6):visible(false)
		end,
	},

	Callout(PLAYER_1),
	Callout(PLAYER_2),
}

return {
	commands = commands,
	side = SideFields,
	screens = { ScreenSelectMusic = SeatsFrame },
}
