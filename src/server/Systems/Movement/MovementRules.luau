--!strict
--[[
	MovementRules — the server's "could this player really be here?" envelope (anti speed /
	teleport / fly hacks). Pure: positions, times and pads in, an updated Track out.

	Characters are simulated by their own client, so a cheater can put theirs anywhere. The server
	keeps, per player, the last position it trusted. A new position is trusted when it is
	reachable from there at the player's walk speed (server-set Humanoid.WalkSpeed, boosts
	included) with a tolerance, plus a small slack bucket (SlackStuds) that refills at that speed
	and is spent by movement — a per-step slack would add up to a speed hack of its own.
	Otherwise the player is untrusted and the trusted point stays where it was. Time keeps running, so an untrusted player becomes trusted again as
	soon as an honest walk could have covered the distance: a teleport or a speed hack saves no
	time at all, and an honest player caught by a lag spike only waits a fraction of a second.

	Allowances, so honest play is never refused:
	  - jump pads: near a pad (trusted point within PadTriggerStuds) a flight is armed for the
	    pad's flight time + a margin: the player may move as fast as the launch, but only within
	    CorridorStuds of the pad's straight path to its target;
	  - bump knockback: BumpService grants extra studs for a few seconds (grant); every step
	    spends what it uses beyond the walking allowance, so the burst cannot be reused;
	  - respawns: the service starts a new track for every new character.
	Horizontal only: falling and jumping are free; flying sideways is bounded like walking.

	API:
	  MovementRules.LIMITS
	  MovementRules.new(x, z, now) -> Track
	  MovementRules.step(track, x, z, now, walkSpeed, pads) -> Track   (copy; trusted = verdict)
	  MovementRules.grant(track, studs, now, seconds) -> Track
	  MovementRules.padFromLayout(jumpPad) -> Pad
	  MovementRules.distanceToSegment(px, pz, ax, az, bx, bz) -> number
]]

local MapLayout = require(script.Parent.Parent.Map.MapLayout)

export type Pad = {
	x: number,
	z: number,
	toX: number,
	toZ: number,
	-- Horizontal launch speed (studs/s).
	speed: number,
	flightTime: number,
}

export type Track = {
	-- Last trusted horizontal position and when it was trusted.
	x: number,
	z: number,
	at: number,
	-- Slack studs left at `at` (0..SlackStuds), refilled at walking speed.
	slack: number,
	-- Extra studs (knockback) usable until creditUntil, spent as they are used.
	credit: number,
	creditUntil: number,
	flight: Pad?,
	flightUntil: number,
	trusted: boolean,
}

local LIMITS = table.freeze({
	-- Speed tolerance over the server walk speed (network jitter, slopes, air control).
	Tolerance = 1.35,
	-- Slack bucket (replication bursts, physics nudges): at least SlackStuds, or SlackSeconds of
	-- motion at the allowed speed (positions reach the server in bursts, bigger when fast).
	SlackStuds = 6,
	SlackSeconds = 0.25,
	-- A pad flight is armed when the trusted point is this close to a pad's centre.
	PadTriggerStuds = 12,
	-- During a flight the player must stay this close to the pad's straight path.
	CorridorStuds = 28,
	FlightMarginSeconds = 1.5,
})

local MovementRules = {
	LIMITS = LIMITS,
}

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

function MovementRules.new(x: number, z: number, now: number): Track
	return {
		x = x,
		z = z,
		at = now,
		slack = LIMITS.SlackStuds,
		credit = 0,
		creditUntil = 0,
		flight = nil,
		flightUntil = 0,
		trusted = true,
	}
end

local function copy(track: Track): Track
	return {
		x = track.x,
		z = track.z,
		at = track.at,
		slack = track.slack,
		credit = track.credit,
		creditUntil = track.creditUntil,
		flight = track.flight,
		flightUntil = track.flightUntil,
		trusted = track.trusted,
	}
end

function MovementRules.distanceToSegment(px: number, pz: number, ax: number, az: number, bx: number, bz: number): number
	local dx, dz = bx - ax, bz - az
	local lengthSquared = dx * dx + dz * dz
	local t = 0
	if lengthSquared > 0 then
		t = math.clamp(((px - ax) * dx + (pz - az) * dz) / lengthSquared, 0, 1)
	end
	local cx, cz = ax + dx * t, az + dz * t
	return math.sqrt((px - cx) ^ 2 + (pz - cz) ^ 2)
end

function MovementRules.padFromLayout(pad: MapLayout.JumpPad): Pad
	return {
		x = pad.position.x,
		z = pad.position.z,
		toX = pad.target.x,
		toZ = pad.target.z,
		speed = math.sqrt(pad.velocity.x ^ 2 + pad.velocity.z ^ 2),
		flightTime = pad.flightTime,
	}
end

local function nearestPad(x: number, z: number, pads: { Pad }): Pad?
	local best: Pad? = nil
	local bestDistance = LIMITS.PadTriggerStuds
	for _, pad in pads do
		local distance = math.sqrt((pad.x - x) ^ 2 + (pad.z - z) ^ 2)
		if distance <= bestDistance then
			best, bestDistance = pad, distance
		end
	end
	return best
end

function MovementRules.step(track: Track, x: number, z: number, now: number, walkSpeed: number, pads: { Pad }): Track
	local result = copy(track)
	if not finite(x) or not finite(z) or not finite(now) then
		result.trusted = false
		return result
	end
	local speed = if finite(walkSpeed) and walkSpeed > 0 then walkSpeed else 0

	-- Standing at a pad arms its flight (re-armed while the player stays near it).
	if result.flight == nil or now > result.flightUntil then
		local pad = nearestPad(result.x, result.z, pads)
		if pad then
			result.flight = pad
			result.flightUntil = now + pad.flightTime + LIMITS.FlightMarginSeconds
		else
			result.flight = nil
		end
	end

	local elapsed = math.max(0, now - result.at)
	local distance = math.sqrt((x - result.x) ^ 2 + (z - result.z) ^ 2)
	local credit = if now <= result.creditUntil then result.credit else 0
	-- Walking allowance; during a flight, the launch speed but only along the pad's path.
	local rate = speed * LIMITS.Tolerance
	local flight = result.flight
	if flight and now <= result.flightUntil and distance > result.slack + rate * elapsed then
		local onPath = MovementRules.distanceToSegment(x, z, flight.x, flight.z, flight.toX, flight.toZ)
			<= LIMITS.CorridorStuds
		if onPath then
			rate = math.max(speed, flight.speed) * LIMITS.Tolerance
		end
	end
	local capacity = math.max(LIMITS.SlackStuds, rate * LIMITS.SlackSeconds)
	local allowance = math.min(result.slack, capacity) + rate * elapsed

	if distance <= allowance + credit then
		result.x, result.z, result.at = x, z, now
		result.slack = math.clamp(allowance - distance, 0, capacity)
		result.credit = credit - math.max(0, distance - allowance)
		result.trusted = true
	else
		result.trusted = false
	end
	return result
end

function MovementRules.grant(track: Track, studs: number, now: number, seconds: number): Track
	local result = copy(track)
	if finite(studs) and studs > 0 and finite(now) and finite(seconds) and seconds > 0 then
		local current = if now <= result.creditUntil then result.credit else 0
		result.credit = current + studs
		result.creditUntil = now + seconds
	end
	return result
end

return table.freeze(MovementRules)
