--!strict
--[[
	Sfx — sound effects using sounds that ship with every Roblox client (rbxasset://), so the game
	needs no uploaded audio. Positional sounds fade with distance.

	Only eleven such sounds exist (content/sounds), so cues are told apart by pitch: `play` takes
	an optional PlaybackSpeed, and `chime` plays a quick rising arpeggio (level up, rewards).
]]

local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Settings = require(script.Parent.Parent.Settings)

local Sfx = {
	IMPACT = "rbxasset://sounds/impact_explosion_03.mp3",
	PICKUP = "rbxasset://sounds/action_jump_land.mp3",
	CLICK = "rbxasset://sounds/volume_slider.ogg",
	BUMP = "rbxasset://sounds/action_jump.mp3",
	HURT = "rbxasset://sounds/ouch.ogg",
	-- The falling whistle: meteor showers (pitched up), the escape boost.
	WHISTLE = "rbxasset://sounds/action_falling.ogg",
}

-- Sound effects can be muted in ⚙️ Settings.
local function muted(): boolean
	return not Settings.get("sounds")
end

function Sfx.play(soundId: string, volume: number?, pitch: number?)
	if muted() then
		return
	end
	local sound = Instance.new("Sound")
	sound.SoundId = soundId
	sound.Volume = volume or 0.5
	sound.PlaybackSpeed = pitch or 1
	sound.Parent = SoundService
	sound:Play()
	Debris:AddItem(sound, 6)
end

-- Rising "ding-ding-ding" (major arpeggio) on the click sound.
local CHIME_PITCHES = { 1, 1.26, 1.5, 2 }
local CHIME_STEP_SECONDS = 0.08

function Sfx.chime(volume: number?)
	for index, pitch in CHIME_PITCHES do
		task.delay((index - 1) * CHIME_STEP_SECONDS, Sfx.play, Sfx.CLICK, volume or 0.6, pitch)
	end
end

function Sfx.playAt(soundId: string, position: Vector3, volume: number?)
	if muted() then
		return
	end
	local holder = Instance.new("Part")
	holder.Name = "SoundEmitter"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.one
	holder.CFrame = CFrame.new(position)
	local sound = Instance.new("Sound")
	sound.SoundId = soundId
	sound.Volume = volume or 0.6
	sound.RollOffMaxDistance = 400
	sound.Parent = holder
	holder.Parent = Workspace
	sound:Play()
	Debris:AddItem(holder, 6)
end

return table.freeze(Sfx)
