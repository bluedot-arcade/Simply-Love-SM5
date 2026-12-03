-- "goTo" { screen = "ScreenPlayerOptions" } sends this cabinet's players to
-- their options instead of straight into the song. It is accepted only while
-- they still have to press Start for it:
--
--   - on song select, with the wheel locked on the control room's song and no
--     player having confirmed it yet. The song is announced to the lobby as
--     confirming it would, then the options open;
--   - in gameplay before the song starts. Gameplay is left by backing out, so
--     the stage it began is cancelled, and the options open from song select
--     once the lobby has released its input lock there, since that lock would
--     otherwise follow the players into the options.

local tournament = ...

local OPTIONS = "ScreenPlayerOptions"

local toOptions = false

local AwaitsStartInGameplay = function(screen)
	local lobby = GetLobbyState()
	if screen:GetName() ~= Branch.GameplayScreen() or not lobby.waiting then
		return false
	end
	for player in ivalues(GAMESTATE:GetHumanPlayers()) do
		if lobby.localReady[ToEnumShortString(player)] == false then
			return true
		end
	end
	return false
end

local AwaitsStartOnSongSelect = function()
	if not tournament.SongLocked() or tournament.songLock.chosen or GetLobbyState().waiting then
		return false
	end
	local song = GAMESTATE:GetCurrentSong()
	if song == nil or song:GetSongDir() ~= tournament.songLock.song:GetSongDir() then
		return false
	end
	for player in ivalues(GAMESTATE:GetHumanPlayers()) do
		if GAMESTATE:GetCurrentSteps(player) == nil then
			return false
		end
	end
	return true
end

local OpenOptions = function()
	SOUND:StopMusic()
	SCREENMAN:SetNewScreen(OPTIONS)
end

local OpenWhenReleased = function()
	if toOptions and tournament.OnSongSelect() and not GetLobbyState().waiting then
		toOptions = false
		OpenOptions()
	end
end

return {
	commands = {
		goTo = function(payload)
			if payload.screen ~= OPTIONS then
				return "failed", "goTo only opens " .. OPTIONS
			end
			local screen = SCREENMAN:GetTopScreen()
			if screen ~= nil and AwaitsStartOnSongSelect() then
				-- What confirming the song would tell the lobby, before song select is left.
				MESSAGEMAN:Broadcast("SongSelected")
				OpenOptions()
				return "applied"
			end
			if screen ~= nil and AwaitsStartInGameplay(screen) then
				toOptions = true
				screen:begin_backing_out()
				return "queued"
			end
			return "failed", "Options open only while the players still have to press Start for the song"
		end,
	},
	screens = {
		ScreenSelectMusic = Def.Actor{
			ModuleCommand = OpenWhenReleased,
			LobbySyncChangedMessageCommand = OpenWhenReleased,
		},
		-- An extra stage cannot be backed out of: it fails to evaluation instead.
		ScreenEvaluationStage = Def.Actor{ ModuleCommand = function() toOptions = false end },
	},
}
