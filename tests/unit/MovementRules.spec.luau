--!strict
--[[
	MovementRules: the server's movement envelope (owner's note "Anti cheat").
	Cheats must save no time (teleport, speed, redirected pad flights); honest play — walking at
	any speed level, escape boosts, jump pad flights on the real island, knockback, lag — must
	never be refused.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Economy = require(ReplicatedStorage.Shared.Game.Economy)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MapLayout = require(ServerScriptService.Server.Systems.Map.MapLayout)
local MovementRules = require(ServerScriptService.Server.Systems.Movement.MovementRules)
local Upgrades = require(ReplicatedStorage.Shared.Config.Upgrades)

type Track = MovementRules.Track

local TICK = 0.1
local NO_PADS: { MovementRules.Pad } = {}

-- Walks from (x, z) along (dx, dz) at `speed` for `seconds`, one server tick at a time.
local function walk(
	track: Track,
	x: number,
	z: number,
	dx: number,
	dz: number,
	speed: number,
	seconds: number,
	now: number,
	walkSpeed: number
): (Track, number, number, number, boolean)
	local allTrusted = true
	local steps = math.floor(seconds / TICK + 0.5)
	for _ = 1, steps do
		now += TICK
		x += dx * speed * TICK
		z += dz * speed * TICK
		track = MovementRules.step(track, x, z, now, walkSpeed, NO_PADS)
		allTrusted = allTrusted and track.trusted
	end
	return track, x, z, now, allTrusted
end

return function()
	describe("MovementRules.step", function()
		it("trusts walking at the server walk speed, for every speed level and the escape boost", function()
			local speedUpgrade = Upgrades.get("speed")
			assert(speedUpgrade, "speed upgrade")
			local fastest = Economy.walkSpeed(speedUpgrade.maxLevel) * GameConfig.Bump.EscapeBoostFactor
			for _, speed in { Economy.walkSpeed(0), fastest } do
				local track = MovementRules.new(0, 0, 0)
				local _, _, _, _, trusted = walk(track, 0, 0, 0.6, 0.8, speed, 20, 0, speed)
				expect(trusted).to.equal(true)
			end
		end)

		it("does not let a teleport save any time", function()
			local walkSpeed = 18
			local track = MovementRules.new(0, 0, 0)
			track = MovementRules.step(track, 300, 0, 0.1, walkSpeed, NO_PADS)
			expect(track.trusted).to.equal(false)
			-- The trusted point stays behind until an honest walk could have covered the distance.
			expect(track.x).to.equal(0)
			local walkTime = 300 / (walkSpeed * MovementRules.LIMITS.Tolerance)
			track = MovementRules.step(track, 300, 0, walkTime * 0.8, walkSpeed, NO_PADS)
			expect(track.trusted).to.equal(false)
			track = MovementRules.step(track, 300, 0, walkTime + 0.1, walkSpeed, NO_PADS)
			expect(track.trusted).to.equal(true)
		end)

		it("stays untrusted while a speed hack keeps running, and recovers once it stops", function()
			local walkSpeed = 18
			local track = MovementRules.new(0, 0, 0)
			local x, now, everTrusted = 0, 0, false
			for _ = 1, 100 do
				now += TICK
				x += walkSpeed * 3 * TICK
				track = MovementRules.step(track, x, 0, now, walkSpeed, NO_PADS)
				everTrusted = everTrusted or (now > 1 and track.trusted)
			end
			expect(everTrusted).to.equal(false)
			-- Standing still: trusted again once the walk time has passed.
			track = MovementRules.step(
				track,
				x,
				0,
				now + x / (walkSpeed * MovementRules.LIMITS.Tolerance),
				walkSpeed,
				NO_PADS
			)
			expect(track.trusted).to.equal(true)
		end)

		it("tolerates a one second replication gap", function()
			local track = MovementRules.new(0, 0, 0)
			track = MovementRules.step(track, 0, 0, 0.1, 18, NO_PADS)
			-- Nothing arrives for a second, then the whole second of walking at once.
			track = MovementRules.step(track, 18, 0, 1.1, 18, NO_PADS)
			expect(track.trusted).to.equal(true)
		end)

		it("rejects NaN and infinite positions without moving the trusted point", function()
			local track = MovementRules.new(5, 5, 0)
			for _, bad in { 0 / 0, math.huge, -math.huge } do
				local result = MovementRules.step(track, bad, 0, 1, 18, NO_PADS)
				expect(result.trusted).to.equal(false)
				expect(result.x).to.equal(5)
			end
		end)

		it("treats a missing or broken walk speed as standing still", function()
			local track = MovementRules.new(0, 0, 0)
			expect(MovementRules.step(track, 40, 0, 1, 0 / 0, NO_PADS).trusted).to.equal(false)
			expect(MovementRules.step(track, 4, 0, 1, -5, NO_PADS).trusted).to.equal(true)
		end)
	end)

	describe("bump knockback", function()
		it("accepts the knockback burst once, then spends it", function()
			local walkSpeed = 18
			local track = MovementRules.new(0, 0, 0)
			track = MovementRules.grant(track, 40, 0, 3)
			-- ~70 studs/s for 0.4 s: 28 studs beyond a few ticks of walking.
			local x, now = 0, 0
			for _ = 1, 4 do
				now += TICK
				x += 70 * TICK
				track = MovementRules.step(track, x, 0, now, walkSpeed, NO_PADS)
				expect(track.trusted).to.equal(true)
			end
			-- What is left of the credit cannot carry a teleport.
			track = MovementRules.step(track, x + 60, 0, now + TICK, walkSpeed, NO_PADS)
			expect(track.trusted).to.equal(false)
		end)

		it("expires unused credit", function()
			local track = MovementRules.grant(MovementRules.new(0, 0, 0), 40, 0, 3)
			track = MovementRules.step(track, 35, 0, 3.5, 0, NO_PADS)
			expect(track.trusted).to.equal(false)
		end)

		it("ignores broken grants", function()
			local track = MovementRules.new(0, 0, 0)
			for _, studs in { 0 / 0, -10, math.huge } do
				expect(MovementRules.grant(track, studs, 0, 3).credit).to.equal(0)
			end
		end)
	end)

	describe("jump pads on the real island", function()
		local layout = MapLayout.generate(GameConfig.Map)
		local pads = {}
		for _, jump in layout.jumpPads do
			table.insert(pads, MovementRules.padFromLayout(jump))
		end

		-- Walks onto the pad from 30 studs away, flies the planned path, lands and walks on.
		local function flyPad(jump: MapLayout.JumpPad, walkSpeed: number, approachAngle: number): (boolean, Track)
			local px, pz = jump.position.x, jump.position.z
			local ax, az = math.cos(approachAngle), math.sin(approachAngle)
			local x, z, now = px - ax * 30, pz - az * 30, 0
			local track = MovementRules.new(x, z, now)
			local allTrusted = true
			-- Approach: until the client's 4.2 stud trigger radius.
			while math.sqrt((x - px) ^ 2 + (z - pz) ^ 2) > 4.2 do
				now += TICK
				x += ax * walkSpeed * TICK
				z += az * walkSpeed * TICK
				track = MovementRules.step(track, x, z, now, walkSpeed, pads)
				allTrusted = allTrusted and track.trusted
			end
			-- Flight: the client holds the planned horizontal velocity for the flight time.
			local vx, vz = jump.velocity.x, jump.velocity.z
			local launchX, launchZ, elapsed = x, z, 0
			while elapsed < jump.flightTime do
				now += TICK
				elapsed = math.min(jump.flightTime, elapsed + TICK)
				x, z = launchX + vx * elapsed, launchZ + vz * elapsed
				track = MovementRules.step(track, x, z, now, walkSpeed, pads)
				allTrusted = allTrusted and track.trusted
			end
			-- Landing, then walking away from the landing spot for two seconds.
			local landed: boolean
			track, x, z, now, landed = walk(track, x, z, 1, 0, walkSpeed, 2, now, walkSpeed)
			return allTrusted and landed, track
		end

		it("trusts every pad flight, slow or fast, from any approach", function()
			expect(#layout.jumpPads > 0).to.equal(true)
			for _, jump in layout.jumpPads do
				for _, walkSpeed in { Economy.walkSpeed(0) * 0.62, Economy.walkSpeed(10) } do
					for _, angle in { 0, math.pi / 2, math.pi, 4 } do
						local ok = flyPad(jump, walkSpeed, angle)
						expect(ok).to.equal(true)
					end
				end
			end
		end)

		it("absorbs bursty replication during a flight (Studio: samples peaked at 96 studs/s)", function()
			for _, jump in layout.jumpPads do
				local pad = MovementRules.padFromLayout(jump)
				local track = MovementRules.new(pad.x, pad.z, 0)
				local now, elapsed = 0, 0
				local trusted = true
				local tick = 0
				while elapsed < jump.flightTime do
					tick += 1
					-- Every third tick the server sees nothing new, then two ticks' worth at once.
					now += TICK
					elapsed = math.min(jump.flightTime, elapsed + TICK)
					local seen = if tick % 3 == 2 then elapsed - TICK else elapsed
					local x = pad.x + jump.velocity.x * seen
					local z = pad.z + jump.velocity.z * seen
					track = MovementRules.step(track, x, z, now, 18, pads)
					trusted = trusted and track.trusted
				end
				expect(trusted).to.equal(true)
			end
		end)

		it("refuses a pad flight bent towards somewhere else", function()
			local jump = layout.jumpPads[1]
			local pad = MovementRules.padFromLayout(jump)
			local track = MovementRules.new(pad.x, pad.z, 0)
			-- Launch, then fly at pad speed at right angles to the planned path.
			local dx, dz = pad.toX - pad.x, pad.toZ - pad.z
			local length = math.sqrt(dx * dx + dz * dz)
			local sideX, sideZ = -dz / length, dx / length
			local x, z, now = pad.x, pad.z, 0
			local refused = false
			for _ = 1, 30 do
				now += TICK
				x += sideX * pad.speed * TICK
				z += sideZ * pad.speed * TICK
				track = MovementRules.step(track, x, z, now, 18, pads)
				refused = refused or not track.trusted
			end
			expect(refused).to.equal(true)
		end)

		it("ends the flight allowance after the flight time", function()
			local jump = layout.jumpPads[1]
			local pad = MovementRules.padFromLayout(jump)
			local track = MovementRules.new(pad.x, pad.z, 0)
			track = MovementRules.step(track, pad.x, pad.z, 0.1, 18, pads)
			local late = pad.flightTime + MovementRules.LIMITS.FlightMarginSeconds + 1
			-- Far along the path, long after the window: only walking is allowed.
			local fx = pad.x + (pad.toX - pad.x) * 0.9
			local fz = pad.z + (pad.toZ - pad.z) * 0.9
			local far = math.sqrt((fx - pad.x) ^ 2 + (fz - pad.z) ^ 2)
			if far > 18 * MovementRules.LIMITS.Tolerance * late + MovementRules.LIMITS.SlackStuds then
				-- Move the trusted point away from the pad first so the window cannot re-arm.
				local away = MovementRules.new(pad.x + 40, pad.z + 40, 0)
				away = MovementRules.step(away, fx, fz, late, 18, pads)
				expect(away.trusted).to.equal(false)
			end
		end)
	end)

	describe("MovementRules.distanceToSegment", function()
		it("measures to the closest point of the segment", function()
			expect(MovementRules.distanceToSegment(5, 3, 0, 0, 10, 0)).to.be.near(3, 1e-9)
			expect(MovementRules.distanceToSegment(-4, 3, 0, 0, 10, 0)).to.be.near(5, 1e-9)
			expect(MovementRules.distanceToSegment(3, 4, 0, 0, 0, 0)).to.be.near(5, 1e-9)
		end)
	end)
end
