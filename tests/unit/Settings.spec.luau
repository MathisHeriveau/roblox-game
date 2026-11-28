--!strict
local StarterPlayer = game:GetService("StarterPlayer")

local Settings = require(StarterPlayer.StarterPlayerScripts.Client.Settings)

return function()
	describe("Settings", function()
		afterEach(function()
			for _, info in Settings.LABELS do
				Settings.set(info.key, true)
			end
		end)

		it("starts with everything on and has a label per key", function()
			for _, info in Settings.LABELS do
				expect(Settings.get(info.key)).to.equal(true)
				expect(#info.label > 0).to.equal(true)
			end
		end)

		it("toggles and notifies only on real changes", function()
			local changes: { string } = {}
			local connection = Settings.changed:connect(function(key)
				table.insert(changes, key)
			end)
			Settings.toggle("sounds")
			expect(Settings.get("sounds")).to.equal(false)
			Settings.set("sounds", false)
			expect(#changes).to.equal(1)
			expect(changes[1]).to.equal("sounds")
			connection:disconnect()
		end)

		-- Regression (playtest #10): the saved choices come back from the server on join.
		it("loads saved values and notifies only the keys that changed", function()
			local changes: { string } = {}
			local connection = Settings.changed:connect(function(key)
				table.insert(changes, key)
			end)
			Settings.load({ sounds = false, effects = true, guide = false })
			expect(Settings.get("sounds")).to.equal(false)
			expect(Settings.get("effects")).to.equal(true)
			expect(Settings.get("guide")).to.equal(false)
			table.sort(changes)
			expect(#changes).to.equal(2)
			expect(changes[1]).to.equal("guide")
			expect(changes[2]).to.equal("sounds")
			connection:disconnect()
		end)

		it("ignores malformed saved values", function()
			Settings.load(nil)
			Settings.load("off")
			Settings.load({ sounds = "off", effects = 0, guide = false, volume = false })
			expect(Settings.get("sounds")).to.equal(true)
			expect(Settings.get("effects")).to.equal(true)
			expect(Settings.get("guide")).to.equal(true)
		end)
	end)
end
