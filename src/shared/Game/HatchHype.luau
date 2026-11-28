--!strict
--[[
	HatchHype — how big the moment is when a delivered shard hatches a Starling. Pure: the server
	uses it to pick the delivery's best hatch and whether the whole server hears about it; the
	client uses it to size the reveal (HatchController).

	Hype score = rarity id, + 2 for a shiny (a shiny is worth 3x: about two rarities up in feel).
	  tier 1 (score 1-2)   a quick card: commons are most hatches and must not stop play
	  tier 2 (score 3-4)   the full-screen reveal (dim, rays, confetti)
	  tier 3 (score 5+)    the same, longer, with a camera shake and a boom
	Announced to everyone from score 4 (Legendary, or a shiny Rare and up).

	API:
	  HatchHype.reveal(rarity, shiny) -> Reveal
	  HatchHype.announces(rarity, shiny) -> boolean
	  HatchHype.best(hatches) -> number?      (index of the most valuable hatch)
]]

local Rarities = require(script.Parent.Parent.Config.Rarities)

export type Hatch = {
	rarity: number,
	shiny: boolean,
}

export type Reveal = {
	tier: number,
	title: string,
	seconds: number,
	-- Camera shake intensity, 0 = none.
	shake: number,
	confetti: number,
	-- PlaybackSpeed of the reveal sound: rarer sounds higher.
	pitch: number,
}

local SHINY_BONUS = 2
local ANNOUNCE_FROM_SCORE = 4

local TIERS = table.freeze({
	{ seconds = 1.6, shake = 0, confetti = 14 },
	{ seconds = 2.6, shake = 0, confetti = 40 },
	{ seconds = 3.4, shake = 1.2, confetti = 80 },
})

local HatchHype = {}

local function rarityOf(rarity: number): number
	return if Rarities.isValid(rarity) then rarity else 1
end

local function score(rarity: number, shiny: boolean): number
	return rarityOf(rarity) + (if shiny == true then SHINY_BONUS else 0)
end

function HatchHype.reveal(rarity: number, shiny: boolean): Reveal
	local points = score(rarity, shiny)
	local tier = if points >= 5 then 3 elseif points >= 3 then 2 else 1
	local settings = TIERS[tier]
	local name = string.upper(Rarities.get(rarityOf(rarity)).name)
	return {
		tier = tier,
		title = `{if shiny == true then "SHINY " else ""}{name}!`,
		seconds = settings.seconds,
		shake = settings.shake,
		confetti = settings.confetti,
		pitch = 0.85 + 0.12 * points,
	}
end

function HatchHype.announces(rarity: number, shiny: boolean): boolean
	return score(rarity, shiny) >= ANNOUNCE_FROM_SCORE
end

function HatchHype.best(hatches: { Hatch }): number?
	local bestIndex: number? = nil
	local bestScore = -math.huge
	for index, hatch in hatches do
		local points = score(hatch.rarity, hatch.shiny)
		if points > bestScore then
			bestIndex, bestScore = index, points
		end
	end
	return bestIndex
end

return table.freeze(HatchHype)
