--!strict
--[[
	HudFeedback — what the HUD should celebrate between two PlayerState snapshots: a level up
	(toast + chime + badge pop), coins going up (coin pill pop), new Starlings at home (chime +
	sparkle) and a rebirth (double chime, big golden ring). Pure.

	The first snapshot of a session never celebrates (joining is not levelling up), and only
	increases count: a purchase or a rebirth lowers coins silently.

	API: HudFeedback.compare(previous?, current)
	       -> { levelUp: number?, coinsGained: number, starlingsGained: number, rebirth: number? }
]]

export type Snapshot = {
	level: number,
	coins: number,
	-- Starlings at home and rebirths (optional: older callers only track level and coins).
	starlings: number?,
	rebirths: number?,
}

export type Feedback = {
	-- The new level when it went up, else nil.
	levelUp: number?,
	coinsGained: number,
	starlingsGained: number,
	-- The new rebirth count when the player just rebirthed, else nil.
	rebirth: number?,
}

local HudFeedback = {}

function HudFeedback.compare(previous: Snapshot?, current: Snapshot): Feedback
	if previous == nil then
		return { levelUp = nil, coinsGained = 0, starlingsGained = 0, rebirth = nil }
	end
	local before, after = previous.starlings, current.starlings
	local rebirthsBefore, rebirthsAfter = previous.rebirths, current.rebirths
	return {
		levelUp = if current.level > previous.level then current.level else nil,
		coinsGained = math.max(0, current.coins - previous.coins),
		starlingsGained = if before and after then math.max(0, after - before) else 0,
		rebirth = if rebirthsBefore and rebirthsAfter and rebirthsAfter > rebirthsBefore then rebirthsAfter else nil,
	}
end

return table.freeze(HudFeedback)
