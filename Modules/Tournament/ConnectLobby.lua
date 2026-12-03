-- Puts this cabinet in the control room's lobby, or takes it out.
--
-- "connectLobby" { code, password } makes the lobby this cabinet's; the cabinet
-- joins it on SyncStart from song select. "disconnectLobby" leaves it.
--
-- SyncStart waits for every player in a lobby to be ready, and a guest on an
-- empty pad never is. So the cabinet is in its lobby on SyncStart only while a
-- local profile is seated on it: with nobody seated it steps out, and it steps
-- back in when someone is seated, without the control room asking again.
--
-- The SyncStart server is the theme's own. Pointing cabinets at another one is
-- venue setup, done before the tournament, not a command.

local tournament = ...

local password = ""
-- The lobby this module joined: it never leaves one the players joined themselves.
local joinedCode = nil
local joinSentAt = -math.huge
local JOIN_RETRY_SECONDS = 5

local Reconcile = function()
	-- Seating swaps profiles one side at a time; it reconciles once it is done.
	if tournament.seating then
		return
	end
	local lobby = GetLobbyState()
	local wanted = tournament.lobbyCode ~= nil and #tournament.Players() > 0

	if not wanted then
		if lobby.inLobby and lobby.code == joinedCode then
			MESSAGEMAN:Broadcast("LeaveLobby")
		end
		return
	end
	if lobby.inLobby and lobby.code == tournament.lobbyCode then
		-- Joined from the game before the command came: still the tournament's lobby to leave.
		joinedCode = tournament.lobbyCode
		return
	end
	if not tournament.OnSongSelect() then
		return
	end

	local handler = GetOnlineHandlerInstance()
	if handler == nil or not handler.connected then
		-- The connection reports LobbyStatusChanged when it opens, which joins.
		MESSAGEMAN:Broadcast("ConnectOnline")
		return
	end
	-- Joining changes the lobby status before the server answers; one request is enough.
	if joinedCode == tournament.lobbyCode and GetTimeSinceStart() - joinSentAt < JOIN_RETRY_SECONDS then
		return
	end
	joinedCode = tournament.lobbyCode
	joinSentAt = GetTimeSinceStart()
	MESSAGEMAN:Broadcast("JoinLobby", { code = tournament.lobbyCode, password = password })
end

local commands = {
	connectLobby = function(payload)
		if type(payload.code) ~= "string" or payload.code == "" then
			return "failed", "connectLobby needs a lobby code"
		end
		tournament.lobbyCode = payload.code:upper()
		password = type(payload.password) == "string" and payload.password or ""
		Reconcile()
		MESSAGEMAN:Broadcast("TournamentChanged")

		local lobby = GetLobbyState()
		return (lobby.inLobby and lobby.code == tournament.lobbyCode) and "applied" or "queued"
	end,

	disconnectLobby = function()
		tournament.lobbyCode = nil
		password = ""
		Reconcile()
		MESSAGEMAN:Broadcast("TournamentChanged")
	end,
}

local Reconciler = Def.Actor{
	ModuleCommand = Reconcile,
	LobbyStatusChangedMessageCommand = Reconcile,
	PlayerJoinedMessageCommand = Reconcile,
	PlayerUnjoinedMessageCommand = Reconcile,
	PlayerProfileSetMessageCommand = Reconcile,
	TournamentSeatsAppliedMessageCommand = Reconcile,
}

return {
	commands = commands,
	screens = { ScreenSelectMusic = Reconciler },
}
