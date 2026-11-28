--!strict
--[[
	SkySchedule — pure decisions for meteor showers and comets: how many shards, where they land
	and what rarity they are. Driven by an injected Prng so every outcome is reproducible in tests.
	Also the welcome drop: a brand-new player's first shards land in the meadow right outside
	their base (playtest #5: the nearest grabbable shard was 108 studs away, most were locked).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Luck = require(ReplicatedStorage.Shared.Game.Luck)
local MapLayout = require(ServerScriptService.Server.Systems.Map.MapLayout)
local Prng = require(ReplicatedStorage.Shared.Utils.Prng)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local RarityRoll = require(ReplicatedStorage.Shared.Game.RarityRoll)
local Zones = require(ReplicatedStorage.Shared.Config.Zones)

export type Impact = {
	tile: MapLayout.Tile,
	rarity: number,
	shiny: boolean,
	isComet: boolean,
}

export type EventsConfig = {
	MeteorBase: number,
	MeteorPerPlayer: number,
	MeteorMax: number,
	CometScatter: number,
}

local SkySchedule = {}

function SkySchedule.meteorCount(playerCount: number, config: EventsConfig): number
	return math.min(config.MeteorMax, config.MeteorBase + config.MeteorPerPlayer * math.max(0, playerCount))
end

-- `luck` (default 1): the ⚡ LUCKY STORM multiplier (Luck).
function SkySchedule.rollShiny(rng: Prng.Prng, luck: number?): boolean
	return rng:nextNumber() < (if luck then Luck.shinyChance(luck) else Rarities.SHINY_CHANCE)
end

local function zoneShares(): { number }
	local shares = {}
	for _, zone in Zones.list do
		table.insert(shares, zone.impactShare)
	end
	return shares
end

-- Picks a random free tile in `tier`, or nil when that zone has no free tile.
local function pickFreeTile(
	rng: Prng.Prng,
	candidates: { MapLayout.Tile },
	isFree: (MapLayout.Tile) -> boolean
): MapLayout.Tile?
	if #candidates == 0 then
		return nil
	end
	-- A few random probes first (cheap), then a deterministic scan from a random start.
	for _ = 1, 8 do
		local tile = candidates[rng:nextInteger(1, #candidates)]
		if isFree(tile) then
			return tile
		end
	end
	local start = rng:nextInteger(1, #candidates)
	for offset = 0, #candidates - 1 do
		local tile = candidates[(start + offset - 1) % #candidates + 1]
		if isFree(tile) then
			return tile
		end
	end
	return nil
end

-- Meteor shower: `count` impacts spread over zones by impactShare, each on a distinct free tile.
-- `luck` (default 1) improves rarities and the shiny chance (Luck).
function SkySchedule.meteorImpacts(
	rng: Prng.Prng,
	layout: MapLayout.Layout,
	count: number,
	isFree: (MapLayout.Tile) -> boolean,
	luck: number?
): { Impact }
	local impacts: { Impact } = {}
	local taken: { [MapLayout.Tile]: boolean } = {}
	local shares = zoneShares()
	local function free(tile: MapLayout.Tile): boolean
		return not taken[tile] and isFree(tile)
	end
	for _ = 1, count do
		local tier = RarityRoll.pick(rng, shares)
		local tile = pickFreeTile(rng, layout.impactCandidates[tier], free)
		if tile then
			taken[tile] = true
			table.insert(impacts, {
				tile = tile,
				rarity = RarityRoll.pick(rng, Luck.weights(Zones.get(tier).weights, luck or 1)),
				shiny = SkySchedule.rollShiny(rng, luck),
				isComet = false,
			})
		end
	end
	return impacts
end

-- Comet: a crater in zones 2..COUNT with one comet core plus `CometScatter` regular shards around.
function SkySchedule.cometImpacts(
	rng: Prng.Prng,
	layout: MapLayout.Layout,
	config: EventsConfig,
	isFree: (MapLayout.Tile) -> boolean,
	luck: number?
): { Impact }
	local candidates: { MapLayout.Tile } = {}
	for tier = 2, Zones.COUNT do
		for _, tile in layout.impactCandidates[tier] do
			table.insert(candidates, tile)
		end
	end
	local center = pickFreeTile(rng, candidates, isFree)
	if center == nil then
		return {}
	end

	local impacts: { Impact } = {
		{
			tile = center,
			rarity = RarityRoll.pick(rng, Luck.weights(Zones.COMET_WEIGHTS, luck or 1)),
			shiny = SkySchedule.rollShiny(rng, luck),
			isComet = true,
		},
	}
	local taken: { [MapLayout.Tile]: boolean } = { [center] = true }

	-- Ring of shards on nearby free tiles of any walkable zone.
	local nearby: { MapLayout.Tile } = {}
	for tier = 1, Zones.COUNT do
		for _, tile in layout.impactCandidates[tier] do
			local dx, dz = tile.gridX - center.gridX, tile.gridZ - center.gridZ
			if dx * dx + dz * dz <= 9 and tile ~= center then
				table.insert(nearby, tile)
			end
		end
	end
	for _ = 1, config.CometScatter do
		local tile = pickFreeTile(rng, nearby, function(candidate)
			return not taken[candidate] and isFree(candidate)
		end)
		if tile == nil then
			break
		end
		taken[tile] = true
		table.insert(impacts, {
			tile = tile,
			rarity = RarityRoll.pick(rng, Luck.weights(Zones.get(math.max(1, tile.tier)).weights, luck or 1)),
			shiny = SkySchedule.rollShiny(rng, luck),
			isComet = false,
		})
	end
	return impacts
end

-- Welcome drop: `count` common shards on free first-zone tiles closest to (x, z), at least
-- `minDistance` studs from it (outside the base) and `spacing` studs from each other.
function SkySchedule.starterImpacts(
	layout: MapLayout.Layout,
	x: number,
	z: number,
	count: number,
	minDistance: number,
	spacing: number,
	isFree: (MapLayout.Tile) -> boolean
): { Impact }
	local candidates = {}
	local meadow: { MapLayout.Tile } = layout.impactCandidates[1] or {}
	for _, tile in meadow do
		local distance = math.sqrt((tile.x - x) ^ 2 + (tile.z - z) ^ 2)
		if distance >= minDistance and isFree(tile) then
			table.insert(candidates, { tile = tile, distance = distance })
		end
	end
	table.sort(candidates, function(a, b)
		return a.distance < b.distance
	end)
	local impacts: { Impact } = {}
	for _, candidate in candidates do
		if #impacts >= count then
			break
		end
		local tile = candidate.tile
		local apart = true
		for _, impact in impacts do
			if math.sqrt((impact.tile.x - tile.x) ^ 2 + (impact.tile.z - tile.z) ^ 2) < spacing then
				apart = false
				break
			end
		end
		if apart then
			table.insert(impacts, { tile = tile, rarity = 1, shiny = false, isComet = false })
		end
	end
	return impacts
end

return table.freeze(SkySchedule)
