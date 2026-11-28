--!strict
--[[
	MapBuilder — turns a MapLayout.Layout into the world: smooth Terrain for the ground, Parts for
	decorations, the central monument, the plaza spawn and invisible bounds.

	Terrain access goes through an injected TerrainWriter so the builder is testable headlessly
	(tests record the calls; production wraps Workspace.Terrain). Never yields: safe in init().

	Terrain renders a filled block's top half a voxel (TERRAIN_SURFACE_OFFSET = 2 studs) above the
	block, at any height (measured in Studio, checked by TerrainSurface.spec). Surface blocks are
	filled that much lower so the walkable surface sits exactly at each tile's layout height,
	which everything else (plots, shards, pads, hazards) is placed against.

	Look (MapBuilder.terrainPlan, pure): each tile's surface is split into SURFACE_DIVISIONS² cells
	whose materials are mixed with smooth noise (meadow grass with leafy and dirt patches, desert
	sand with sandstone, basalt with slate), over a band of earth/sandstone that shows on cliffs,
	over rock. Heights never change. Lava material appears ONLY on lava tiles (the ones that
	burn): no decorative lava that would lie to the player.

	Decor (MapBuilder.decorPlan, pure): flowers, bushes, dry bushes and pebbles scattered on ground
	tiles so the land between props is not bare. Cosmetic only: no collision, no queries, never
	on the plaza, lava or jump pads, and never crystal-like (shards are the collectibles).

	Meshes: build() uses Parts only (it never yields). Once MeshService has generated the Blender
	meshes, upgradeProps() swaps every prop and the bushes/pebbles for their mesh versions in place
	(DecorMeshes), same names and positions. Without meshes the Parts simply stay.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DecorMeshes = require(script.Parent.DecorMeshes)
local MapLayout = require(script.Parent.MapLayout)
local Prng = require(ReplicatedStorage.Shared.Utils.Prng)
local ShardVisuals = require(ReplicatedStorage.Shared.Game.ShardVisuals)
local Zones = require(ReplicatedStorage.Shared.Config.Zones)

export type TerrainWriter = {
	fillBlock: (self: TerrainWriter, cframe: CFrame, size: Vector3, material: Enum.Material) -> (),
	setMaterialColor: (self: TerrainWriter, material: Enum.Material, color: Color3) -> (),
}

export type BuildResult = {
	root: Folder,
	spawnLocation: SpawnLocation,
	-- Built instance per layout.props index (upgradeProps replaces them in place).
	props: { [number]: Instance },
}

local TOP_THICKNESS = 4
local TERRAIN_SURFACE_OFFSET = 2
local WALL_HEIGHT = 400
local HUB_MATERIAL = Enum.Material.Pavement
local HUB_COLOR = Color3.fromRGB(156, 148, 196)
local ROCK_MATERIAL = Enum.Material.Rock
-- Warm mauve-brown: reads as rock in daylight (the old blue-violet read as plastic) and still
-- matches the purple of the comet theme in the shadows.
local ROCK_COLOR = Color3.fromRGB(122, 98, 106)
local LAVA_MATERIAL = Enum.Material.CrackedLava
local LAVA_COLOR = Color3.fromRGB(255, 92, 24)
-- Layer between the surface and the rock, visible on cliffs and island edges.
local BAND_THICKNESS = 4
local SURFACE_DIVISIONS = 4
-- Studs per noise period: patches a few cells wide, never salt-and-pepper.
local NOISE_SCALE = 26

-- Secondary materials used for patches and bands, with colours from the style sheet palette.
local EXTRA_COLORS: { [Enum.Material]: Color3 } = {
	[Enum.Material.Ground] = Color3.fromRGB(128, 88, 60),
	[Enum.Material.Cobblestone] = Color3.fromRGB(128, 120, 172),
	[Enum.Material.Sandstone] = Color3.fromRGB(214, 142, 84),
	[Enum.Material.Slate] = Color3.fromRGB(96, 70, 74),
}

export type DecorKind = "flower" | "bush" | "dryBush" | "pebble"

export type Decor = {
	kind: DecorKind,
	x: number,
	y: number,
	z: number,
	yaw: number,
	scale: number,
	color: Color3,
}

export type TilePlan = {
	tile: MapLayout.Tile,
	-- SURFACE_DIVISIONS x SURFACE_DIVISIONS materials, row by row (index = row * n + column + 1,
	-- column along +X, row along +Z, starting at the tile's -X/-Z corner).
	surface: { Enum.Material },
	band: Enum.Material,
}

-- Decor per ground tile, by zone tier: average count and the kind mix (cumulative chances).
local DECOR_DENSITY: { [number]: number } = { [1] = 1.6, [2] = 0.5, [3] = 0.4, [4] = 1.4 }
local DECOR_KINDS: { [number]: { { kind: DecorKind, upTo: number } } } = {
	[1] = { { kind = "flower", upTo = 0.5 }, { kind = "bush", upTo = 0.85 }, { kind = "pebble", upTo = 1 } },
	[2] = { { kind = "dryBush", upTo = 0.6 }, { kind = "pebble", upTo = 1 } },
	[3] = { { kind = "pebble", upTo = 1 } },
	[4] = { { kind = "flower", upTo = 0.55 }, { kind = "bush", upTo = 0.9 }, { kind = "pebble", upTo = 1 } },
}
local FLOWER_COLORS = {
	Color3.fromRGB(255, 120, 180),
	Color3.fromRGB(255, 220, 80),
	Color3.fromRGB(250, 250, 255),
	Color3.fromRGB(190, 130, 255),
	Color3.fromRGB(120, 200, 255),
}
-- Shards land near tile centres and jump pads need a clear look: decor keeps away from both.
local DECOR_CENTRE_CLEARANCE = 3
local DECOR_PAD_CLEARANCE = 7
local MAX_DECOR = 1200

local MapBuilder = {
	MAX_DECOR = MAX_DECOR,
	DECOR_PAD_CLEARANCE = DECOR_PAD_CLEARANCE,
	TERRAIN_SURFACE_OFFSET = TERRAIN_SURFACE_OFFSET,
	SURFACE_DIVISIONS = SURFACE_DIVISIONS,
	BAND_THICKNESS = BAND_THICKNESS,
}

function MapBuilder.terrainWriter(terrain: Terrain): TerrainWriter
	local writer = {}
	function writer.fillBlock(_self: TerrainWriter, cframe: CFrame, size: Vector3, material: Enum.Material)
		terrain:FillBlock(cframe, size, material)
	end
	function writer.setMaterialColor(_self: TerrainWriter, material: Enum.Material, color: Color3)
		terrain:SetMaterialColor(material, color)
	end
	return writer :: any
end

local function part(props: { [string]: any }, parent: Instance): Part
	local instance = Instance.new("Part")
	instance.Anchored = true
	instance.CanTouch = false
	instance.TopSurface = Enum.SurfaceType.Smooth
	instance.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(instance :: any)[key] = value
	end
	instance.Parent = parent
	return instance
end

local function folder(name: string, parent: Instance): Folder
	local instance = Instance.new("Folder")
	instance.Name = name
	instance.Parent = parent
	return instance
end

--------------------------------------------------------------------------------------------------
-- Terrain
--------------------------------------------------------------------------------------------------

-- Every terrain material the map uses and its colour (also read by tools/preview.luau).
function MapBuilder.materialColors(): { [Enum.Material]: Color3 }
	local colors: { [Enum.Material]: Color3 } = {
		[HUB_MATERIAL] = HUB_COLOR,
		[ROCK_MATERIAL] = ROCK_COLOR,
		[LAVA_MATERIAL] = LAVA_COLOR,
	}
	for material, color in EXTRA_COLORS do
		colors[material] = color
	end
	for _, zone in Zones.list do
		colors[zone.topMaterial] = zone.topColor
	end
	return colors
end

-- Smooth noise in [0, 1] (deterministic: math.noise is the same everywhere).
local function noise01(x: number, z: number, salt: number): number
	return math.clamp(math.noise(x / NOISE_SCALE + salt * 17.3, z / NOISE_SCALE - salt * 9.1, salt * 0.37) + 0.5, 0, 1)
end

-- Material of one surface cell, given the tile and the cell's world centre.
local function cellMaterial(tile: MapLayout.Tile, x: number, z: number, salt: number): Enum.Material
	if tile.kind == "lava" then
		return LAVA_MATERIAL
	end
	local n = noise01(x, z, salt)
	if tile.tier == 0 then
		return if n > 0.78 then Enum.Material.Cobblestone else HUB_MATERIAL
	end
	local base = Zones.get(tile.tier).topMaterial
	if base == Enum.Material.Grass then
		if n > 0.72 then
			return Enum.Material.LeafyGrass
		elseif n < 0.18 then
			return Enum.Material.Ground
		end
	elseif base == Enum.Material.Sand then
		if n > 0.7 then
			return Enum.Material.Sandstone
		end
	elseif base == Enum.Material.Basalt then
		if n > 0.68 then
			return Enum.Material.Slate
		end
	elseif base == Enum.Material.LeafyGrass then
		if n > 0.74 then
			return Enum.Material.Grass
		elseif n < 0.14 then
			return Enum.Material.Ground
		end
	end
	return base
end

local function bandMaterial(tile: MapLayout.Tile): Enum.Material
	if tile.tier == 0 then
		return ROCK_MATERIAL
	elseif tile.kind == "lava" then
		return Enum.Material.Basalt
	end
	local base = Zones.get(tile.tier).topMaterial
	if base == Enum.Material.Sand then
		return Enum.Material.Sandstone
	elseif base == Enum.Material.Basalt then
		return Enum.Material.Basalt
	end
	return Enum.Material.Ground
end

-- Pure description of the terrain: one plan per tile (materials only; heights come from the layout).
function MapBuilder.terrainPlan(layout: MapLayout.Layout): { TilePlan }
	local plans: { TilePlan } = {}
	local cell = layout.tileSize / SURFACE_DIVISIONS
	local salt = (layout.seed % 997) / 997
	for _, tile in layout.tiles do
		local surface: { Enum.Material } = {}
		local x0 = tile.x - layout.tileSize / 2 + cell / 2
		local z0 = tile.z - layout.tileSize / 2 + cell / 2
		for row = 0, SURFACE_DIVISIONS - 1 do
			for column = 0, SURFACE_DIVISIONS - 1 do
				table.insert(surface, cellMaterial(tile, x0 + column * cell, z0 + row * cell, salt))
			end
		end
		table.insert(plans, { tile = tile, surface = surface, band = bandMaterial(tile) })
	end
	return plans
end

-- Surface block of a tile (top material layer), placed so the rendered surface is at tile.height.
function MapBuilder.surfaceBlock(tile: { x: number, z: number, height: number }, tileSize: number): (CFrame, Vector3)
	local top = tile.height - TERRAIN_SURFACE_OFFSET
	return CFrame.new(tile.x, top - TOP_THICKNESS / 2, tile.z), Vector3.new(tileSize, TOP_THICKNESS, tileSize)
end

local function buildTerrain(layout: MapLayout.Layout, writer: TerrainWriter)
	for material, color in MapBuilder.materialColors() do
		writer:setMaterialColor(material, color)
	end

	local size = layout.tileSize
	local cell = size / SURFACE_DIVISIONS
	for _, plan in MapBuilder.terrainPlan(layout) do
		local tile = plan.tile
		local surfaceCFrame = MapBuilder.surfaceBlock(tile, size)
		local surfaceY = surfaceCFrame.Position.Y
		-- Surface cells, merged into runs of the same material along each row (fewer fills).
		for row = 0, SURFACE_DIVISIONS - 1 do
			local column = 0
			while column < SURFACE_DIVISIONS do
				local material = plan.surface[row * SURFACE_DIVISIONS + column + 1]
				local run = 1
				while
					column + run < SURFACE_DIVISIONS
					and plan.surface[row * SURFACE_DIVISIONS + column + run + 1] == material
				do
					run += 1
				end
				local x = tile.x - size / 2 + (column + run / 2) * cell
				local z = tile.z - size / 2 + (row + 0.5) * cell
				writer:fillBlock(CFrame.new(x, surfaceY, z), Vector3.new(run * cell, TOP_THICKNESS, cell), material)
				column += run
			end
		end
		-- Band (earth under grass, sandstone under sand...), then rock down to the tile bottom.
		local bandTop = tile.height - TERRAIN_SURFACE_OFFSET - TOP_THICKNESS
		local bandBottom = math.max(tile.bottom, bandTop - BAND_THICKNESS)
		if bandTop - bandBottom > 0 then
			writer:fillBlock(
				CFrame.new(tile.x, (bandTop + bandBottom) / 2, tile.z),
				Vector3.new(size, bandTop - bandBottom, size),
				plan.band
			)
		end
		local rockHeight = bandBottom - tile.bottom
		if rockHeight > 0 then
			writer:fillBlock(
				CFrame.new(tile.x, tile.bottom + rockHeight / 2, tile.z),
				Vector3.new(size, rockHeight, size),
				ROCK_MATERIAL
			)
		end
	end
end

--------------------------------------------------------------------------------------------------
-- Decor
--------------------------------------------------------------------------------------------------

local function decorColor(kind: DecorKind, tier: number, rng: Prng.Prng): Color3
	if kind == "flower" then
		return FLOWER_COLORS[rng:nextInteger(1, #FLOWER_COLORS)]
	elseif kind == "bush" then
		return Color3.fromRGB(56, 150 + rng:nextInteger(-12, 18), 66)
	elseif kind == "dryBush" then
		return Color3.fromRGB(196, 168, 96)
	end
	-- Pebbles take the ground's tone: sandstone in the desert, basalt-grey elsewhere.
	return if tier == 2 then Color3.fromRGB(206, 150, 96) else Color3.fromRGB(104, 92, 120)
end

-- Pure, deterministic scatter of cosmetic decor over ground tiles.
function MapBuilder.decorPlan(layout: MapLayout.Layout): { Decor }
	local rng = Prng.new(layout.seed + 7717)
	local decor: { Decor } = {}
	local half = layout.tileSize / 2 - 1.5
	local function nearPad(x: number, z: number): boolean
		for _, pad in layout.jumpPads do
			local dx, dz = x - pad.position.x, z - pad.position.z
			if dx * dx + dz * dz < DECOR_PAD_CLEARANCE * DECOR_PAD_CLEARANCE then
				return true
			end
		end
		return false
	end
	for _, tile in layout.tiles do
		local density = DECOR_DENSITY[tile.tier]
		if density and tile.kind == "ground" then
			-- Whole part of the density, plus one more with the fractional chance.
			local count = math.floor(density) + (if rng:nextNumber() < density % 1 then 1 else 0)
			for _ = 1, count do
				local dx, dz = rng:nextRange(-half, half), rng:nextRange(-half, half)
				local x, z = tile.x + dx, tile.z + dz
				if dx * dx + dz * dz >= DECOR_CENTRE_CLEARANCE ^ 2 and not nearPad(x, z) and #decor < MAX_DECOR then
					local roll = rng:nextNumber()
					local kind: DecorKind = "pebble"
					for _, option in DECOR_KINDS[tile.tier] do
						if roll <= option.upTo then
							kind = option.kind
							break
						end
					end
					table.insert(decor, {
						kind = kind,
						x = x,
						y = tile.height,
						z = z,
						yaw = rng:nextRange(0, math.pi * 2),
						scale = rng:nextRange(0.75, 1.3),
						color = decorColor(kind, tile.tier, rng),
					})
				end
			end
		end
	end
	return decor
end

local function decorPart(props: { [string]: any }, parent: Instance): Part
	local instance = part(props, parent)
	instance.CanCollide = false
	instance.CanQuery = false
	instance.CastShadow = false
	instance.Material = Enum.Material.SmoothPlastic
	return instance
end

local function buildDecor(item: Decor, parent: Instance)
	local s = item.scale
	local base = CFrame.new(item.x, item.y, item.z) * CFrame.Angles(0, item.yaw, 0)
	if item.kind == "flower" then
		decorPart({
			Name = "Stem",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1.4 * s, 0.22, 0.22),
			CFrame = base * CFrame.new(0, 0.7 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color = Color3.fromRGB(70, 160, 70),
		}, parent)
		decorPart({
			Name = "Bloom",
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * 0.8 * s,
			CFrame = base * CFrame.new(0, 1.5 * s, 0),
			Color = item.color,
		}, parent)
	elseif item.kind == "bush" or item.kind == "dryBush" then
		local sizes: { number } = if item.kind == "bush" then { 2.4, 1.9, 1.6 } else { 1.6, 1.3 }
		local offsets = { Vector3.new(0, 0, 0), Vector3.new(1, -0.2, 0.5), Vector3.new(-0.8, -0.3, -0.6) }
		for index, size in sizes do
			decorPart({
				Name = "Bush",
				Shape = Enum.PartType.Ball,
				Size = Vector3.one * size * s,
				CFrame = base * CFrame.new(offsets[index] * s + Vector3.new(0, size * s * 0.3, 0)),
				Color = if index == 1 then item.color else item.color:Lerp(Color3.new(1, 1, 1), 0.08 * index),
			}, parent)
		end
	else
		decorPart({
			Name = "Pebble",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(1.7, 0.9, 1.3) * s,
			CFrame = base * CFrame.new(0, 0.2 * s, 0),
			Color = item.color,
		}, parent)
	end
end

--------------------------------------------------------------------------------------------------
-- Props
--------------------------------------------------------------------------------------------------

local function baseCFrame(prop: MapLayout.Prop): CFrame
	return CFrame.new(prop.x, prop.y, prop.z) * CFrame.Angles(0, prop.yaw, 0)
end

-- Cartoon palette for props (style sheet): round canopies, saturated purple crystals, warm rock.
local TRUNK_COLOR = Color3.fromRGB(122, 84, 54)
local LEAF_COLORS = { Color3.fromRGB(72, 170, 70), Color3.fromRGB(100, 196, 84), Color3.fromRGB(58, 148, 64) }
-- Dark, saturated neon: brighter neon colours bloom to pale pink in daylight.
local CRYSTAL_COLORS = { Color3.fromRGB(112, 48, 224), Color3.fromRGB(90, 60, 230), Color3.fromRGB(138, 64, 236) }
local EARTH_COLOR = Color3.fromRGB(150, 104, 72)
local ISLAND_GRASS = Color3.fromRGB(98, 190, 84)
-- Cylinder parts extend along X: this turns them upright.
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90))
-- A cube standing on a corner: sunk into a prism's top it makes a three-faced crystal point.
local CORNER_UP = CFrame.Angles(-math.atan(1 / math.sqrt(2)), 0, math.rad(45))

-- One crystal: a square prism from `base` (its foot, already tilted) with a pointed top.
local function crystalSpike(base: CFrame, width: number, height: number, color: Color3, parent: Instance)
	part({
		Name = "Crystal",
		Size = Vector3.new(width, height, width),
		CFrame = base * CFrame.new(0, height / 2, 0),
		Material = Enum.Material.Neon,
		Color = color,
		CastShadow = false,
	}, parent)
	-- Edge 0.6 x width: the cube's widest slice stays inside the prism, its corner rises 0.52 x width.
	part({
		Name = "CrystalTip",
		Size = Vector3.one * width * 0.6,
		CFrame = base * CFrame.new(0, height, 0) * CORNER_UP,
		Material = Enum.Material.Neon,
		Color = color,
		CastShadow = false,
	}, parent)
end

local function buildTree(prop: MapLayout.Prop, parent: Instance): Instance
	local s = prop.scale
	local base = baseCFrame(prop)
	local model = Instance.new("Model")
	model.Name = "Tree"
	part({
		Name = "Trunk",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(9 * s, 1.8 * s, 1.8 * s),
		CFrame = base * CFrame.new(0, 4.5 * s - 0.5, 0) * UPRIGHT,
		Material = Enum.Material.Wood,
		Color = TRUNK_COLOR,
	}, model)
	-- Round, puffy canopy (one big ball, two smaller ones) instead of stacked boxes.
	for index, ball in { { 0, 10, 0, 8.5 }, { 2.6, 8.8, 1.2, 5.6 }, { -2.2, 11.6, -1.4, 5.2 } } do
		part({
			Name = "Leaves",
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * ball[4] * s,
			CFrame = base * CFrame.new(ball[1] * s, ball[2] * s, ball[3] * s),
			Material = Enum.Material.SmoothPlastic,
			Color = LEAF_COLORS[index],
		}, model)
	end
	model.Parent = parent
	return model
end

local function buildCrystal(prop: MapLayout.Prop, parent: Instance): Instance
	local s = prop.scale
	local base = baseCFrame(prop) * CFrame.new(0, -0.6, 0)
	local model = Instance.new("Model")
	model.Name = "Crystal"
	-- { x, z, tilt about Z (deg), tilt about X (deg), width, height }: a big spike and two leaning ones.
	local spikes = { { 0, 0, 5, -3, 2.3, 8 }, { 1.7, 0.9, -24, 8, 1.6, 5.2 }, { -1.5, -0.8, 20, -12, 1.4, 4.2 } }
	for index, spike in spikes do
		crystalSpike(
			base
				* CFrame.new(spike[1] * s, 0, spike[2] * s)
				* CFrame.Angles(math.rad(spike[4]), math.rad(index * 40), math.rad(spike[3])),
			spike[5] * s,
			spike[6] * s,
			CRYSTAL_COLORS[index],
			model
		)
	end
	model.Parent = parent
	return model
end

local function buildRock(prop: MapLayout.Prop, parent: Instance): Instance
	local s = prop.scale
	local base = baseCFrame(prop)
	local model = Instance.new("Model")
	model.Name = "Rock"
	-- A boulder and a smaller one leaning on it, warm grey-mauve (near-black read as a hole).
	part({
		Name = "Boulder",
		Size = Vector3.new(5 * s, 4 * s, 4 * s),
		CFrame = base * CFrame.new(0, 1.5 * s, 0) * CFrame.Angles(math.rad(12), 0, math.rad(-8)),
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(104, 86, 92),
	}, model)
	part({
		Name = "Boulder",
		Size = Vector3.new(2.8 * s, 2.4 * s, 2.6 * s),
		CFrame = base
			* CFrame.new(2.6 * s, 0.9 * s, 1.2 * s)
			* CFrame.Angles(math.rad(-10), math.rad(30), math.rad(14)),
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(124, 104, 108),
	}, model)
	model.Parent = parent
	return model
end

local function buildPillar(prop: MapLayout.Prop, parent: Instance): Instance
	local s = prop.scale
	local base = baseCFrame(prop)
	local model = Instance.new("Model")
	model.Name = "SkyPillar"
	part({
		Name = "Base",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(2 * s, 4.4 * s, 4.4 * s),
		CFrame = base * CFrame.new(0, 1 * s, 0) * UPRIGHT,
		Material = Enum.Material.Rock,
		Color = ROCK_COLOR,
	}, model)
	crystalSpike(
		base * CFrame.new(0, 1.6 * s, 0) * CFrame.Angles(0, math.rad(45), 0),
		2.4 * s,
		9 * s,
		CRYSTAL_COLORS[2],
		model
	)
	model.Parent = parent
	return model
end

local function buildFloatingIsland(prop: MapLayout.Prop, parent: Instance): Instance
	local s = prop.scale
	local base = baseCFrame(prop)
	local model = Instance.new("Model")
	model.Name = "FloatingIsland"
	-- Round grass cap over an earth layer and a rocky point, like the style sheet's sky islands.
	part({
		Name = "Top",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(3 * s, 16 * s, 16 * s),
		CFrame = base * UPRIGHT,
		Material = Enum.Material.SmoothPlastic,
		Color = ISLAND_GRASS,
	}, model)
	part({
		Name = "Earth",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(6 * s, 13 * s, 13 * s),
		CFrame = base * CFrame.new(0, -4.4 * s, 0) * UPRIGHT,
		Material = Enum.Material.Ground,
		Color = EARTH_COLOR,
	}, model)
	part({
		Name = "RockTip",
		Size = Vector3.one * 8 * s,
		-- Corner pointing down: the island's underside tapers to a point.
		CFrame = base * CFrame.new(0, -9 * s, 0) * CFrame.Angles(math.pi, 0, 0) * CORNER_UP,
		Material = Enum.Material.Rock,
		Color = ROCK_COLOR,
	}, model)
	model.Parent = parent
	return model
end

local SANDSTONE = Color3.fromRGB(222, 170, 110)
local SANDSTONE_DARK = Color3.fromRGB(190, 138, 86)

local function buildArch(prop: MapLayout.Prop, parent: Instance): Instance
	local s = prop.scale
	local base = baseCFrame(prop)
	local model = Instance.new("Model")
	model.Name = "DesertArch"
	for _, side in { -1, 1 } do
		part({
			Name = "Pillar",
			Size = Vector3.new(4 * s, 16 * s, 4 * s),
			CFrame = base * CFrame.new(side * 7 * s, 8 * s - 1, 0) * CFrame.Angles(0, 0, math.rad(side * -3)),
			Material = Enum.Material.Sandstone,
			Color = SANDSTONE_DARK,
		}, model)
	end
	part({
		Name = "Lintel",
		Size = Vector3.new(19 * s, 3.5 * s, 5 * s),
		CFrame = base * CFrame.new(0, 17 * s, 0),
		Material = Enum.Material.Sandstone,
		Color = SANDSTONE,
	}, model)
	part({
		Name = "Crystal",
		Size = Vector3.new(2 * s, 4 * s, 2 * s),
		CFrame = base * CFrame.new(0, 21 * s, 0) * CFrame.Angles(0, math.rad(45), math.rad(20)),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(190, 120, 255),
		CastShadow = false,
	}, model)
	model.Parent = parent
	return model
end

local function addCraterEffects(crater: BasePart, s: number)
	local fire = Instance.new("Fire")
	fire.Size = 18 * s
	fire.Heat = 25
	fire.Color = Color3.fromRGB(255, 120, 30)
	fire.SecondaryColor = Color3.fromRGB(255, 60, 120)
	fire.Parent = crater
	local smoke = Instance.new("Smoke")
	smoke.Size = 20 * s
	smoke.RiseVelocity = 12
	smoke.Opacity = 0.18
	smoke.Color = Color3.fromRGB(80, 60, 90)
	smoke.Parent = crater
	-- A small glow only: a wide one dyed the whole cone bright red in daylight.
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 110, 40)
	light.Range = 16
	light.Brightness = 2
	light.Parent = crater
end

local function buildVolcano(prop: MapLayout.Prop, parent: Instance): Instance
	local s = prop.scale
	local base = baseCFrame(prop)
	local model = Instance.new("Model")
	model.Name = "Volcano"
	-- Round stepped cone (five cylinders, not three boxes) with glowing lava streams down its steps.
	-- Dark, warm rock: lighter browns render bright red in daylight with the colour grading.
	local rocks = {
		Color3.fromRGB(120, 78, 66),
		Color3.fromRGB(110, 72, 62),
		Color3.fromRGB(100, 66, 60),
		Color3.fromRGB(90, 60, 58),
		Color3.fromRGB(80, 54, 54),
	}
	local lava = Color3.fromRGB(255, 104, 28)
	local streams = { math.rad(35), math.rad(160), math.rad(275) }
	local diameters = { 42, 35, 28, 21, 15 }
	local tierHeight = 6 * s
	local y = -1
	for index, size in diameters do
		local diameter = size * s
		local centre = y + tierHeight / 2
		part({
			Name = `Cone{index}`,
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(tierHeight, diameter, diameter),
			CFrame = base * CFrame.new(0, centre, 0) * UPRIGHT,
			Material = Enum.Material.SmoothPlastic,
			Color = rocks[index],
		}, model)
		for _, angle in streams do
			part({
				Name = "LavaStream",
				Size = Vector3.new(0.8, tierHeight + 0.2, 3 * s),
				CFrame = base * CFrame.Angles(0, angle, 0) * CFrame.new(diameter / 2 - 0.25, centre, 0),
				Material = Enum.Material.Neon,
				Color = lava,
				CastShadow = false,
			}, model)
		end
		y += tierHeight
	end
	local crater = part({
		Name = "Crater",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.5 * s, 12 * s, 12 * s),
		CFrame = base * CFrame.new(0, y, 0) * UPRIGHT,
		Material = Enum.Material.Neon,
		Color = lava,
		CastShadow = false,
	}, model)
	addCraterEffects(crater, s)
	model.Parent = parent
	return model
end

local PROP_BUILDERS: { [MapLayout.PropKind]: (MapLayout.Prop, Instance) -> Instance } = {
	tree = buildTree,
	crystal = buildCrystal,
	rock = buildRock,
	pillar = buildPillar,
	arch = buildArch,
	volcano = buildVolcano,
	floatingIsland = buildFloatingIsland,
}

local PAD_COLORS = {
	up = Color3.fromRGB(190, 120, 255),
	down = Color3.fromRGB(80, 220, 255),
}

-- Jump pads launch players client-side (characters are owned by their client); the launch
-- velocity and flight time are precomputed by MapLayout so the flight lands exactly on the
-- target. The client holds the horizontal velocity for FlightTime (see client JumpFlight).
local function buildJumpPad(pad: MapLayout.JumpPad, parent: Instance): Part
	local position = Vector3.new(pad.position.x, pad.position.y, pad.position.z)
	local color = PAD_COLORS[pad.kind]
	local plate = part({
		Name = if pad.kind == "up" then `JumpPad{pad.island}` else `ReturnPad{pad.island}`,
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, 9, 9),
		CFrame = CFrame.new(position + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Neon,
		Color = color,
		CastShadow = false,
	}, parent)
	plate:SetAttribute("LaunchVelocity", Vector3.new(pad.velocity.x, pad.velocity.y, pad.velocity.z))
	plate:SetAttribute("FlightTime", pad.flightTime)
	plate:SetAttribute("Island", pad.island)
	plate:SetAttribute("Kind", pad.kind)
	plate:AddTag(ShardVisuals.JUMP_PAD_TAG)

	local particles = Instance.new("ParticleEmitter")
	particles.Rate = 12
	particles.Lifetime = NumberRange.new(0.6, 1)
	particles.Speed = NumberRange.new(14, 22)
	particles.EmissionDirection = Enum.NormalId.Right -- the cylinder's X axis points up
	particles.SpreadAngle = Vector2.new(12, 12)
	particles.LightEmission = 1
	particles.Size = NumberSequence.new(0.5, 0)
	particles.Color = ColorSequence.new(color)
	particles.Parent = plate

	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 14
	light.Brightness = 2
	light.Parent = plate

	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromScale(10, 2)
	gui.StudsOffset = Vector3.new(0, 5, 0)
	gui.LightInfluence = 0
	gui.MaxDistance = 120
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.LuckiestGuy
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = if pad.kind == "up" then "⤴ SKY ISLAND" else "⤵ BACK TO LAND"
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Color3.fromRGB(28, 16, 70)
	stroke.Parent = label
	label.Parent = gui
	gui.Parent = plate
	return plate
end

--------------------------------------------------------------------------------------------------
-- Landmarks
--------------------------------------------------------------------------------------------------

local function buildMonument(parent: Instance)
	local model = Instance.new("Model")
	model.Name = "StarMonument"
	part({
		Name = "Plinth",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(3, 18, 18),
		CFrame = CFrame.new(0, 1.5, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(92, 76, 146),
	}, model)
	part({
		Name = "Column",
		Size = Vector3.new(3, 12, 3),
		CFrame = CFrame.new(0, 9, 0),
		Material = Enum.Material.Marble,
		Color = Color3.fromRGB(230, 226, 245),
	}, model)
	local starCenter = CFrame.new(0, 19, 0)
	local core = part({
		Name = "StarCore",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(5, 5, 5),
		CFrame = starCenter,
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(255, 205, 64),
		CastShadow = false,
	}, model)
	for index = 0, 4 do
		part({
			Name = "StarRay",
			Size = Vector3.new(2.4, 4.4, 1.6),
			CFrame = starCenter * CFrame.Angles(0, 0, math.rad(index * 72)) * CFrame.new(0, 3.6, 0),
			Material = Enum.Material.Neon,
			Color = Color3.fromRGB(255, 196, 40),
			CastShadow = false,
		}, model)
	end
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 210, 120)
	light.Range = 40
	light.Brightness = 2
	light.Parent = core
	model.PrimaryPart = core
	model.Parent = parent
end

local function buildBounds(layout: MapLayout.Layout, parent: Instance)
	local extent = (layout.radius + 7) * layout.tileSize
	local span = extent * 2
	type Wall = { name: string, size: Vector3, position: Vector3 }
	local walls: { Wall } = {
		{ name = "North", size = Vector3.new(span, WALL_HEIGHT, 2), position = Vector3.new(0, 0, -extent) },
		{ name = "South", size = Vector3.new(span, WALL_HEIGHT, 2), position = Vector3.new(0, 0, extent) },
		{ name = "West", size = Vector3.new(2, WALL_HEIGHT, span), position = Vector3.new(-extent, 0, 0) },
		{ name = "East", size = Vector3.new(2, WALL_HEIGHT, span), position = Vector3.new(extent, 0, 0) },
	}
	for _, wall in walls do
		part({
			Name = `Wall{wall.name}`,
			Size = wall.size,
			CFrame = CFrame.new(wall.position),
			Transparency = 1,
			CanQuery = false,
			CastShadow = false,
		}, parent)
	end
end

--------------------------------------------------------------------------------------------------
-- Entry point
--------------------------------------------------------------------------------------------------

--------------------------------------------------------------------------------------------------
-- Mesh upgrade (after MeshService generated the Blender meshes)
--------------------------------------------------------------------------------------------------

-- How deep each mesh kind sinks (studs at scale 1) so sloped terrain never shows a gap under it.
local MESH_SINK: { [string]: number } = {
	TreeA = 0.4,
	TreeB = 0.4,
	Bush = 0.25,
	Pebble = 0.3,
	Cluster = 0.5,
	Basalt = 0.6,
	Pillar = 0.5,
	Arch = 1,
	Volcano = 1,
	Island = 0.3, -- grass top level with the Part island's (1.5 studs above the prop point)
}
local BASALT_COLOR = Color3.fromRGB(96, 80, 88)
local VOLCANO_ROCK = Color3.fromRGB(100, 66, 60)
local LAVA_GLOW = Color3.fromRGB(255, 104, 28)
-- Bush meshes are smaller than the Part bush clumps they replace.
local BUSH_MESH_SCALE = { bush = 1.2, dryBush = 0.8 }

-- Stable variety from the prop's seeded yaw.
local function pick(prop: MapLayout.Prop, count: number): number
	return math.floor(prop.yaw * 1000) % count + 1
end

local function meshKind(prop: MapLayout.Prop): (string?, { [string]: DecorMeshes.Style })
	local glow = { collide = true, shadow = false }
	if prop.kind == "tree" then
		local kind = if pick(prop, 2) == 1 then "TreeA" else "TreeB"
		return kind,
			{
				[`{kind}Trunk`] = { color = TRUNK_COLOR, material = Enum.Material.Wood },
				[`{kind}Canopy`] = {
					color = LEAF_COLORS[pick(prop, #LEAF_COLORS)],
					material = Enum.Material.SmoothPlastic,
				},
			}
	elseif prop.kind == "crystal" then
		return "Cluster",
			{
				ClusterRock = { color = SANDSTONE, material = Enum.Material.Sandstone },
				ClusterCrystals = {
					color = CRYSTAL_COLORS[pick(prop, #CRYSTAL_COLORS)],
					material = Enum.Material.Neon,
					shadow = glow.shadow,
				},
			}
	elseif prop.kind == "rock" then
		return "Basalt", { Basalt = { color = BASALT_COLOR, material = Enum.Material.Slate } }
	elseif prop.kind == "pillar" then
		return "Pillar",
			{
				PillarRock = { color = ROCK_COLOR, material = Enum.Material.Rock },
				PillarCrystal = { color = CRYSTAL_COLORS[2], material = Enum.Material.Neon, shadow = glow.shadow },
			}
	elseif prop.kind == "arch" then
		return "Arch",
			{
				ArchRock = { color = SANDSTONE, material = Enum.Material.Sandstone },
				ArchCrystal = { color = CRYSTAL_COLORS[3], material = Enum.Material.Neon, shadow = glow.shadow },
			}
	elseif prop.kind == "volcano" then
		return "Volcano",
			{
				VolcanoCone = { color = VOLCANO_ROCK, material = Enum.Material.SmoothPlastic },
				VolcanoLava = { color = LAVA_GLOW, material = Enum.Material.Neon, collide = false, shadow = false },
			}
	elseif prop.kind == "floatingIsland" then
		return "Island",
			{
				IslandGrass = { color = ISLAND_GRASS, material = Enum.Material.SmoothPlastic },
				IslandRock = { color = ROCK_COLOR, material = Enum.Material.Rock },
			}
	end
	return nil, {}
end

-- The mesh volcano's crater: an invisible anchor for the fire, smoke and glow, in its lava pool.
local function addMeshCrater(model: Model, s: number)
	local cone = model:FindFirstChild("VolcanoCone")
	if cone == nil or not cone:IsA("BasePart") then
		return
	end
	local crater = part({
		Name = "Crater",
		Size = Vector3.one,
		CFrame = CFrame.new(cone.CFrame.Position + Vector3.new(0, cone.Size.Y / 2 - 1.6 * s, 0)),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
	}, model)
	addCraterEffects(crater, s)
end

-- One bush or pebble as a mesh, straight into the Decor folder like the Part decor. False for
-- flowers (they stay Parts) or a missing piece.
local function buildDecorMesh(item: Decor, parent: Instance, template: Model): boolean
	if item.kind == "flower" then
		return false
	end
	local kind = if item.kind == "pebble" then "Pebble" else "Bush"
	local scale = item.scale * (BUSH_MESH_SCALE[item.kind] or 1)
	local base = CFrame.new(item.x, item.y - MESH_SINK[kind] * scale, item.z) * CFrame.Angles(0, item.yaw, 0)
	local model = DecorMeshes.build(template, kind, base, scale, {
		[kind] = { color = item.color, material = Enum.Material.SmoothPlastic, collide = false, shadow = false },
	})
	local piece = model and model.PrimaryPart
	if model == nil or piece == nil then
		return false
	end
	piece.Name = kind
	piece.Parent = parent
	model:Destroy()
	return true
end

-- Swaps every prop for its mesh version in place (same name, folder and spot) and rebuilds the
-- decor from the same seeded plan with mesh bushes and pebbles. Returns the props swapped; 0 and
-- nothing touched without a template. `template` overrides ReplicatedStorage.Models.Decor (tests).
function MapBuilder.upgradeProps(result: BuildResult, layout: MapLayout.Layout, template: Model?): number
	local meshes = template or DecorMeshes.template()
	if meshes == nil then
		return 0
	end
	local swapped = 0
	for index, prop in layout.props do
		local old = result.props[index]
		local kind, styles = meshKind(prop)
		if old and kind then
			local s = prop.scale
			local base = baseCFrame(prop) * CFrame.new(0, -MESH_SINK[kind] * s, 0)
			local model = DecorMeshes.build(meshes, kind, base, s, styles, old.Name)
			if model then
				if kind == "Volcano" then
					addMeshCrater(model, s)
				end
				model:SetAttribute("Mesh", kind)
				model.Parent = old.Parent
				old:Destroy()
				result.props[index] = model
				swapped += 1
			end
		end
	end

	local oldDecor = result.root:FindFirstChild("Decor")
	if oldDecor then
		local decor = Instance.new("Folder")
		decor.Name = "Decor"
		for _, item in MapBuilder.decorPlan(layout) do
			if not buildDecorMesh(item, decor, meshes) then
				buildDecor(item, decor)
			end
		end
		oldDecor:Destroy()
		decor.Parent = result.root
	end
	return swapped
end

function MapBuilder.build(layout: MapLayout.Layout, parent: Instance, writer: TerrainWriter): BuildResult
	buildTerrain(layout, writer)

	local root = Instance.new("Folder")
	root.Name = "Map"
	root:SetAttribute("Seed", layout.seed)

	local props = folder("Props", root)
	local built: { [number]: Instance } = {}
	for index, prop in layout.props do
		local builder = PROP_BUILDERS[prop.kind]
		if builder then
			built[index] = builder(prop, props)
		end
	end

	local decor = folder("Decor", root)
	for _, item in MapBuilder.decorPlan(layout) do
		buildDecor(item, decor)
	end

	local landmarks = folder("Landmarks", root)
	buildMonument(landmarks)
	local pads = folder("JumpPads", root)
	for _, pad in layout.jumpPads do
		buildJumpPad(pad, pads)
	end
	buildBounds(layout, folder("Bounds", root))

	local spawnLocation = Instance.new("SpawnLocation")
	spawnLocation.Name = "PlazaSpawn"
	spawnLocation.Anchored = true
	spawnLocation.Neutral = true
	spawnLocation.Duration = 0
	spawnLocation.Size = Vector3.new(8, 1, 8)
	spawnLocation.CFrame = CFrame.new(0, 0.5, 22)
	spawnLocation.Material = Enum.Material.Neon
	spawnLocation.Color = Color3.fromRGB(150, 132, 240)
	spawnLocation.Transparency = 0.35
	spawnLocation.TopSurface = Enum.SurfaceType.Smooth
	spawnLocation.Parent = landmarks

	-- Parent last: one replication burst for the whole map.
	root.Parent = parent

	return { root = root, spawnLocation = spawnLocation, props = built }
end

return table.freeze(MapBuilder)
