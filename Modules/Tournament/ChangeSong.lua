-- Moves this cabinet's music wheel to the song the control room names, and
-- locks it there.
--
-- "changeSong" { songPath, match } sends nothing to SyncStart: the lobby's song
-- is still fixed by the player who confirms it. A command received away from
-- song select waits there, and a newer one replaces it. match is what
-- SongLockOverlay shows: { name, lane, players, song, songs, warmUp }.
--
-- While the lock holds, the wheel cannot turn and song select cannot be left
-- backwards: players may only change difficulty and press Start, for the song
-- or for its options. A refused press plays the wheel's locked sound and
-- broadcasts TournamentSongLockRefused. The lock ends when the cabinet reaches
-- gameplay, or on "releaseSong".

local tournament = ...

-- tournament.songLock = { song, match, chosen } while the wheel is locked;
-- chosen once a player has confirmed the song.
tournament.songLock = nil

local pending = nil

-- Up,Up and Down,Down change difficulty. Up and Down alternating are the codes
-- that close the folder or change group, so a press reversing the previous one
-- within this window is refused.
local REVERSE_WINDOW_SECONDS = 1
local lastVertical = nil
local lastVerticalAt = -math.huge

local FindSong = function(songPath)
	local song = SONGMAN:FindSong(songPath)
	local songFolder = songPath:split("/")[2]
	if not song and songFolder then
		song = SONGMAN:FindSong(songFolder)
	end
	return song
end

tournament.SongLocked = function()
	return tournament.songLock ~= nil and tournament.OnSongSelect() and GetLobbyState().inLobby
end

local SetLock = function(lock)
	tournament.songLock = lock
	lastVertical = nil
	MESSAGEMAN:Broadcast("TournamentSongLockChanged")
end

local ApplyPending = function()
	if pending == nil or not tournament.OnSongSelect() then
		return
	end

	local song = FindSong(pending.songPath)
	local match = pending.match
	pending = nil
	local wheel = SCREENMAN:GetTopScreen():GetMusicWheel()
	if song and wheel then
		wheel:SelectSong(song)
		-- Nudging the wheel makes song select pick up the selection.
		wheel:Move(1)
		wheel:Move(-1)
		wheel:Move(0)
		SetLock({ song = song, match = type(match) == "table" and match or {}, chosen = false })
	end
end

local VerticalOf = function(event)
	if event.GameButton == "MenuUp" or event.button == "Up" then
		return "Up"
	end
	if event.GameButton == "MenuDown" or event.button == "Down" then
		return "Down"
	end
	return nil
end

local IsRefused = function(event)
	if event.GameButton == "MenuLeft" or event.GameButton == "MenuRight" or event.GameButton == "Select" or event.GameButton == "Back" then
		return true
	end
	if event.button == "Left" or event.button == "Right" then
		return true
	end

	local vertical = VerticalOf(event)
	if vertical == nil or event.type ~= "InputEventType_FirstPress" then
		return false
	end
	local now = GetTimeSinceStart()
	local reversed = lastVertical ~= nil and vertical ~= lastVertical and now - lastVerticalAt < REVERSE_WINDOW_SECONDS
	lastVertical = vertical
	lastVerticalAt = now
	return reversed
end

-- Registered on ScreenSystemLayer: an overlay screen's callback that answers
-- true keeps the press from the screen below, which that screen's own
-- callbacks cannot do.
local LockInput = function(event)
	if not event.PlayerNumber or not tournament.SongLocked() or not IsRefused(event) then
		return false
	end
	if event.type == "InputEventType_FirstPress" then
		SOUND:PlayOnce(THEME:GetPathS("MusicWheel", "locked"))
		MESSAGEMAN:Broadcast("TournamentSongLockRefused")
	end
	return true
end

local OverlayScreen = function(actor)
	local root = actor
	while root:GetParent() ~= nil do
		root = root:GetParent()
	end
	return root
end

return {
	commands = {
		changeSong = function(payload)
			if type(payload.songPath) ~= "string" or payload.songPath == "" then
				return "failed", "changeSong needs a songPath"
			end
			pending = { songPath = payload.songPath, match = payload.match }
			ApplyPending()
			return pending == nil and "applied" or "queued"
		end,

		releaseSong = function()
			pending = nil
			if tournament.songLock ~= nil then
				SetLock(nil)
			end
		end,
	},
	screens = {
		ScreenSelectMusic = Def.Actor{
			-- Not OnCommand: ScreenSystemLayer is an overlay and only ever plays Begin.
			-- Callbacks are keyed by function, so registering again changes nothing.
			ModuleCommand=function(self)
				OverlayScreen(self):AddInputCallback(LockInput)
				ApplyPending()
			end,
			SongChosenMessageCommand=function(self)
				if tournament.songLock ~= nil then
					tournament.songLock.chosen = true
					MESSAGEMAN:Broadcast("TournamentSongLockChanged")
				end
			end,
			SongUnchosenMessageCommand=function(self)
				if tournament.songLock ~= nil then
					tournament.songLock.chosen = false
					MESSAGEMAN:Broadcast("TournamentSongLockChanged")
				end
			end,
		},
		[Branch.GameplayScreen()] = Def.Actor{
			ModuleCommand=function(self)
				if tournament.songLock ~= nil then
					SetLock(nil)
				end
			end,
		},
	},
}
