--!strict
--[[
	HudFeedback — what the HUD should celebrate between two PlayerState snapshots: a level up
	(toast + chime + badge pop), coins going up (coin pill pop) and new Starlings at home (chime +
	sparkle). Pure.

	The first snapshot of a session never celebrates (joining is not levelling up), and only
	increases count: a purchase or a rebirth lowers coins silently.

	API: HudFeedback.compare(previous?, current)
	       -> { levelUp: number?, coinsGained: number, starlingsGained: number }
]]

export type Snapshot = {
	level: number,
	coins: number,
	-- Starlings at home (optional: older callers only track level and coins).
	starlings: number?,
}

export type Feedback = {
	-- The new level when it went up, else nil.
	levelUp: number?,
	coinsGained: number,
	starlingsGained: number,
}

local HudFeedback = {}

function HudFeedback.compare(previous: Snapshot?, current: Snapshot): Feedback
	if previous == nil then
		return { levelUp = nil, coinsGained = 0, starlingsGained = 0 }
	end
	local before, after = previous.starlings, current.starlings
	return {
		levelUp = if current.level > previous.level then current.level else nil,
		coinsGained = math.max(0, current.coins - previous.coins),
		starlingsGained = if before and after then math.max(0, after - before) else 0,
	}
end

return table.freeze(HudFeedback)
