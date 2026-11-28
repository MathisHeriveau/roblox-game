--!strict
--[[
	Integration: DecorMeshes rebuilds props from a stand-in for the imported Blender decor model
	(assets/models/decor.fbx): Parts named like the mesh pieces, placed away from the origin the
	way Studio's importer drops a model wherever the camera looks.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local DecorMeshes = require(ServerScriptService.Server.Systems.Map.DecorMeshes)

local WHERE = Vector3.new(120, 30, -40)

-- Every piece of every kind; reference pieces are 2 x 4 x 2 with their bottom at WHERE, other
-- pieces sit 5 studs above and 1 stud to the side of their reference.
local function fakeTemplate(rotateReference: boolean?): Model
	local template = Instance.new("Model")
	template.Name = "Decor"
	for _, pieces in DecorMeshes.KINDS do
		for index, name in pieces do
			local piece = Instance.new("Part")
			piece.Name = name
			if index == 1 then
				piece.Size = Vector3.new(2, 4, 2)
				-- The importer can keep the FBX axis change as a 90° rotation: the part's local Z
				-- is then world up, so its height is Size.Z.
				piece.CFrame = if rotateReference
					then CFrame.new(WHERE + Vector3.new(0, 3, 0)) * CFrame.Angles(math.rad(-90), 0, 0)
					else CFrame.new(WHERE + Vector3.new(0, 2, 0))
				if rotateReference then
					piece.Size = Vector3.new(2, 2, 6)
				end
			else
				piece.Size = Vector3.new(3, 3, 3)
				piece.CFrame = CFrame.new(WHERE + Vector3.new(1, 5, 0))
			end
			piece.Parent = template
		end
	end
	return template
end

local STYLES: { [string]: DecorMeshes.Style } = {
	TreeATrunk = { color = Color3.fromRGB(116, 78, 50), material = Enum.Material.Wood },
	TreeACanopy = { color = Color3.fromRGB(76, 175, 80), material = Enum.Material.SmoothPlastic },
	Bush = { color = Color3.fromRGB(70, 160, 72), material = Enum.Material.Grass, collide = false, shadow = false },
}

return function()
	describe("template", function()
		it("finds ReplicatedStorage.Models.Decor or a given container", function()
			local container = Instance.new("Folder")
			expect(DecorMeshes.template(container)).to.equal(nil)
			local template = fakeTemplate()
			template.Parent = container
			expect(DecorMeshes.template(container)).to.equal(template)
			container:Destroy()
			-- Without an imported model the default lookup is nil (the Part fallback is used).
			if ReplicatedStorage:FindFirstChild("Models") == nil then
				expect(DecorMeshes.template()).to.equal(nil)
			end
		end)

		it("ignores a Decor that is not a Model", function()
			local container = Instance.new("Folder")
			local wrong = Instance.new("Folder")
			wrong.Name = "Decor"
			wrong.Parent = container
			expect(DecorMeshes.template(container)).to.equal(nil)
			container:Destroy()
		end)
	end)

	describe("build", function()
		it("builds every kind with all its pieces, anchored and untouchable", function()
			local template = fakeTemplate()
			for kind, pieces in DecorMeshes.KINDS do
				local model = DecorMeshes.build(template, kind, CFrame.new(), 1, {}) :: Model
				expect(model).to.be.ok()
				expect(model.Name).to.equal(kind)
				expect(#model:GetChildren()).to.equal(#pieces)
				for _, name in pieces do
					local piece = model:FindFirstChild(name) :: BasePart
					expect(piece).to.be.ok()
					expect(piece.Anchored).to.equal(true)
					expect(piece.CanTouch).to.equal(false)
				end
				expect((model.PrimaryPart :: BasePart).Name).to.equal(pieces[1])
				model:Destroy()
			end
		end)

		it("puts the reference piece's bottom centre on the base point and keeps the layout", function()
			local base = CFrame.new(10, 4, -6) * CFrame.Angles(0, math.rad(90), 0)
			local model = DecorMeshes.build(fakeTemplate(), "TreeA", base, 1, STYLES) :: Model
			local trunk = model:FindFirstChild("TreeATrunk") :: BasePart
			local canopy = model:FindFirstChild("TreeACanopy") :: BasePart
			expect(trunk.CFrame.Position.X).to.be.near(10, 1e-3)
			expect(trunk.CFrame.Position.Y - trunk.Size.Y / 2).to.be.near(4, 1e-3)
			expect(trunk.CFrame.Position.Z).to.be.near(-6, 1e-3)
			-- The canopy is 1 stud along the template's X, which the base's 90° yaw turns to -Z.
			local relative = canopy.CFrame.Position - trunk.CFrame.Position
			expect(relative.Y).to.be.near(3, 1e-3)
			expect(relative.X).to.be.near(0, 1e-3)
			expect(relative.Z).to.be.near(-1, 1e-3)
			model:Destroy()
		end)

		it("scales sizes and offsets uniformly", function()
			local model = DecorMeshes.build(fakeTemplate(), "TreeA", CFrame.new(0, 0, 0), 2, STYLES) :: Model
			local trunk = model:FindFirstChild("TreeATrunk") :: BasePart
			local canopy = model:FindFirstChild("TreeACanopy") :: BasePart
			expect(trunk.Size.Y).to.be.near(8, 1e-3)
			expect(trunk.CFrame.Position.Y).to.be.near(4, 1e-3) -- bottom still on the base
			expect(canopy.Size.X).to.be.near(6, 1e-3)
			expect(canopy.CFrame.Position.Y - trunk.CFrame.Position.Y).to.be.near(6, 1e-3)
			model:Destroy()
		end)

		it("finds the ground under a reference piece the importer rotated", function()
			local model = DecorMeshes.build(fakeTemplate(true), "Basalt", CFrame.new(5, 1, 5), 1, {}) :: Model
			local basalt = model:FindFirstChild("Basalt") :: BasePart
			-- Height is Size.Z (6) once rotated: centre 3 above the base.
			expect(basalt.CFrame.Position.Y).to.be.near(4, 1e-3)
			model:Destroy()
		end)

		it("applies styles: colour, material, collision and shadow", function()
			local model = DecorMeshes.build(fakeTemplate(), "Bush", CFrame.new(), 1, STYLES) :: Model
			local bush = model:FindFirstChild("Bush") :: BasePart
			expect(bush.Color).to.equal(STYLES.Bush.color)
			expect(bush.Material).to.equal(Enum.Material.Grass)
			expect(bush.CanCollide).to.equal(false)
			expect(bush.CanQuery).to.equal(false)
			expect(bush.CastShadow).to.equal(false)
			model:Destroy()
			local tree = DecorMeshes.build(fakeTemplate(), "TreeA", CFrame.new(), 1, STYLES) :: Model
			local trunk = tree:FindFirstChild("TreeATrunk") :: BasePart
			expect(trunk.Material).to.equal(Enum.Material.Wood)
			expect(trunk.CanCollide).to.equal(true)
			expect(trunk.CastShadow).to.equal(true)
			tree:Destroy()
		end)

		it("returns nil for an unknown kind or a template missing a piece", function()
			local template = fakeTemplate()
			expect(DecorMeshes.build(template, "Castle", CFrame.new(), 1, {})).to.equal(nil)
			local canopy = template:FindFirstChild("TreeACanopy") :: Instance
			canopy:Destroy()
			expect(DecorMeshes.build(template, "TreeA", CFrame.new(), 1, {})).to.equal(nil)
			expect(DecorMeshes.build(template, "TreeB", CFrame.new(), 1, {})).to.be.ok()
		end)

		it("finds pieces nested one level down (importer hierarchy) and drops their children", function()
			local template = fakeTemplate()
			local group = Instance.new("Model")
			group.Name = "Imported"
			group.Parent = template
			local pebble = template:FindFirstChild("Pebble") :: BasePart
			pebble.Parent = group
			Instance.new("Attachment").Parent = pebble
			local model = DecorMeshes.build(template, "Pebble", CFrame.new(), 1, {}) :: Model
			local copy = model:FindFirstChild("Pebble") :: BasePart
			expect(copy).to.be.ok()
			expect(#copy:GetChildren()).to.equal(0)
			model:Destroy()
		end)
	end)
end
