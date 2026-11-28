--!strict
--[[
	MeshService — builds the game's 3D models from code at boot. Every data module in
	Systems/Meshes/Data (written by the Blender scripts in tools/models with --luau) becomes a
	Model of MeshParts under ReplicatedStorage.Models (Starling, Shards, Decor): the templates
	StarlingBuilder, ShardBuilder and DecorMeshes already look for. Nothing is uploaded and
	nothing needs a Studio import:
	  EditableMesh -> AssetService:CreateDataModelContentAsync (session-scoped content that
	  replicates to clients) -> AssetService:CreateMeshPartAsync.

	- A model already in ReplicatedStorage.Models (imported by hand) wins and is left alone.
	- Published games need Experience Settings > Security > "Allow Mesh / Image APIs". Without
	  it, or when the engine lacks the API, generation fails, a warning is logged and every
	  builder keeps its Part fallback.
	- Generation yields, so it runs in start(); the island is built earlier (MapService.init)
	  with Part props and upgraded once the meshes exist (see whenReady).

	API:
	  MeshService.whenReady(callback)   callback() once the models exist (now if they already do);
	                                    never called if generation failed
	  MeshService.isReady() -> boolean
]]

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Log = require(ReplicatedStorage.Shared.Utils.Log)
local Signal = require(ReplicatedStorage.Shared.Utils.Signal)
local Meshes = ServerScriptService.Server.Systems.Meshes
local MeshCodec = require(Meshes.MeshCodec)

local log = Log.scope("MeshService")

-- Model name -> data module. Order: what players see first.
local SETS = { "Decor", "Starling", "Shards" }

-- Collision per piece: decor that players walk around keeps a real shape (Default = convex
-- decomposition, so the arch opening stays walkable); everything else is a cheap box.
local COLLISION: { [string]: Enum.CollisionFidelity } = {
	ArchRock = Enum.CollisionFidelity.Default,
	VolcanoCone = Enum.CollisionFidelity.Default,
	IslandRock = Enum.CollisionFidelity.Hull,
	IslandGrass = Enum.CollisionFidelity.Hull,
	TreeATrunk = Enum.CollisionFidelity.Hull,
	TreeBTrunk = Enum.CollisionFidelity.Hull,
	TreeACanopy = Enum.CollisionFidelity.Hull,
	TreeBCanopy = Enum.CollisionFidelity.Hull,
	Basalt = Enum.CollisionFidelity.Hull,
	ClusterRock = Enum.CollisionFidelity.Hull,
	PillarRock = Enum.CollisionFidelity.Hull,
}

local MeshService = {
	name = "MeshService",
}

local ready = false
local readySignal = Signal.new()

local function buildPart(entry: MeshCodec.Piece): MeshPart
	local decoded = MeshCodec.decode(entry)
	local editable = AssetService:CreateEditableMesh()
	assert(editable, "editable mesh budget exhausted")
	local ok, result = pcall(function(): MeshPart
		local vertexIds = editable:BatchAdd(Enum.MeshAttribute.Vertex, decoded.positions)
		local normalIds = editable:BatchAdd(Enum.MeshAttribute.Normal, decoded.normals)
		local uvIds = editable:BatchAdd(Enum.MeshAttribute.UV, decoded.uvs)
		local corners = table.create(#decoded.faces)
		for index, face in decoded.faces do
			corners[index] = { vertexIds[face[1]], vertexIds[face[2]], vertexIds[face[3]] }
		end
		local faceIds = editable:BatchAdd(Enum.MeshAttribute.Face, corners)
		for index, faceId in faceIds do
			local n, uv = decoded.faceNormals[index], decoded.faceUVs[index]
			editable:SetFaceNormals(faceId, { normalIds[n[1]], normalIds[n[2]], normalIds[n[3]] })
			editable:SetFaceUVs(faceId, { uvIds[uv[1]], uvIds[uv[2]], uvIds[uv[3]] })
		end
		local status, content = AssetService:CreateDataModelContentAsync(Content.fromObject(editable))
		assert(status == Enum.CreateContentResult.Success, `content creation failed ({status})`)
		local part = AssetService:CreateMeshPartAsync(content, {
			CollisionFidelity = COLLISION[entry.name] or Enum.CollisionFidelity.Box,
		})
		part.Name = entry.name
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		-- Template space: the data is centred on the piece's bounding box, so is the part.
		part.CFrame = CFrame.new(decoded.centre)
		return part
	end)
	editable:Destroy()
	if not ok then
		error(`{entry.name}: {result}`, 0)
	end
	return result
end

local function buildSet(name: string, models: Instance): boolean
	if models:FindFirstChild(name) then
		log:info(`{name}: using the model already in ReplicatedStorage.Models`)
		return true
	end
	local source = Meshes.Data:FindFirstChild(name)
	if source == nil or not source:IsA("ModuleScript") then
		return false
	end
	local started = os.clock()
	local model = Instance.new("Model")
	model.Name = name
	local count = 0
	for _, entry in require(source) :: { MeshCodec.Piece } do
		local part = buildPart(entry)
		part.Parent = model
		count += 1
		task.wait() -- spread the work over frames
	end
	model:SetAttribute("Generated", true)
	model.Parent = models
	log:info(`{name}: {count} meshes generated in {math.floor((os.clock() - started) * 1000)} ms`)
	return true
end

function MeshService.isReady(): boolean
	return ready
end

function MeshService.whenReady(callback: () -> ())
	if ready then
		task.spawn(callback)
	else
		readySignal:once(callback)
	end
end

function MeshService.init(_self: any)
	-- Generation yields: it happens in start().
end

function MeshService.start(_self: any)
	local models = ReplicatedStorage:FindFirstChild("Models")
	if models == nil then
		local folder = Instance.new("Folder")
		folder.Name = "Models"
		folder.Parent = ReplicatedStorage
		models = folder
	end
	-- Sets are independent: one failing keeps its Part fallback without blocking the others.
	local built = 0
	for _, name in SETS do
		local ok, result = pcall(buildSet, name, models :: Instance)
		if ok and result then
			built += 1
		elseif not ok then
			log:warn(
				`{name} 3D models unavailable, keeping the Part fallback ({result}). Published games`
					.. ` need Experience Settings > Security > Allow Mesh / Image APIs.`
			)
		end
	end
	if built > 0 then
		ready = true
		readySignal:fire()
	end
end

return MeshService
