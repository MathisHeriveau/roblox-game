--!strict
--[[
	StarlingViewport — a 3D Starling in a ViewportFrame, seen from the front (it faces -Z), for the
	🐾 Index cards and the hatch reveal. The model is untagged so AmbientController leaves it alone.

	The server generates the mesh Starling at boot (MeshService) and it replicates after the menus
	are built: until then StarlingBuilder falls back to the Part Starling. `onMeshesReady` lets a
	screen rebuild its viewports with the mesh once it arrives (styling such as a silhouette's
	ImageColor3 is on the ViewportFrame, so it is kept).

	API: StarlingViewport.new(rarity, shiny) -> ViewportFrame   (child "Starling" is the model)
	     StarlingViewport.rebuild(viewport, rarity, shiny)
	     StarlingViewport.onMeshesReady(callback)   (once, in its own thread; now if already there)
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Create = require(script.Parent.Parent.Create)
local StarlingBuilder = require(ReplicatedStorage.Shared.Game.StarlingBuilder)

local FIELD_OF_VIEW = 32
-- MeshService builds every mesh within seconds of boot; past this the Parts stay.
local MESH_WAIT_SECONDS = 120

local StarlingViewport = {}

local function fill(viewport: ViewportFrame, rarity: number, shiny: boolean)
	local old = viewport:FindFirstChild("Starling")
	if old then
		old:Destroy()
	end
	local oldCamera = viewport.CurrentCamera
	if oldCamera then
		oldCamera:Destroy()
	end
	local model = StarlingBuilder.build(rarity, shiny, CFrame.new())
	model.Name = "Starling"
	-- Not a world Starling: keep AmbientController from animating it.
	CollectionService:RemoveTag(model, StarlingBuilder.TAG)
	model.Parent = viewport
	local camera = Instance.new("Camera")
	camera.FieldOfView = FIELD_OF_VIEW
	local center, size = model:GetBoundingBox()
	local distance = (size.Magnitude / 2) / math.tan(math.rad(FIELD_OF_VIEW / 2)) * 0.92
	-- From the front, slightly above and to the side.
	camera.CFrame = CFrame.lookAt(center.Position + Vector3.new(0.18, 0.22, -1).Unit * distance, center.Position)
	camera.Parent = viewport
	viewport.CurrentCamera = camera
end

function StarlingViewport.new(rarity: number, shiny: boolean): ViewportFrame
	local viewport = Create("ViewportFrame", {
		Name = "Model",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 100),
		Ambient = Color3.fromRGB(200, 196, 220),
		LightColor = Color3.new(1, 1, 1),
		LightDirection = Vector3.new(-0.3, -1, 0.5),
	}) :: ViewportFrame
	fill(viewport, rarity, shiny)
	return viewport
end

function StarlingViewport.rebuild(viewport: ViewportFrame, rarity: number, shiny: boolean)
	fill(viewport, rarity, shiny)
end

function StarlingViewport.onMeshesReady(callback: () -> ())
	task.spawn(function()
		local models = ReplicatedStorage:WaitForChild("Models", MESH_WAIT_SECONDS)
		local template = models and models:WaitForChild("Starling", MESH_WAIT_SECONDS)
		if template then
			callback()
		end
	end)
end

return table.freeze(StarlingViewport)
