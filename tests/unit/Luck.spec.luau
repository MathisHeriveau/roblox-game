--!strict
--[[
	Luck: the ⚡ LUCKY STORM, a server-wide window of better odds and faster showers that everyone
	sees coming. Owner, 2026-11-28: "je veux que les gosses soient fous dans le jeu".
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Luck = require(ReplicatedStorage.Shared.Game.Luck)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)

local CONFIG = {
	LuckFirstSeconds = 150,
	LuckIntervalSeconds = 540,
	LuckDurationSeconds = 150,
	LuckWarnSeconds = 60,
}

return function()
	describe("Luck.weights", function()
		it("leaves the odds alone without luck", function()
			local weights = Luck.weights({ 70, 25, 5, 0, 0, 0 }, 1)
			expect(weights[1]).to.equal(70)
			expect(weights[2]).to.equal(25)
			expect(weights[3]).to.equal(5)
		end)

		it("multiplies everything rarer than the zone's most common rarity", function()
			local weights = Luck.weights({ 0, 35, 40, 20, 5, 0 }, 2)
			expect(weights[1]).to.equal(0)
			expect(weights[2]).to.equal(35)
			expect(weights[3]).to.equal(80)
			expect(weights[4]).to.equal(40)
			expect(weights[5]).to.equal(10)
			expect(weights[6]).to.equal(0)
		end)

		it("never mutates the zone's frozen table and ignores a bad multiplier", function()
			local zone = table.freeze({ 70, 25, 5 })
			local weights = Luck.weights(zone, 2)
			expect(zone[2]).to.equal(25)
			expect(weights[2]).to.equal(50)
			expect(Luck.weights(zone, 0 / 0)[2]).to.equal(25)
			expect(Luck.weights(zone, -3)[2]).to.equal(25)
			expect(Luck.weights(zone, math.huge)[2]).to.equal(25)
		end)
	end)

	describe("Luck.shinyChance", function()
		it("multiplies the shiny chance, capped", function()
			expect(Luck.shinyChance(1)).to.equal(Rarities.SHINY_CHANCE)
			expect(Luck.shinyChance(2)).to.equal(Rarities.SHINY_CHANCE * 2)
			expect(Luck.shinyChance(1000) <= 0.5).to.equal(true)
			expect(Luck.shinyChance(0 / 0)).to.equal(Rarities.SHINY_CHANCE)
		end)
	end)

	describe("Luck schedule", function()
		it("opens the first storm a while after boot, then one every interval", function()
			local startsAt, endsAt = Luck.firstWindow(1000, CONFIG)
			expect(startsAt).to.equal(1150)
			expect(endsAt).to.equal(1300)
			local nextStart, nextEnd = Luck.nextWindow(startsAt, CONFIG)
			expect(nextStart).to.equal(1690)
			expect(nextEnd).to.equal(1840)
		end)

		it("says whether a storm is coming, on, or not soon", function()
			expect(Luck.status(1000, 1150, 1300, CONFIG).phase).to.equal("none")
			local soon = Luck.status(1100, 1150, 1300, CONFIG)
			expect(soon.phase).to.equal("soon")
			expect(soon.seconds).to.equal(50)
			local on = Luck.status(1200, 1150, 1300, CONFIG)
			expect(on.phase).to.equal("active")
			expect(on.seconds).to.equal(100)
			expect(Luck.status(1300, 1150, 1300, CONFIG).phase).to.equal("none")
		end)

		it("treats missing or broken times as no storm", function()
			expect(Luck.status(1000, nil, nil, CONFIG).phase).to.equal("none")
			expect(Luck.status(1000, 0 / 0, 1300, CONFIG).phase).to.equal("none")
		end)
	end)
end
