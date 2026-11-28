--!strict
--[[
	WorldService — the Comet Raiders atmosphere: a bright cartoon afternoon (comets bring a violet
	dusk on clients, see SkyMood), glow (bloom) for the neon shards and Starlings, the gravity jump
	pads are tuned for, and a short respawn time.

	Also removes leftovers of Studio place templates at runtime (the template "Baseplate" would
	otherwise cover the void under the island). Never touches the saved place.

	Only script-writable properties belong here: Workspace.FallenPartsDestroyHeight needs the
	PluginOrOpenCloud capability and throws from a game Script (it used to abort the whole server
	boot). Falling off the island is detected by HazardService instead.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Log = require(ReplicatedStorage.Shared.Utils.Log)

local log = Log.scope("WorldService")

local WorldService = {
	name = "WorldService",
}

local function findOrCreate(className: string, parent: Instance): Instance
	local existing = parent:FindFirstChildOfClass(className)
	if existing then
		return existing
	end
	local created = Instance.new(className)
	created.Parent = parent
	return created
end

local function removeTemplateLeftovers()
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		baseplate:Destroy()
		log:info("removed template Baseplate")
	end
	for _, child in Workspace:GetChildren() do
		if child:IsA("SpawnLocation") then
			child:Destroy()
			log:info("removed template SpawnLocation")
		end
	end
end

function WorldService.init(_self: any)
	local world = GameConfig.World
	removeTemplateLeftovers()

	Lighting.ClockTime = world.ClockTime
	Lighting.Brightness = world.Brightness
	Lighting.Ambient = world.Ambient
	Lighting.OutdoorAmbient = world.OutdoorAmbient
	Lighting.EnvironmentDiffuseScale = 0.5
	Lighting.EnvironmentSpecularScale = 0.4
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.3

	local atmosphere = findOrCreate("Atmosphere", Lighting) :: Atmosphere
	atmosphere.Density = 0.28
	atmosphere.Offset = 0.2
	atmosphere.Color = world.AtmosphereColor
	atmosphere.Decay = world.AtmosphereDecay
	atmosphere.Glare = 0.15
	atmosphere.Haze = 0.8

	local sky = findOrCreate("Sky", Lighting) :: Sky
	sky.StarCount = world.StarCount
	sky.CelestialBodiesShown = true
	sky.MoonAngularSize = 14

	local bloom = findOrCreate("BloomEffect", Lighting) :: BloomEffect
	-- A higher threshold in daylight: only neon (shards, crystals, pads) blooms, not sunlit sand.
	bloom.Intensity = 0.5
	bloom.Size = 24
	bloom.Threshold = 1.6

	local grading = findOrCreate("ColorCorrectionEffect", Lighting) :: ColorCorrectionEffect
	grading.Saturation = 0.25
	grading.Contrast = 0.08
	grading.Brightness = 0.03
	grading.TintColor = Color3.fromRGB(255, 250, 245)

	-- Wind for the animated grass, and soft clouds above the island.
	Workspace.GlobalWind = world.Wind
	local terrain = Workspace:FindFirstChildOfClass("Terrain")
	if terrain then
		local clouds = findOrCreate("Clouds", terrain) :: Clouds
		clouds.Cover = world.CloudCover
		clouds.Density = world.CloudDensity
		clouds.Color = world.CloudColor
	end

	-- Jump pad trajectories are computed for this gravity (GameConfig.Map.Gravity).
	Workspace.Gravity = GameConfig.Map.Gravity
	Players.RespawnTime = GameConfig.Hazards.RespawnSeconds
end

function WorldService.start(_self: any)
	-- Static world settings: nothing to run.
end

return WorldService
