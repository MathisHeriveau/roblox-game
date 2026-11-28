--!strict
--[[
	DecorMeshes — rebuilds world props from the imported Blender decor meshes.

	Source: tools/models/decor.py -> assets/models/decor.fbx. The owner imports the FBX in Studio
	(File > Import 3D) and saves the model as assets/models/roblox/Decor.rbxm, which Rojo maps to
	ReplicatedStorage.Models.Decor (docs/DEVELOPMENT.md, "Art assets"). Until then template()
	returns nil and MapBuilder keeps building its Part props.

	Each kind is a group of pieces; the first is the reference. Blender aligned every group so the
	reference piece's bounding box is centred on the kind's base point and starts on it, so a prop
	is rebuilt from the reference piece's bottom centre wherever the importer put the model.

	API:
	  DecorMeshes.KINDS                       kind -> ordered piece names
	  DecorMeshes.template(container?)        the imported model, or nil
	  DecorMeshes.build(template, kind, base, scale, styles, name?) -> Model?
	      base: CFrame of the base point (ground contact, with yaw); scale: uniform.
	      styles: piece name -> Style. nil if the template lacks a piece (then use the fallback).

	Clones keep the template's collision geometry (CollisionFidelity cannot be set at run time).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

export type Style = {
	color: Color3,
	material: Enum.Material,
	transparency: number?,
	collide: boolean?, -- default true
	shadow: boolean?, -- default true
}

local KINDS: { [string]: { string } } = table.freeze({
	TreeA = { "TreeATrunk", "TreeACanopy" },
	TreeB = { "TreeBTrunk", "TreeBCanopy" },
	Bush = { "Bush" },
	Pebble = { "Pebble" },
	Cluster = { "ClusterRock", "ClusterCrystals" },
	Basalt = { "Basalt" },
	Pillar = { "PillarRock", "PillarCrystal" },
	Arch = { "ArchRock", "ArchCrystal" },
	Volcano = { "VolcanoCone", "VolcanoLava" },
	Island = { "IslandGrass", "IslandRock" },
})

local DecorMeshes = {
	KINDS = KINDS,
}

function DecorMeshes.template(container: Instance?): Model?
	local models = container or ReplicatedStorage:FindFirstChild("Models")
	local template = models and models:FindFirstChild("Decor")
	if template and template:IsA("Model") then
		return template
	end
	return nil
end

local function findPiece(template: Model, name: string): BasePart?
	local piece = template:FindFirstChild(name, true)
	return if piece and piece:IsA("BasePart") then piece else nil
end

-- World-space bottom centre of a part's bounding box (the importer may rotate parts by 90°).
local function bottomCentre(part: BasePart): Vector3
	local cf, half = part.CFrame, part.Size / 2
	local extentY = math.abs(cf.RightVector.Y) * half.X
		+ math.abs(cf.UpVector.Y) * half.Y
		+ math.abs(cf.LookVector.Y) * half.Z
	return cf.Position - Vector3.new(0, extentY, 0)
end

function DecorMeshes.build(
	template: Model,
	kind: string,
	base: CFrame,
	scale: number,
	styles: { [string]: Style },
	name: string?
): Model?
	local pieces = KINDS[kind]
	if pieces == nil then
		return nil
	end
	local sources: { BasePart } = {}
	for _, pieceName in pieces do
		local source = findPiece(template, pieceName)
		if source == nil then
			return nil
		end
		table.insert(sources, source)
	end

	local origin = CFrame.new(bottomCentre(sources[1]))
	local model = Instance.new("Model")
	model.Name = name or kind
	local reference: BasePart? = nil
	for index, source in sources do
		local offset = origin:ToObjectSpace(source.CFrame)
		local piece = source:Clone()
		for _, child in piece:GetChildren() do
			child:Destroy()
		end
		piece.Name = pieces[index]
		piece.Anchored = true
		piece.CanTouch = false
		piece.Size = source.Size * scale
		piece.CFrame = base * CFrame.new(offset.Position * scale) * offset.Rotation
		local style = styles[pieces[index]]
		if style then
			piece.Color = style.color
			piece.Material = style.material
			piece.Transparency = style.transparency or 0
			piece.CanCollide = style.collide ~= false
			piece.CanQuery = style.collide ~= false
			piece.CastShadow = style.shadow ~= false
		end
		piece.Parent = model
		reference = reference or piece
	end
	model.PrimaryPart = reference
	return model
end

return table.freeze(DecorMeshes)
