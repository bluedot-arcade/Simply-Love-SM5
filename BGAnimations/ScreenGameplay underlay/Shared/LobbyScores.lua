-- The lobby's players in a column: who still has to press Start while the lobby
-- holds gameplay, then the live standings. &START; is drawn by the fonts as the
-- green Start button.

if not GetLobbyState().inLobby then
	return Def.Actor{}
end

local MAX_PLAYER_COUNT = 8
local Y_FROM_BOTTOM = 30
local ROW_HEIGHT = 40
local HEADER_HEIGHT = 80
local COLUMN_WIDTH = 140
local NAME_ZOOM = 0.75
local NAME_MAX_WIDTH = 100
local SCORE_ZOOM = 0.25
local READY_ZOOM = 0.18
local MARK_OFFSET = 11

local WHITE = color("1,1,1,1")
local GREEN = color("0.3,1,0.3,1")

-- With the notefield in the middle the column goes to the left edge.
local atLeft = GetNotefieldX(GAMESTATE:GetMasterPlayerNumber()) == _screen.cx
local columnX = atLeft and COLUMN_WIDTH / 2 or _screen.cx
local textX = atLeft and 20 or _screen.cx
local textAlign = atLeft and 0 or 0.5

local nameTexts = {}
local detailTexts = {}
local marks = {}

local QueueUpdate = function(self)
	if self.updateQueued then return end
	self.updateQueued = true
	self:queuecommand("UpdateRows")
end

-- The order the standings start from, so rows stay put when the song begins.
local CompareNames = function(a, b)
	if a.name ~= b.name then
		return a.name < b.name
	end
	return a.id < b.id
end

-- A local press counts right away, before the server echoes it back. Players on
-- other screens are flagged ready there, which says nothing about gameplay.
local ReadyCheck = function()
	local lobby = GetLobbyState()
	local localPlayerOfEntry = {}
	for player in ivalues(GAMESTATE:GetHumanPlayers()) do
		local entry = GetLobbyEntryForPlayer(player)
		if entry then
			localPlayerOfEntry[entry] = ToEnumShortString(player)
		end
	end

	return function(entry)
		local pn = localPlayerOfEntry[entry]
		if pn then
			return lobby.localReady[pn] == true
		end
		return entry.ready and entry.screen == Branch.GameplayScreen()
	end
end

local ShowReady = function(row, entry, isReady)
	nameTexts[row]:settext(entry.name):diffuse(WHITE)
	detailTexts[row]:settext(isReady and "READY" or "PRESS &START;")
	detailTexts[row]:zoom(READY_ZOOM):diffuse(isReady and GREEN or WHITE)

	local nameWidth = math.min(nameTexts[row]:GetWidth() * NAME_ZOOM, NAME_MAX_WIDTH)
	marks[row]:x(textX - nameWidth * textAlign - MARK_OFFSET):visible(isReady)
end

local ShowScore = function(row, entry)
	local textColor = entry.failed and color("1,0.3,0.3,0.4") or color("1,1,1,0.5")
	nameTexts[row]:settext(entry.name):diffuse(textColor)
	detailTexts[row]:settext(FormatLobbyScore(entry.score)):zoom(SCORE_ZOOM):diffuse(textColor)
	marks[row]:visible(false)
end

local ClearRow = function(row)
	nameTexts[row]:settext("")
	detailTexts[row]:settext("")
	marks[row]:visible(false)
end

local t = Def.ActorFrame{
	OnCommand=QueueUpdate,
	LobbyStatusChangedMessageCommand=QueueUpdate,
	LobbyRosterChangedMessageCommand=QueueUpdate,
	LobbySyncChangedMessageCommand=QueueUpdate,
	LobbyScoresChangedMessageCommand=QueueUpdate,

	UpdateRowsCommand=function(self)
		self.updateQueued = false

		local lobby = GetLobbyState()
		self:visible(lobby.inLobby)

		local entries = lobby.standings
		local IsReady
		if lobby.waiting then
			entries = {}
			for entry in ivalues(lobby.players) do
				entries[#entries+1] = entry
			end
			table.sort(entries, CompareNames)
			IsReady = ReadyCheck()
		end

		local emptyRows = MAX_PLAYER_COUNT - math.min(#entries, MAX_PLAYER_COUNT)
		for row = 1, MAX_PLAYER_COUNT do
			local entry = entries[row - emptyRows]
			if not entry then
				ClearRow(row)
			elseif IsReady then
				ShowReady(row, entry, IsReady(entry))
			else
				ShowScore(row, entry)
			end
		end
	end,

	Def.Quad{
		InitCommand=function(self)
			self:valign(0):xy(columnX, HEADER_HEIGHT)
			self:zoomto(COLUMN_WIDTH, SCREEN_HEIGHT - HEADER_HEIGHT):diffuse(0, 0, 0, 0.65)
		end,
	},
}

for row = 1, MAX_PLAYER_COUNT do
	local y = SCREEN_HEIGHT - (MAX_PLAYER_COUNT - row + 1) * ROW_HEIGHT - Y_FROM_BOTTOM

	t[#t+1] = Def.BitmapText{
		Font="Miso/_miso light",
		Text="",
		InitCommand=function(self)
			nameTexts[row] = self
			self:align(textAlign, 0.5):xy(textX, y)
			self:zoom(NAME_ZOOM):maxwidth(NAME_MAX_WIDTH / NAME_ZOOM)
		end
	}

	t[#t+1] = Def.BitmapText{
		Font="Wendy/_wendy small",
		Text="",
		InitCommand=function(self)
			detailTexts[row] = self
			self:align(textAlign, 0.5):xy(textX, y + 15):zoom(SCORE_ZOOM)
		end
	}

	t[#t+1] = Def.BitmapText{
		Font="Miso/_miso light",
		Text="✔",
		InitCommand=function(self)
			marks[row] = self
			self:y(y):zoom(0.6):visible(false)
		end
	}
end

return t
