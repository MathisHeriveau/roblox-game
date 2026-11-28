--!strict
--[[
	HatchHype: how big the moment is when a shard hatches a Starling.
	Owner, 2026-11-28: "il n'y a pas assez d'attractivité, je veux que les gosses soient fous" — a
	hatch was a single toast, even for a Cosmic.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HatchHype = require(ReplicatedStorage.Shared.Game.HatchHype)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)

return function()
	describe("HatchHype.reveal", function()
		it("grows with rarity: commons pop, Epics fill the screen, Mythics shake it", function()
			local common = HatchHype.reveal(1, false)
			local epic = HatchHype.reveal(3, false)
			local mythic = HatchHype.reveal(5, false)
			expect(common.tier).to.equal(1)
			expect(epic.tier).to.equal(2)
			expect(mythic.tier).to.equal(3)
			expect(common.shake).to.equal(0)
			expect(mythic.shake > 0).to.equal(true)
			expect(common.seconds < epic.seconds and epic.seconds < mythic.seconds).to.equal(true)
			expect(common.confetti < epic.confetti and epic.confetti < mythic.confetti).to.equal(true)
		end)

		it("names the rarity in capitals, shiny first, and a shiny counts as two rarities more", function()
			expect(HatchHype.reveal(4, false).title).to.equal("LEGENDARY!")
			local shiny = HatchHype.reveal(3, true)
			expect(shiny.title).to.equal("SHINY EPIC!")
			expect(shiny.tier).to.equal(HatchHype.reveal(5, false).tier)
		end)

		it("raises the pitch with every rarity", function()
			local last = 0
			for _, rarity in Rarities.list do
				local pitch = HatchHype.reveal(rarity.id, false).pitch
				expect(pitch > last).to.equal(true)
				last = pitch
			end
		end)

		it("falls back to a common reveal for an unknown rarity", function()
			expect(HatchHype.reveal(0, false).title).to.equal("COMMON!")
			expect(HatchHype.reveal(99, false).tier).to.equal(1)
			expect(HatchHype.reveal(0 / 0, false).tier).to.equal(1)
		end)
	end)

	describe("HatchHype.announces", function()
		it("tells the whole server about Legendaries and better, and about shinies from Rare up", function()
			expect(HatchHype.announces(3, false)).to.equal(false)
			expect(HatchHype.announces(4, false)).to.equal(true)
			expect(HatchHype.announces(6, false)).to.equal(true)
			expect(HatchHype.announces(1, true)).to.equal(false)
			expect(HatchHype.announces(2, true)).to.equal(true)
		end)
	end)

	describe("HatchHype.best", function()
		it("picks the most valuable hatch of a delivery (a shiny beats one rarity up)", function()
			expect(HatchHype.best({})).to.equal(nil)
			expect(HatchHype.best({ { rarity = 1, shiny = false } })).to.equal(1)
			expect(HatchHype.best({
				{ rarity = 2, shiny = false },
				{ rarity = 4, shiny = false },
				{ rarity = 3, shiny = false },
			})).to.equal(2)
			expect(HatchHype.best({
				{ rarity = 4, shiny = false },
				{ rarity = 3, shiny = true },
			})).to.equal(2)
		end)
	end)
end
