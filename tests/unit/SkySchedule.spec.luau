--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseLayout = require(ServerScriptService.Server.Systems.Base.BaseLayout)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MapLayout = require(ServerScriptService.Server.Systems.Map.MapLayout)
local Prng = require(ReplicatedStorage.Shared.Utils.Prng)
local SkySchedule = require(ServerScriptService.Server.Systems.Shards.SkySchedule)
local Zones = require(ReplicatedStorage.Shared.Config.Zones)

local events = GameConfig.Events

local function always(_tile: MapLayout.Tile): boolean
	return true
end

return function()
	local layout = MapLayout.generate(GameConfig.Map)

	describe("SkySchedule.meteorCount", function()
		it("scales with players and is capped", function()
			expect(SkySchedule.meteorCount(0, events)).to.equal(events.MeteorBase)
			expect(SkySchedule.meteorCount(2, events)).to.equal(events.MeteorBase + 2 * events.MeteorPerPlayer)
			expect(SkySchedule.meteorCount(1000, events)).to.equal(events.MeteorMax)
		end)
	end)

	describe("SkySchedule.meteorImpacts", function()
		it("lands on distinct free tiles with rarities allowed in each zone", function()
			local impacts = SkySchedule.meteorImpacts(Prng.new(3), layout, 40, always)
			expect(#impacts).to.equal(40)
			local seen: { [MapLayout.Tile]: boolean } = {}
			for _, impact in impacts do
				expect(seen[impact.tile]).to.equal(nil)
				seen[impact.tile] = true
				expect(impact.isComet).to.equal(false)
				expect(impact.tile.tier >= 1).to.equal(true)
				expect(Zones.get(impact.tile.tier).weights[impact.rarity] > 0).to.equal(true)
			end
		end)

		it("spreads impacts over every zone", function()
			local perZone: { [number]: number } = {}
			for _, impact in SkySchedule.meteorImpacts(Prng.new(8), layout, 200, always) do
				perZone[impact.tile.tier] = (perZone[impact.tile.tier] or 0) + 1
			end
			for tier = 1, Zones.COUNT do
				expect((perZone[tier] or 0) > 0).to.equal(true)
			end
			expect(perZone[1] > perZone[Zones.COUNT]).to.equal(true)
		end)

		it("respects occupied tiles", function()
			local impacts = SkySchedule.meteorImpacts(Prng.new(4), layout, 10, function()
				return false
			end)
			expect(#impacts).to.equal(0)
		end)

		it("rolls rarer shards and more shinies during a lucky storm", function()
			local function tally(luck: number?): (number, number)
				local rare, shiny = 0, 0
				for seed = 1, 20 do
					for _, impact in SkySchedule.meteorImpacts(Prng.new(seed), layout, 40, always, luck) do
						local commonest = 1
						for index, weight in Zones.get(math.max(1, impact.tile.tier)).weights do
							if weight > 0 then
								commonest = index
								break
							end
						end
						if impact.rarity > commonest then
							rare += 1
						end
						if impact.shiny then
							shiny += 1
						end
					end
				end
				return rare, shiny
			end
			local rareNormal, shinyNormal = tally(nil)
			local rareLucky, shinyLucky = tally(2)
			expect(rareLucky > rareNormal * 1.2).to.equal(true)
			expect(shinyLucky > shinyNormal).to.equal(true)
		end)

		it("is deterministic for a seed", function()
			local a = SkySchedule.meteorImpacts(Prng.new(21), layout, 12, always)
			local b = SkySchedule.meteorImpacts(Prng.new(21), layout, 12, always)
			for index, impact in a do
				expect(impact.tile).to.equal(b[index].tile)
				expect(impact.rarity).to.equal(b[index].rarity)
			end
		end)
	end)

	describe("SkySchedule.cometImpacts", function()
		it("drops one comet core outside the meadow plus scattered shards around it", function()
			local impacts = SkySchedule.cometImpacts(Prng.new(5), layout, events, always)
			expect(#impacts).to.equal(1 + events.CometScatter)
			local core = impacts[1]
			expect(core.isComet).to.equal(true)
			expect(core.tile.tier >= 2).to.equal(true)
			expect(Zones.COMET_WEIGHTS[core.rarity] > 0).to.equal(true)
			for index = 2, #impacts do
				local impact = impacts[index]
				expect(impact.isComet).to.equal(false)
				local dx, dz = impact.tile.gridX - core.tile.gridX, impact.tile.gridZ - core.tile.gridZ
				expect(dx * dx + dz * dz <= 9).to.equal(true)
			end
		end)

		it("returns nothing when no tile is free", function()
			local impacts = SkySchedule.cometImpacts(Prng.new(5), layout, events, function()
				return false
			end)
			expect(#impacts).to.equal(0)
		end)
	end)

	describe("SkySchedule.starterImpacts (playtest #5: first shards were 108 studs away)", function()
		local plots = BaseLayout.generate(GameConfig.Base)

		it("drops commons in the meadow just outside every base", function()
			for _, plot in plots do
				local impacts = SkySchedule.starterImpacts(
					layout,
					plot.x,
					plot.z,
					events.StarterShards,
					events.StarterMinDistance,
					events.StarterSpacing,
					always
				)
				expect(#impacts).to.equal(events.StarterShards)
				for _, impact in impacts do
					expect(impact.tile.tier).to.equal(1)
					expect(impact.rarity).to.equal(1)
					expect(impact.isComet).to.equal(false)
					local distance = math.sqrt((impact.tile.x - plot.x) ^ 2 + (impact.tile.z - plot.z) ^ 2)
					expect(distance >= events.StarterMinDistance).to.equal(true)
					-- A short walk, not a trek across the meadow.
					expect(distance < 70).to.equal(true)
				end
			end
		end)

		it("spaces the shards apart and skips busy tiles", function()
			local plot = plots[1]
			local busy: { [MapLayout.Tile]: boolean } = {}
			local first = SkySchedule.starterImpacts(layout, plot.x, plot.z, 1, events.StarterMinDistance, 12, always)
			busy[first[1].tile] = true
			local impacts = SkySchedule.starterImpacts(
				layout,
				plot.x,
				plot.z,
				3,
				events.StarterMinDistance,
				12,
				function(tile)
					return not busy[tile]
				end
			)
			for i, a in impacts do
				expect(busy[a.tile]).to.equal(nil)
				for j, b in impacts do
					if i ~= j then
						local apart = math.sqrt((a.tile.x - b.tile.x) ^ 2 + (a.tile.z - b.tile.z) ^ 2)
						expect(apart >= 12).to.equal(true)
					end
				end
			end
		end)

		it("returns nothing when no tile is free", function()
			local none = SkySchedule.starterImpacts(layout, 0, 0, 3, 24, 12, function()
				return false
			end)
			expect(#none).to.equal(0)
		end)
	end)
end
