--!strict
--[[
	SkyMood: comets bring a dusk, then the exact same day comes back.
	Playtest 2026-11-28 (owner): "le terrain est vraiment moche" — the permanent violet dusk made
	every zone dark; the day is now bright and the dusk is kept for comets.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local SkyMood = require(StarterPlayer.StarterPlayerScripts.Client.Effects.SkyMood)

return function()
	describe("SkyMood.goal", function()
		it("returns to the server's daylight values", function()
			local day = SkyMood.goal("day")
			expect(day.lighting.ClockTime).to.equal(GameConfig.World.ClockTime)
			expect(day.atmosphere.Color).to.equal(GameConfig.World.AtmosphereColor)
			expect(day.atmosphere.Decay).to.equal(GameConfig.World.AtmosphereDecay)
		end)

		it("sets the sun lower for a comet, in the evening", function()
			local dusk = SkyMood.goal("dusk")
			expect(dusk.lighting.ClockTime > GameConfig.World.ClockTime).to.equal(true)
			expect(dusk.lighting.ClockTime < 19).to.equal(true)
			expect(dusk.atmosphere.Color).to.equal(GameConfig.World.DuskAtmosphereColor)
		end)

		it("starts in daylight", function()
			expect(SkyMood.current()).to.equal("day")
		end)
	end)
end
