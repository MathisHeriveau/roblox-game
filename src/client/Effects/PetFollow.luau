--!strict
--[[
	PetFollow — where a player's pet Starling floats and how it catches up. Pure CFrame maths for
	PetController: a spot behind the character's right shoulder with a gentle bob, reached with
	framerate-independent smoothing; after a teleport or a respawn it jumps there instead of
	flying across the island.

	API: PetFollow.target(rootCFrame, time) -> CFrame
	     PetFollow.step(current, target, dt) -> CFrame
]]

-- Studs from the root: right, up, behind (the character faces -Z).
local OFFSET = Vector3.new(2.8, 1.6, 2.4)
local BOB_HEIGHT = 0.35
local BOB_SPEED = 2.6
-- Fraction of the gap closed per second (exponential smoothing).
local SHARPNESS = 7
local SNAP_STUDS = 40

local PetFollow = {}

function PetFollow.target(rootCFrame: CFrame, time: number): CFrame
	local bob = math.sin(time * BOB_SPEED) * BOB_HEIGHT
	return rootCFrame * CFrame.new(OFFSET + Vector3.new(0, bob, 0))
end

function PetFollow.step(current: CFrame, target: CFrame, dt: number): CFrame
	if (current.Position - target.Position).Magnitude > SNAP_STUDS then
		return target
	end
	return current:Lerp(target, 1 - math.exp(-SHARPNESS * math.max(0, dt)))
end

return table.freeze(PetFollow)
