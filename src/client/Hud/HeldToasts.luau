--!strict
--[[
	HeldToasts — toasts waiting for the title screen to close. The title is drawn over the toasts
	and a toast only lives a few seconds, so a message sent as the player's data loads ("Your
	Starlings earned 💰… while you were away!") would expire unseen behind it. Pure: a bounded list
	that keeps the newest `max` toasts (the stack shows that many anyway).

	API: HeldToasts.new(max) -> Held
	     HeldToasts.hold(held, toast)
	     HeldToasts.take(held) -> { Toast }   (arrival order; empties the list)
]]

export type Toast = {
	text: string,
	style: string,
	rarity: number?,
}

export type Held = {
	max: number,
	toasts: { Toast },
}

local HeldToasts = {}

function HeldToasts.new(max: number): Held
	assert(max >= 1, "HeldToasts.new: max must be at least 1")
	return { max = max, toasts = {} }
end

function HeldToasts.hold(held: Held, toast: Toast)
	table.insert(held.toasts, toast)
	if #held.toasts > held.max then
		table.remove(held.toasts, 1)
	end
end

function HeldToasts.take(held: Held): { Toast }
	local toasts = held.toasts
	held.toasts = {}
	return toasts
end

return table.freeze(HeldToasts)
