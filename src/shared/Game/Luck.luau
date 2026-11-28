--!strict
--[[
	Luck — the ⚡ LUCKY STORM: every LuckIntervalSeconds the whole server gets LuckDurationSeconds
	of better odds (and, in SkyEventService, faster meteor showers), announced LuckWarnSeconds
	ahead so players gather for it. Pure: odds, schedule and the phase shown by the HUD.

	"x2 luck" doubles every rarity rarer than the zone's most common one (relative to it), and
	the shiny chance (capped at MAX_SHINY_CHANCE).

	API:
	  Luck.weights(weights, multiplier) -> { number }     (a new table)
	  Luck.shinyChance(multiplier) -> number
	  Luck.firstWindow(now, config) -> (startsAt, endsAt)
	  Luck.nextWindow(previousStart, config) -> (startsAt, endsAt)
	  Luck.status(now, startsAt?, endsAt?, config) -> { phase: "none" | "soon" | "active", seconds }
]]

local Rarities = require(script.Parent.Parent.Config.Rarities)

export type Config = {
	LuckFirstSeconds: number,
	LuckIntervalSeconds: number,
	LuckDurationSeconds: number,
	LuckWarnSeconds: number,
}

export type Phase = "none" | "soon" | "active"
export type Status = {
	phase: Phase,
	-- Seconds until the storm (soon) or until it ends (active); 0 otherwise.
	seconds: number,
}

local MAX_SHINY_CHANCE = 0.5
-- A multiplier past this is a config mistake, not luck.
local MAX_MULTIPLIER = 100

local Luck = {}

local function validMultiplier(multiplier: number): number
	if multiplier ~= multiplier or multiplier < 1 or multiplier > MAX_MULTIPLIER then
		return 1
	end
	return multiplier
end

local function finite(value: unknown): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function Luck.weights(weights: { number }, multiplier: number): { number }
	local factor = validMultiplier(multiplier)
	local result = table.clone(weights)
	local seenCommonest = false
	for index, weight in result do
		if weight > 0 then
			if seenCommonest then
				result[index] = weight * factor
			end
			seenCommonest = true
		end
	end
	return result
end

function Luck.shinyChance(multiplier: number): number
	return math.min(MAX_SHINY_CHANCE, Rarities.SHINY_CHANCE * validMultiplier(multiplier))
end

function Luck.firstWindow(now: number, config: Config): (number, number)
	local startsAt = now + config.LuckFirstSeconds
	return startsAt, startsAt + config.LuckDurationSeconds
end

function Luck.nextWindow(previousStart: number, config: Config): (number, number)
	local startsAt = previousStart + config.LuckIntervalSeconds
	return startsAt, startsAt + config.LuckDurationSeconds
end

function Luck.status(now: number, startsAt: number?, endsAt: number?, config: Config): Status
	if not finite(now) or not finite(startsAt) or not finite(endsAt) then
		return { phase = "none", seconds = 0 }
	end
	local start, finish = startsAt :: number, endsAt :: number
	if now >= start and now < finish then
		return { phase = "active", seconds = finish - now }
	elseif now < start and start - now <= config.LuckWarnSeconds then
		return { phase = "soon", seconds = start - now }
	end
	return { phase = "none", seconds = 0 }
end

return table.freeze(Luck)
