--!strict
--[[
	SkyMood — the sky follows the big moments: a comet on its way turns the bright afternoon into
	a violet dusk with stars coming out, and the day comes back once the comet is over.

	  SkyMood.goal(mood)          pure: the Lighting / Atmosphere values of "day" or "dusk"
	  SkyMood.set(mood, seconds)  tweens this client's sky there (local only: nothing replicates)

	Day values come from GameConfig.World (the same ones WorldService applies on the server), so
	the day after a comet is exactly the day before it. Cosmetic: a failed tween leaves the sky as
	it is.
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)

export type Mood = "day" | "dusk"

export type Goal = {
	lighting: { ClockTime: number },
	atmosphere: { Color: Color3, Decay: Color3 },
}

local SkyMood = {}

local current: Mood = "day"
local tweens: { Tween } = {}

function SkyMood.goal(mood: Mood): Goal
	local world = GameConfig.World
	if mood == "dusk" then
		return {
			lighting = { ClockTime = world.DuskClockTime },
			atmosphere = { Color = world.DuskAtmosphereColor, Decay = world.DuskAtmosphereDecay },
		}
	end
	return {
		lighting = { ClockTime = world.ClockTime },
		atmosphere = { Color = world.AtmosphereColor, Decay = world.AtmosphereDecay },
	}
end

function SkyMood.current(): Mood
	return current
end

function SkyMood.set(mood: Mood, seconds: number)
	if mood == current then
		return
	end
	current = mood
	for _, tween in tweens do
		tween:Cancel()
	end
	table.clear(tweens)
	local goal = SkyMood.goal(mood)
	pcall(function()
		local info = TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
		table.insert(tweens, TweenService:Create(Lighting, info, goal.lighting))
		local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
		if atmosphere then
			table.insert(tweens, TweenService:Create(atmosphere, info, goal.atmosphere))
		end
		for _, tween in tweens do
			tween:Play()
		end
	end)
end

return SkyMood
