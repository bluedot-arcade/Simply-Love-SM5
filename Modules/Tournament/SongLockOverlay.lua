-- Covers song select while ChangeSong holds the wheel on the control room's
-- song: the match about to be played, the song, each pad's difficulty, and how
-- to go on. It steps aside once a player confirms the song, so song select's
-- own "press Start for options" prompt shows, and it ends with the lock or
-- when the control room releases it.

local tournament = ...

local PANEL_WIDTH = math.min(_screen.w - 60, 760)
local BANNER_WIDTH = 256
local BANNER_HEIGHT = 100
local ACCENT = color("#a5151e")
local GREY = color("0.72,0.72,0.72,1")

local Shown = function()
	return tournament.SongLocked() and not tournament.songLock.chosen
end

local Match = function()
	return tournament.songLock and tournament.songLock.match or {}
end

local Song = function()
	return tournament.songLock and tournament.songLock.song
end

local Clock = function(seconds)
	local whole = math.max(0, math.floor(seconds or 0))
	return ("%d:%02d"):format(math.floor(whole / 60), whole % 60)
end

local BpmText = function(song)
	if song:IsDisplayBpmRandom() then
		return "??? BPM"
	end
	local bpms = song:GetDisplayBpms()
	local low, high = math.floor(bpms[1] + 0.5), math.floor(bpms[2] + 0.5)
	return (low == high and "%d BPM" or "%d-%d BPM"):format(low, high)
end

local MatchHeader = function(match)
	local parts = {}
	if type(match.lane) == "string" and match.lane ~= "" then
		parts[#parts+1] = match.lane
	end
	if type(match.name) == "string" and match.name ~= "" then
		parts[#parts+1] = match.name
	end
	return table.concat(parts, "  -  ")
end

local SongBadge = function(match)
	if type(match.song) ~= "number" or type(match.songs) ~= "number" then
		return ""
	end
	local text = ("SONG %d OF %d"):format(match.song, match.songs)
	return match.warmUp == true and ("WARM-UP  -  " .. text) or text
end

local Versus = function(match)
	if type(match.players) ~= "table" then
		return ""
	end
	return table.concat(match.players, "   vs   ")
end

local Text = function(font, attributes)
	return LoadFont(font)..attributes
end

local PadCard = function(player)
	return Def.ActorFrame{
		InitCommand=function(self)
			self:x((player == PLAYER_1 and -1 or 1) * PANEL_WIDTH / 4)
		end,
		RefreshCommand=function(self)
			self:visible(GAMESTATE:IsHumanPlayer(player))
		end,

		Text("Common Bold", {
			InitCommand=function(self) self:y(-12):zoom(0.55):maxwidth(PANEL_WIDTH / 2.4 / 0.55):diffuse(PlayerColor(player)) end,
			RefreshCommand=function(self)
				local profile = PROFILEMAN:GetProfile(player)
				self:settext(profile and profile:GetDisplayName() or ToEnumShortString(player))
			end,
		}),
		Text("Common Normal", {
			InitCommand=function(self) self:y(12):zoom(0.9) end,
			RefreshCommand=function(self)
				local steps = GAMESTATE:GetCurrentSteps(player)
				if steps == nil then
					self:settext("Choose a difficulty"):diffuse(GREY)
					return
				end
				local difficulty = steps:GetDifficulty()
				self:settext(("%s  %d"):format(THEME:GetString("Difficulty", ToEnumShortString(difficulty)), steps:GetMeter()))
				self:diffuse(DifficultyColor(difficulty))
			end,
		}),
	}
end

local Refresh = function(self)
	self:playcommand("Refresh")
end

local Overlay = Def.ActorFrame{
	InitCommand=function(self) self:visible(false) end,
	ModuleCommand=Refresh,
	TournamentSongLockChangedMessageCommand=Refresh,
	LobbyStatusChangedMessageCommand=Refresh,
	CurrentStepsP1ChangedMessageCommand=Refresh,
	CurrentStepsP2ChangedMessageCommand=Refresh,
	PlayerJoinedMessageCommand=Refresh,
	PlayerUnjoinedMessageCommand=Refresh,
	RefreshCommand=function(self)
		local shown = Shown()
		if shown and not self:GetVisible() then
			self:stoptweening():diffusealpha(0):linear(0.2):diffusealpha(1)
		end
		self:visible(shown)
	end,

	Def.Quad{
		InitCommand=function(self) self:FullScreen():diffuse(0, 0, 0, 0.88) end,
	},

	Def.ActorFrame{
		InitCommand=function(self) self:xy(_screen.cx, 0) end,

		-- The match
		Text("Common Normal", {
			InitCommand=function(self) self:y(42):zoom(0.9):maxwidth(PANEL_WIDTH / 0.9):diffuse(GREY) end,
			RefreshCommand=function(self) self:settext(MatchHeader(Match())) end,
		}),
		Def.Quad{
			InitCommand=function(self) self:y(58):zoomto(PANEL_WIDTH, 2):diffuse(ACCENT) end,
		},
		Def.ActorFrame{
			InitCommand=function(self) self:y(76) end,
			RefreshCommand=function(self) self:visible(SongBadge(Match()) ~= "") end,
			Def.Quad{
				Name="Back",
				InitCommand=function(self) self:zoomto(160, 20):diffuse(ACCENT) end,
			},
			Text("Common Bold", {
				InitCommand=function(self) self:zoom(0.4) end,
				RefreshCommand=function(self)
					self:settext(SongBadge(Match()))
					self:GetParent():GetChild("Back"):zoomto(self:GetZoomedWidth() + 24, 20)
				end,
			}),
		},

		-- The song
		Def.Sprite{
			InitCommand=function(self) self:y(_screen.cy - 92) end,
			RefreshCommand=function(self)
				local song = Song()
				local path = song and song:GetBannerPath()
				self:visible(path ~= nil)
				if path then
					self:Load(path):scaletoclipped(BANNER_WIDTH, BANNER_HEIGHT)
				end
			end,
		},
		Text("Common Bold", {
			InitCommand=function(self) self:y(_screen.cy - 18):zoom(0.85):maxwidth(PANEL_WIDTH / 0.85) end,
			RefreshCommand=function(self)
				local song = Song()
				self:settext(song and song:GetDisplayFullTitle() or "")
			end,
		}),
		Text("Common Normal", {
			InitCommand=function(self) self:y(_screen.cy + 8):zoom(0.85):maxwidth(PANEL_WIDTH / 0.85):diffuse(GREY) end,
			RefreshCommand=function(self)
				local song = Song()
				self:settext(song and song:GetDisplayArtist() or "")
			end,
		}),
		Text("Common Normal", {
			InitCommand=function(self) self:y(_screen.cy + 28):zoom(0.7):maxwidth(PANEL_WIDTH / 0.7):diffuse(GREY) end,
			RefreshCommand=function(self)
				local song = Song()
				if song == nil then
					self:settext("")
					return
				end
				self:settext(("%s   -   %s   -   %s"):format(song:GetGroupName(), BpmText(song), Clock(song:MusicLengthSeconds())))
			end,
		}),

		-- The pads
		Def.ActorFrame{
			InitCommand=function(self) self:y(_screen.cy + 78) end,
			PadCard(PLAYER_1),
			PadCard(PLAYER_2),
		},
		Text("Common Normal", {
			InitCommand=function(self) self:y(_screen.cy + 122):zoom(0.7):maxwidth(PANEL_WIDTH / 0.7):diffuse(GREY) end,
			RefreshCommand=function(self) self:settext(Versus(Match())) end,
		}),

		-- How to go on
		Text("Common Bold", {
			Text="&START;  PLAY          &START; &START;  OPTIONS          &MENUUP;&MENUUP; / &MENUDOWN;&MENUDOWN;  DIFFICULTY",
			InitCommand=function(self) self:y(_screen.h - 58):zoom(0.45):maxwidth(PANEL_WIDTH / 0.45) end,
		}),
		Text("Common Bold", {
			Text="THE ORGANISERS LOCKED THIS SONG",
			InitCommand=function(self) self:y(_screen.h - 32):zoom(0.35):diffuse(ACCENT) end,
			TournamentSongLockRefusedMessageCommand=function(self)
				self:stoptweening():diffuse(1, 1, 1, 1):zoom(0.42)
				self:linear(0.35):diffuse(ACCENT):zoom(0.35)
			end,
		}),
	},
}

return {
	screens = { ScreenSelectMusic = Overlay },
}
