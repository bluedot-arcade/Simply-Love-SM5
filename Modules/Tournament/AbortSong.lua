-- "abortSong" backs this cabinet out of gameplay to song select, as Back
-- would: the run is not recorded. A cabinet on any other screen ignores it.

return {
	commands = {
		abortSong = function()
			local screen = SCREENMAN:GetTopScreen()
			if screen and screen:GetName() == Branch.GameplayScreen() then
				screen:begin_backing_out()
			end
		end,
	},
}
