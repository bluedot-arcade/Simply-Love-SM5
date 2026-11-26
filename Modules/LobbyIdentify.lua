-- Shows this cabinet's id in a large box while a lobby controller arranges the
-- cabinets. "identify" opens the box and "identifyEnd" closes it; neither
-- carries a payload, since the cabinet knows its own id. Leaving the lobby
-- closes it too.

local WIDTH = 560
local HEIGHT = 340
local BAND = 56
local BORDER = 4
local SCREENS = { "ScreenSelectMusic", "ScreenEvaluationStage", "ScreenPlayerOptions" }

local shown = false

local SetShown = function(value)
	shown = value
	MESSAGEMAN:Broadcast("LobbyIdentifyChanged")
end

RegisterLobbyCommand("identify", function() SetShown(true) end)
RegisterLobbyCommand("identifyEnd", function() SetShown(false) end)

local Box = function()
	return Def.ActorFrame{
		InitCommand=function(self)
			self:xy(_screen.cx, _screen.cy):visible(false)
		end,
		ModuleCommand=function(self) self:visible(shown) end,
		LobbyIdentifyChangedMessageCommand=function(self) self:visible(shown) end,
		OnlineLobbyLeftMessageCommand=function(self) shown = false; self:visible(false) end,
		OnlineClientDisconnectedMessageCommand=function(self) shown = false; self:visible(false) end,

		Def.Quad{
			InitCommand=function(self) self:zoomto(_screen.w, _screen.h):diffuse(0, 0, 0, 0.62) end,
		},
		Def.Quad{
			InitCommand=function(self) self:zoomto(WIDTH + 2 * BORDER, HEIGHT + 2 * BORDER):diffuse(1, 1, 1, 1) end,
		},
		Def.Quad{
			InitCommand=function(self) self:zoomto(WIDTH, HEIGHT):diffuse(color("#141414")) end,
		},
		Def.Quad{
			InitCommand=function(self)
				self:y(-HEIGHT / 2 + BAND / 2):zoomto(WIDTH, BAND):diffuse(color("#a5151e"))
			end,
		},
		LoadFont("Common Bold")..{
			Text="CABINET",
			InitCommand=function(self) self:y(-HEIGHT / 2 + BAND / 2):zoom(1.1) end,
		},
		LoadFont("Wendy/_wendy white")..{
			InitCommand=function(self)
				self:settext(GetCabinetId()):y(BAND / 2):zoom(2.4)
			end,
		},
	}
end

local t = {}
for screen in ivalues(SCREENS) do
	t[screen] = Box()
end
return t
