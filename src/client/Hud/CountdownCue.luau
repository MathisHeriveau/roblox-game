--!strict
--[[
	CountdownCue — the last seconds before a meteor shower tick audibly (5, 4, 3, 2, 1), so the
	wait has a build-up instead of silence. Pure: called every HUD refresh with the seconds left,
	it says when to tick and which second it was.

	API: CountdownCue.TICK_FROM
	     CountdownCue.step(lastSecond?, remaining?) -> (tick: number?, lastSecond: number?)
	       `tick` is the second to announce (1..TICK_FROM), once per second; keep the returned
	       `lastSecond` for the next call.
]]

local CountdownCue = {
	TICK_FROM = 5,
}

function CountdownCue.step(lastSecond: number?, remaining: number?): (number?, number?)
	if remaining == nil or remaining ~= remaining then
		return nil, lastSecond
	end
	local second = math.max(0, math.ceil(remaining))
	if second == lastSecond then
		return nil, lastSecond
	end
	if second >= 1 and second <= CountdownCue.TICK_FROM then
		return second, second
	end
	return nil, second
end

return table.freeze(CountdownCue)
