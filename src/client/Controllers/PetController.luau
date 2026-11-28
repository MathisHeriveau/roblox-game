--!strict
--[[
	PetController — every player's best Starling floats at their shoulder and follows them around
	(Player attributes PetRarity / PetShiny, set by PetService). Built and animated locally for
	every player in view, so a Cosmic is something you show off, not just a pedestal.

	Pets are small, anchored, non-colliding copies (StarlingBuilder, untagged so AmbientController
	leaves them alone) under a local Workspace folder. Rebuilt when the attributes change, on
	respawn, and once the mesh Starling replicates. One RenderStepped loop moves them all
	(PetFollow): a handful of PivotTo calls per frame.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local PetFollow = require(script.Parent.Parent.Effects.PetFollow)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local StarlingBuilder = require(ReplicatedStorage.Shared.Game.StarlingBuilder)
local StarlingViewport = require(script.Parent.Parent.UI.Components.StarlingViewport)

local PET_SCALE = 0.55

local PetController = {
	name = "PetController",
}

type Pet = {
	model: Model,
	current: CFrame,
}

local folder: Folder
local pets: { [Player]: Pet } = {}
local connections: { [Player]: { RBXScriptConnection } } = {}

local function removePet(player: Player)
	local pet = pets[player]
	if pet then
		pet.model:Destroy()
		pets[player] = nil
	end
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function buildPet(player: Player)
	removePet(player)
	local rarity = player:GetAttribute("PetRarity")
	local root = rootOf(player)
	if not Rarities.isValid(rarity) or root == nil then
		return
	end
	local shiny = player:GetAttribute("PetShiny") == true
	local start = PetFollow.target(root.CFrame, os.clock())
	local model = StarlingBuilder.build(rarity :: number, shiny, start)
	model.Name = `Pet_{player.UserId}`
	CollectionService:RemoveTag(model, StarlingBuilder.TAG)
	model:ScaleTo(PET_SCALE)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
		end
	end
	model.Parent = folder
	pets[player] = { model = model, current = start }
end

local function watch(player: Player)
	local list = {
		player:GetAttributeChangedSignal("PetRarity"):Connect(function()
			buildPet(player)
		end),
		player:GetAttributeChangedSignal("PetShiny"):Connect(function()
			buildPet(player)
		end),
		player.CharacterAdded:Connect(function(character: Model)
			character:WaitForChild("HumanoidRootPart", 10)
			buildPet(player)
		end),
		player.CharacterRemoving:Connect(function()
			removePet(player)
		end),
	}
	connections[player] = list
	if player.Character then
		task.spawn(buildPet, player)
	end
end

local function unwatch(player: Player)
	removePet(player)
	local list = connections[player]
	if list then
		for _, connection in list do
			connection:Disconnect()
		end
	end
	connections[player] = nil
end

local function step(dt: number)
	local now = os.clock()
	for player, pet in pets do
		local root = rootOf(player)
		if root == nil or pet.model.Parent == nil then
			removePet(player)
		else
			pet.current = PetFollow.step(pet.current, PetFollow.target(root.CFrame, now), dt)
			pet.model:PivotTo(pet.current)
		end
	end
end

function PetController.init(_self: any)
	folder = Instance.new("Folder")
	folder.Name = "Pets"
end

function PetController.start(_self: any)
	folder.Parent = Workspace
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(unwatch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	-- The Part Starlings until the mesh one replicates, then rebuild every pet with it.
	StarlingViewport.onMeshesReady(function()
		for player in pets do
			buildPet(player)
		end
	end)
	RunService.RenderStepped:Connect(step)
end

return PetController
