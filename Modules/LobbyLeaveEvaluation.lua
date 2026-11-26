-- Moves this cabinet on from evaluation when a lobby controller asks, as if a
-- player had pressed Start. A cabinet on any other screen ignores it.

RegisterLobbyCommand("leaveEvaluation", function()
	local screen = SCREENMAN:GetTopScreen()
	if screen and screen:GetName() == "ScreenEvaluationStage" then
		screen:StartTransitioningScreen("SM_GoToNextScreen")
	end
end)
