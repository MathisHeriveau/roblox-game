--!strict
--[[
	Integration: BaseLayout -> BaseBuilder, plus the Starling and Shard model builders.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local ShardVisuals = require(ReplicatedStorage.Shared.Game.ShardVisuals)
local Systems = ServerScriptService.Server.Systems
local BaseBuilder = require(Systems.Base.BaseBuilder)
local BaseLayout = require(Systems.Base.BaseLayout)
local ShardBuilder = require(Systems.Shards.ShardBuilder)
local StarlingBuilder = require(ReplicatedStorage.Shared.Game.StarlingBuilder)

return function()
	describe("BaseBuilder.build", function()
		local container: Folder
		local refs: BaseBuilder.PlotRefs

		beforeEach(function()
			container = Instance.new("Folder")
			refs = BaseBuilder.build(BaseLayout.generate(GameConfig.Base)[1], container)
		end)

		afterEach(function()
			container:Destroy()
		end)

		it("builds a plot with pedestals, anchors, pad, sign and spawn", function()
			expect(refs.model.Parent).to.equal(container)
			expect(refs.model:GetAttribute("OwnerUserId")).to.equal(0)
			expect(#refs.pedestals).to.equal(#refs.plot.pedestals)
			expect(#refs.starlingAnchors).to.equal(#refs.pedestals)
			expect(refs.spawn.Neutral).to.equal(true)
			expect(refs.ownerLabel.Text).to.equal("Free Base")
			expect(refs.vaultLabel.Text).to.equal("💰 0")
		end)

		it("turns Starlings towards the entrance (playtest: they all faced the back wall)", function()
			-- The open front of a plot (collect pad, spawn) is its local -Z, StarlingBuilder's front.
			local front = refs.cframe.LookVector
			local collectPad = refs.model:FindFirstChild("CollectPad", true) :: BasePart
			local pad = refs.cframe:PointToObjectSpace(collectPad.CFrame.Position)
			expect(pad.Z < 0).to.equal(true)
			for _, anchor in refs.starlingAnchors do
				expect(anchor.LookVector:Dot(front) > 0.99).to.equal(true)
			end
		end)

		it("floats Starling anchors above their pedestals", function()
			for index, pedestal in refs.pedestals do
				local anchor = refs.starlingAnchors[index]
				expect(anchor.Position.Y > pedestal.CFrame.Position.Y).to.equal(true)
				local flat = (anchor.Position - pedestal.CFrame.Position) * Vector3.new(1, 0, 1)
				expect(flat.Magnitude).to.be.near(0, 1e-3)
			end
		end)

		it("adds raid elements: one disabled Steal prompt per pedestal, a lock console, a shield dome", function()
			expect(#refs.stealPrompts).to.equal(#refs.pedestals)
			for _, prompt in refs.stealPrompts do
				expect(prompt.Enabled).to.equal(false)
				expect(prompt.HoldDuration > 0).to.equal(true)
			end
			expect(refs.lockPrompt.Name).to.equal("LockPrompt")
			expect(refs.dome.Transparency).to.equal(1)
			BaseBuilder.setShield(refs, true)
			expect(refs.dome.Transparency < 1).to.equal(true)
			BaseBuilder.setShield(refs, false)
			expect(refs.dome.Transparency).to.equal(1)
		end)

		it("dims locked pedestals", function()
			BaseBuilder.setUnlockedSlots(refs, 4)
			expect(refs.pedestals[4].Transparency).to.equal(0)
			expect(refs.pedestals[5].Transparency > 0).to.equal(true)
		end)
	end)

	describe("StarlingBuilder.build", function()
		it("builds a tagged, glowing star with rarity extras", function()
			for _, rarity in Rarities.list do
				local model = StarlingBuilder.build(rarity.id, rarity.id == 6, CFrame.new(1, 2, 3))
				expect(model:HasTag(ShardVisuals.STARLING_TAG)).to.equal(true)
				expect(model:GetAttribute("Rarity")).to.equal(rarity.id)
				expect(model.PrimaryPart).to.be.ok()
				if rarity.id ~= 6 then -- Cosmic bodies are pearly white by design
					expect((model.PrimaryPart :: BasePart).Color).to.equal(rarity.color)
				end
				expect(model:FindFirstChild("CrownBand") ~= nil).to.equal(rarity.id == 4)
				expect(model:FindFirstChild("Halo") ~= nil).to.equal(rarity.id == 6)
				-- Every Starling has a real 3D face: eyes (open or ^ ^) and a mouth.
				expect(model:FindFirstChild("Eye") ~= nil or model:FindFirstChild("ClosedEye") ~= nil).to.equal(true)
				expect(model:FindFirstChild("Mouth")).to.be.ok()
				expect(model:FindFirstChild("Blush")).to.be.ok()
				model:Destroy()
			end
		end)

		-- A stand-in for the imported Blender meshes (assets/models/starling.fbx): Parts named like
		-- the mesh pieces, laid out around a Body that is not at the origin.
		local function fakeTemplate(): Model
			local template = Instance.new("Model")
			template.Name = "Starling"
			local names = { "Body", "EyeL", "EyeR", "ShineL", "ShineR", "ClosedEyeL", "ClosedEyeR", "Mouth", "Tongue" }
			for _, name in { "CheekL", "CheekR", "Crown", "CrownGem", "Halo", "WingL", "WingR", "Gem" } do
				table.insert(names, name)
			end
			for index, name in names do
				local piece = Instance.new("Part")
				piece.Name = name
				piece.CFrame = CFrame.new(50, 10, 50) * CFrame.new(index * 0.1, if name == "Halo" then 3 else 0, -1)
				if name == "Body" then
					piece.CFrame = CFrame.new(50, 10, 50)
				end
				piece.Parent = template
			end
			return template
		end

		it("uses the imported meshes when they exist, keeping only the rarity's pieces", function()
			local template = fakeTemplate()
			for _, rarity in Rarities.list do
				local model = StarlingBuilder.build(rarity.id, false, CFrame.new(1, 2, 3), template)
				local expected: { [string]: boolean } = {}
				for _, name in StarlingBuilder.meshPieces(rarity.id) do
					expected[name] = true
				end
				local count = 0
				for _, child in model:GetChildren() do
					if child:IsA("BasePart") then
						count += 1
						expect(expected[child.Name]).to.equal(true)
						expect(child.Anchored).to.equal(true)
						expect(child.CanCollide).to.equal(false)
					end
				end
				expect(count).to.equal(#StarlingBuilder.meshPieces(rarity.id))
				local body = model.PrimaryPart :: BasePart
				expect(body.Name).to.equal("Body")
				expect(body.CFrame.Position.X).to.be.near(1, 1e-3)
				expect(body.CFrame.Position.Y).to.be.near(2, 1e-3)
				expect(model:HasTag(ShardVisuals.STARLING_TAG)).to.equal(true)
				if rarity.id ~= 6 then
					expect(body.Color).to.equal(rarity.color)
				end
				-- Pieces keep their layout around the body.
				local halo = model:FindFirstChild("Halo") :: BasePart?
				if halo then
					expect(halo.CFrame.Position.Y - body.CFrame.Position.Y).to.be.near(3, 1e-3)
				end
				model:Destroy()
			end
			template:Destroy()
		end)

		it("finds pieces the importer nested one level down", function()
			local template = fakeTemplate()
			local group = Instance.new("Model")
			group.Name = "StarlingMeshes"
			for _, child in template:GetChildren() do
				child.Parent = group
			end
			group.Parent = template
			local container = Instance.new("Folder")
			template.Parent = container
			expect(StarlingBuilder.meshTemplate(container)).to.equal(template)
			local model = StarlingBuilder.build(4, false, CFrame.new(1, 2, 3), template)
			expect(model:FindFirstChild("Crown")).to.be.ok()
			expect((model.PrimaryPart :: BasePart).CFrame.Position.Y).to.be.near(2, 1e-3)
			model:Destroy()
			container:Destroy()
		end)

		it("picks the expression and accessories per rarity", function()
			local function has(rarity: number, name: string): boolean
				return table.find(StarlingBuilder.meshPieces(rarity), name) ~= nil
			end
			expect(has(1, "ClosedEyeL") and has(1, "ClosedEyeR") and not has(1, "EyeL")).to.equal(true)
			expect(has(3, "EyeL") and has(3, "ClosedEyeR") and not has(3, "EyeR")).to.equal(true)
			expect(has(4, "Crown") and has(4, "CrownGem")).to.equal(true)
			expect(has(6, "Halo") and has(6, "WingL") and has(6, "WingR")).to.equal(true)
			expect(has(2, "Gem") and not has(1, "Gem") and not has(4, "Gem")).to.equal(true)
		end)
	end)

	describe("ShardBuilder", function()
		it("floats every gem above the animated grass (playtest: Meadow shards hid in it)", function()
			for _, isComet in { false, true } do
				local parts = ShardBuilder.build(1, false, isComet, Vector3.new(0, 10, 0))
				-- Grass blades are 2-3 studs: the crystal's body must start above ~1.2 studs.
				local bottom = parts.crystal.CFrame.Position.Y - parts.crystal.Size.Y / 2
				expect(bottom - 10 > 1.2).to.equal(true)
				parts.model:Destroy()
			end
		end)

		-- A stand-in for the imported Blender meshes (assets/models/shards.fbx), away from the origin.
		local function fakeShardTemplate(): Model
			local template = Instance.new("Model")
			template.Name = "Shards"
			for index, name in { "Crystal", "Satellite", "CrownSpikes", "OrbitRing", "StarCrystal" } do
				local piece = Instance.new("Part")
				piece.Name = name
				piece.Size = Vector3.new(1, 3.6, 1)
				piece.CFrame = CFrame.new(40, 8, 40) + Vector3.new(if name == "Crystal" then 0 else 1, index * 0.1, 0)
				piece.Parent = template
			end
			return template
		end

		it("builds the gem from the imported meshes, with the rarity's extra piece", function()
			local template = fakeShardTemplate()
			local container = Instance.new("Folder")
			template.Parent = container
			expect(ShardBuilder.meshTemplate(container)).to.equal(template)
			for _, rarity in Rarities.list do
				local parts = ShardBuilder.build(rarity.id, false, false, Vector3.new(5, 0, 5), template)
				expect(parts.crystal.Name).to.equal("Crystal")
				expect(parts.crystal:HasTag(ShardVisuals.CRYSTAL_TAG)).to.equal(true)
				expect(parts.crystal.Material).to.equal(Enum.Material.Glass)
				expect(parts.crystal.Color).to.equal(rarity.color)
				expect(parts.crystal.CFrame.Position.Y).to.be.near(ShardBuilder.HOVER, 1e-3)
				expect(parts.crystal.Size.Y).to.be.near(3.6 * 0.8, 1e-3)
				local core = parts.model:FindFirstChild("Core") :: BasePart
				expect(core.Material).to.equal(Enum.Material.Neon)
				expect(core.Size.Y < parts.crystal.Size.Y).to.equal(true)
				local extra = ShardBuilder.meshExtra(rarity.id)
				expect(#parts.gems).to.equal(if extra then 3 else 2)
				if extra then
					local piece = parts.model:FindFirstChild(extra) :: BasePart
					expect(piece).to.be.ok()
					-- 1 stud to the side in the template, scaled with the crystal.
					local offset = parts.crystal.CFrame:ToObjectSpace(piece.CFrame).Position
					expect(offset.Magnitude > 0.5).to.equal(true)
					expect(piece.CanCollide).to.equal(false)
				end
				-- Same contract as the Part gem: welded to the crystal, hideable, movable.
				for _, gem in parts.gems do
					if gem ~= parts.crystal then
						expect((gem:FindFirstChildOfClass("WeldConstraint") :: WeldConstraint).Part0).to.equal(
							parts.crystal
						)
					end
				end
				ShardBuilder.setVisible(parts, false)
				expect(core.Transparency).to.equal(1)
				ShardBuilder.setVisible(parts, true)
				expect(parts.crystal.Transparency).to.be.near(0.18, 1e-3)
				ShardBuilder.placeAt(parts, Vector3.new(-3, 2, 9))
				expect(parts.crystal.CFrame.Position.X).to.be.near(-3, 1e-3)
				parts.model:Destroy()
			end
			container:Destroy()
		end)

		it("uses the star crystal for Cosmic and scales comet cores up", function()
			local template = fakeShardTemplate()
			local cosmic = ShardBuilder.build(6, false, false, Vector3.zero, template)
			-- The shell keeps the name Crystal (clients find it by tag and name).
			expect(cosmic.crystal.Name).to.equal("Crystal")
			expect(cosmic.model:FindFirstChild("StarCrystal")).to.equal(nil)
			cosmic.model:Destroy()
			local comet = ShardBuilder.build(1, false, true, Vector3.zero, template)
			expect(comet.crystal.Size.Y).to.be.near(3.6 * 0.8 * 1.7, 1e-3)
			comet.model:Destroy()
		end)

		it("falls back to the Part gem when a needed piece is missing", function()
			local template = fakeShardTemplate()
			local ring = template:FindFirstChild("OrbitRing") :: Instance
			ring:Destroy()
			local mythic = ShardBuilder.build(5, false, false, Vector3.zero, template)
			expect(mythic.model:FindFirstChild("Cap")).to.be.ok()
			expect(mythic.model:FindFirstChild("Orbit")).to.be.ok()
			mythic.model:Destroy()
			-- Other rarities still use the meshes.
			local common = ShardBuilder.build(1, false, false, Vector3.zero, template)
			expect(common.model:FindFirstChild("Cap")).to.equal(nil)
			common.model:Destroy()
			-- Without any template the Part gem is built (no Models folder in tests).
			if ShardBuilder.meshTemplate() == nil then
				local plain = ShardBuilder.build(1, false, false, Vector3.zero)
				expect(plain.model:FindFirstChild("Cap")).to.be.ok()
				plain.model:Destroy()
			end
		end)

		it("builds a hidden-able, movable gem with a beacon", function()
			local parts = ShardBuilder.build(3, true, false, Vector3.new(10, 5, -4))
			expect(parts.model:HasTag(ShardVisuals.SHARD_TAG)).to.equal(true)
			expect(parts.crystal:HasTag(ShardVisuals.CRYSTAL_TAG)).to.equal(true)
			expect(parts.crystal.Anchored).to.equal(true)
			expect(parts.crystal.CanCollide).to.equal(false)

			ShardBuilder.setVisible(parts, false)
			for _, gem in parts.gems do
				expect(gem.Transparency).to.equal(1)
			end
			ShardBuilder.setVisible(parts, true)
			expect(parts.crystal.Transparency).to.equal(parts.crystal:GetAttribute("BaseTransparency"))

			-- Every gem part keeps its offset from the crystal when the shard is moved.
			local probe = parts.gems[#parts.gems]
			local before = parts.crystal.CFrame:ToObjectSpace(probe.CFrame)
			ShardBuilder.placeAt(parts, Vector3.new(-20, 3, 7))
			local position = parts.crystal.CFrame.Position
			expect(position.X).to.be.near(-20, 1e-6)
			expect(position.Z).to.be.near(7, 1e-6)
			expect(position.Y > 3).to.equal(true)
			local after = parts.crystal.CFrame:ToObjectSpace(probe.CFrame)
			expect((after.Position - before.Position).Magnitude).to.be.near(0, 1e-4)
			parts.model:Destroy()
		end)

		it("welds every gem part to the crystal and anchors them together", function()
			local parts = ShardBuilder.build(4, false, false, Vector3.zero)
			expect(#parts.gems > 1).to.equal(true)
			for _, gem in parts.gems do
				if gem ~= parts.crystal then
					local weld = gem:FindFirstChildOfClass("WeldConstraint") :: WeldConstraint
					expect(weld).to.be.ok()
					expect(weld.Part0).to.equal(parts.crystal)
				end
			end
			ShardBuilder.setAnchored(parts, false)
			for _, gem in parts.gems do
				expect(gem.Anchored).to.equal(false)
				expect(gem.Massless).to.equal(true)
			end
			ShardBuilder.setAnchored(parts, true)
			expect(parts.crystal.Anchored).to.equal(true)
			expect(parts.beacon.Anchored).to.equal(true)
			parts.model:Destroy()
		end)

		it("makes comet cores bigger and burning", function()
			local comet = ShardBuilder.build(5, false, true, Vector3.zero)
			local normal = ShardBuilder.build(5, false, false, Vector3.zero)
			expect(comet.crystal.Size.X > normal.crystal.Size.X).to.equal(true)
			expect(comet.crystal:FindFirstChildOfClass("Fire")).to.be.ok()
			expect(comet.model.Name).to.equal("CometCore")
			comet.model:Destroy()
			normal.model:Destroy()
		end)
	end)
end
