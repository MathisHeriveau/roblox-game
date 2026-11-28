--!strict
--[[
	Integration (Studio only): MeshService turns the generated mesh data into MeshParts under
	ReplicatedStorage.Models at boot, and the island's props are swapped to them.
	Skipped headlessly: Lune has no EditableMesh / AssetService.

	Manual check (Play in Studio): trees, crystals, basalt, pillars, arches, volcanoes and floating
	islands are smooth Blender meshes; Starlings on pedestals and in the Index are the 3D stars;
	the Output shows "MeshService: ... meshes generated" with no warning.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local BOOT_TIMEOUT_SECONDS = 30

return function()
	describe("MeshService (Studio)", function()
		if __LUNE_RUNTIME__ then
			SKIP()
		end

		it("generates a MeshPart for every piece of every data module", function()
			local models = ReplicatedStorage:WaitForChild("Models", BOOT_TIMEOUT_SECONDS) :: Instance
			expect(models).to.be.ok()
			for _, module in ServerScriptService.Server.Systems.Meshes.Data:GetChildren() do
				local model = models:WaitForChild(module.Name, BOOT_TIMEOUT_SECONDS) :: Model
				expect(model).to.be.ok()
				if model:GetAttribute("Generated") then
					local pieces = require(module :: ModuleScript) :: { { name: string } }
					for _, piece in pieces do
						local part = model:FindFirstChild(piece.name)
						expect(part and part:IsA("MeshPart")).to.equal(true)
					end
				end
			end
		end)

		it("swaps the island's props to meshes", function()
			local props = Workspace:WaitForChild("Map", BOOT_TIMEOUT_SECONDS)
				:WaitForChild("Props", BOOT_TIMEOUT_SECONDS)
			local deadline = os.clock() + BOOT_TIMEOUT_SECONDS
			local function meshCount(): number
				local count = 0
				for _, child in props:GetChildren() do
					if child:GetAttribute("Mesh") then
						count += 1
					end
				end
				return count
			end
			while meshCount() < #props:GetChildren() and os.clock() < deadline do
				task.wait(0.5)
			end
			expect(meshCount()).to.equal(#props:GetChildren())
		end)
	end)
end
