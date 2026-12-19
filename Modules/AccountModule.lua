-- Guest login experiment. On ScreenGrooveStatsLogin each side shows a fake QR
-- code over the GrooveStats one; pressing Up on that side stands in for the
-- scan, and the side becomes a guest session with the display name, avatar,
-- mods and favorites of a canned profile.
--
-- The network is faked in FetchProfile and Download, which read files from
-- Modules/Account/. A session's files go to /Downloads/Guest/<playerId>/, which
-- the engine empties at every start.
--
-- The theme's files are not edited: the guest's name, avatar and favorites
-- reach it by wrapping the globals ScreenSystemLayerHelpers.GetCreditsMessage,
-- GetPlayerAvatarPath, getFavoritesPath, addOrRemoveFavorite and
-- generateFavoritesForMusicWheel.

local ASSETS = THEME:GetCurrentThemeDirectory() .. "Modules/Account/"
local QR_SIZE = 168
local AVATAR_SIZE = 168

-- [player] = { avatarPath, favoritesPath, originalName }
local sessions = {}

-- Stands in for GET /me/profile: calls onProfile with the decoded response.
local FetchProfile = function(token, onProfile)
	onProfile(JsonDecode(lua.ReadFile(ASSETS .. "me-profile.json")))
end

-- Stands in for NETWORK:HttpRequest{ downloadFile = downloadFile }: copies the
-- file named by url from Modules/Account/. Returns the downloaded file's path.
local Download = function(url, downloadFile)
	local path = "/Downloads/" .. downloadFile
	if not FILEMAN:Copy(ASSETS .. url, path) then
		lua.ReportScriptError("[AccountModule] could not download " .. url .. " to " .. path)
	end
	return path
end

local StartGuestSession = function(player, profile)
	local dir = ("Guest/%s/"):format(profile.playerId)
	local guestProfile = PROFILEMAN:GetProfile(player)
	sessions[player] = {
		-- Named after the URL in the player's own folder: textures are cached
		-- by path, so a path is never shared by two players.
		-- ponytail: a new avatar behind the same URL shows only after a restart;
		-- fine while the server puts a version in the avatar URL.
		avatarPath = Download(profile.avatarUrl, dir .. profile.avatarUrl:match("[^/]+$")),
		favoritesPath = Download(profile.favoritesUrl, dir .. "favorites.txt"),
		originalName = guestProfile:GetDisplayName(),
	}
	guestProfile:SetDisplayName(profile.displayName)
	SetPlayerOptionsJsonFromGroovestats(player, JsonEncode(profile.mods))
	MESSAGEMAN:Broadcast("SetCreditsText", { pn = ToEnumShortString(player), username = profile.displayName })
end

-- The session's files stay in /Downloads until the next start.
local EndGuestSession = function(player)
	PROFILEMAN:GetProfile(player):SetDisplayName(sessions[player].originalName)
	sessions[player] = nil
end

-- Runs after the screen change has already refreshed the corner text and the
-- avatar, so both are refreshed again.
local EndAllGuestSessions = function()
	for player in pairs(sessions) do
		EndGuestSession(player)
		MESSAGEMAN:Broadcast("PlayerProfileSet", { Player = player })
	end
	MESSAGEMAN:Broadcast("RefreshCreditText")
end

local originalAvatarPath = GetPlayerAvatarPath
GetPlayerAvatarPath = function(player)
	local session = sessions[player]
	return session and session.avatarPath or originalAvatarPath(player)
end

-- The corner text shows "INSERT CARD" for a side with no local profile.
local originalCreditsMessage = ScreenSystemLayerHelpers.GetCreditsMessage
ScreenSystemLayerHelpers.GetCreditsMessage = function(player)
	local session = sessions[player]
	return session and PROFILEMAN:GetProfile(player):GetDisplayName() or originalCreditsMessage(player)
end

local originalFavoritesPath = getFavoritesPath
getFavoritesPath = function(player)
	local session = sessions[player]
	return session and session.favoritesPath or originalFavoritesPath(player)
end

-- A guest's favorites are read-only on the cabinet; the theme's toggle would
-- write an empty file, as it does for any profile that is not persistent.
local originalToggleFavorite = addOrRemoveFavorite
addOrRemoveFavorite = function(player)
	if sessions[player] then
		SM("Favorites are edited on inthegroove.eu")
		return
	end
	originalToggleFavorite(player)
end

-- The theme fills SL[pn].Favorites only for persistent profiles.
local originalGenerateFavorites = generateFavoritesForMusicWheel
generateFavoritesForMusicWheel = function()
	originalGenerateFavorites()
	for player, session in pairs(sessions) do
		local favorites = {}
		for line in lua.ReadFile(session.favoritesPath):gmatch("[^\r\n]+") do
			if not line:find("^---") then
				favorites[#favorites+1] = SONGMAN:FindSong(line)
			end
		end
		SL[ToEnumShortString(player)].Favorites = favorites
	end
end

local panels = {}

local SidePanel = function(player)
	local url = ("https://inthegroove.eu/device?user_code=FAKE-%s"):format(ToEnumShortString(player))
	return Def.ActorFrame{
		InitCommand=function(self)
			panels[player] = self
			self:xy(_screen.cx + (player == PLAYER_1 and -200 or 200), _screen.cy + 15)
		end,
		ModuleCommand=function(self)
			self:visible(GAMESTATE:IsHumanPlayer(player))
			self:GetChild("QR"):visible(true)
			self:GetChild("Avatar"):visible(false)
			self:GetChild("Text"):settext("Press Up to fake the scan")
		end,
		LoginCommand=function(self)
			if sessions[player] then return end
			-- SetDisplayName on a local profile would rename it on disk.
			if PROFILEMAN:IsPersistentProfile(player) then
				self:GetChild("Text"):settext("Guest login needs\nno local profile")
				return
			end
			FetchProfile("fake-token", function(profile)
				StartGuestSession(player, profile)
				self:GetChild("QR"):visible(false)
				self:GetChild("Avatar"):Load(sessions[player].avatarPath):setsize(AVATAR_SIZE, AVATAR_SIZE):visible(true)
				self:GetChild("Text"):settext(profile.displayName .. "\nguest session")
			end)
		end,

		Def.Quad{ InitCommand=function(self) self:zoomto(200, 200):diffuse(Color.White) end },
		Def.Quad{ InitCommand=function(self) self:zoomto(198, 198):diffuse(Color.Black) end },
		LoadActor(THEME:GetPathB("", "_modules/QR Code/SL-QRCode.lua"), { url, QR_SIZE })..{
			Name="QR",
			InitCommand=function(self) self:xy(-QR_SIZE / 2, -QR_SIZE / 2) end,
		},
		Def.Sprite{ Name="Avatar" },
		LoadFont("Common Normal")..{
			Name="Text",
			InitCommand=function(self) self:y(118):zoom(0.7) end,
		},
	}
end

local InputHandler = function(event)
	if event.type == "InputEventType_FirstPress" and event.GameButton == "MenuUp" and panels[event.PlayerNumber] then
		panels[event.PlayerNumber]:playcommand("Login")
	end
	return false
end

local t = {}

t["ScreenGrooveStatsLogin"] = Def.ActorFrame{
	ModuleCommand=function(self)
		EndAllGuestSessions()
		SCREENMAN:GetTopScreen():AddInputCallback(InputHandler)
	end,
	SidePanel(PLAYER_1),
	SidePanel(PLAYER_2),
}

-- A set ends on any of these; ScreenGameOver is skipped unless
-- AllowScreenGameOver is on, and event mode goes back to the title.
for screenName in ivalues({ "ScreenGameOver", "ScreenTitleMenu", "ScreenTitleJoin", "ScreenLogo" }) do
	t[screenName] = Def.Actor{
		ModuleCommand=EndAllGuestSessions,
	}
end

return t
