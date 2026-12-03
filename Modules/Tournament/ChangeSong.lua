-- Moves this cabinet's music wheel to the song the control room names.
--
-- "changeSong" { songPath } sends nothing to SyncStart: the lobby's song is
-- still fixed by the player who confirms it. A command received away from song
-- select waits there, and a newer one replaces it.

local tournament = ...

local pendingSongPath = nil

local FindSong = function(songPath)
	local song = SONGMAN:FindSong(songPath)
	local songFolder = songPath:split("/")[2]
	if not song and songFolder then
		song = SONGMAN:FindSong(songFolder)
	end
	return song
end

local ApplyPendingSong = function()
	if pendingSongPath == nil or not tournament.OnSongSelect() then
		return
	end

	local song = FindSong(pendingSongPath)
	pendingSongPath = nil
	local wheel = SCREENMAN:GetTopScreen():GetMusicWheel()
	if song and wheel then
		wheel:SelectSong(song)
		-- Nudging the wheel makes song select pick up the selection.
		wheel:Move(1)
		wheel:Move(-1)
		wheel:Move(0)
	end
end

return {
	commands = {
		changeSong = function(payload)
			if type(payload.songPath) ~= "string" or payload.songPath == "" then
				return "failed", "changeSong needs a songPath"
			end
			pendingSongPath = payload.songPath
			ApplyPendingSong()
			return pendingSongPath == nil and "applied" or "queued"
		end,
	},
	screens = {
		ScreenSelectMusic = Def.Actor{ ModuleCommand = ApplyPendingSong },
	},
}
