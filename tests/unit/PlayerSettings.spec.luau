--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerSettings = require(ReplicatedStorage.Shared.Config.PlayerSettings)

local function setArgs(...: any): (boolean, string?)
	return PlayerSettings.validateSet({ ... }, select("#", ...))
end

return function()
	describe("PlayerSettings", function()
		it("defaults every key to on, in fresh tables", function()
			local a = PlayerSettings.defaults()
			for _, key in PlayerSettings.KEYS do
				expect(a[key]).to.equal(true)
			end
			a.sounds = false
			expect(PlayerSettings.defaults().sounds).to.equal(true)
			expect(PlayerSettings.isSettings(PlayerSettings.defaults())).to.equal(true)
		end)

		it("accepts exactly the known keys with boolean values", function()
			expect(PlayerSettings.isSettings({ sounds = false, effects = true, guide = false })).to.equal(true)
			expect(PlayerSettings.isSettings(nil)).to.equal(false)
			expect(PlayerSettings.isSettings("on")).to.equal(false)
			expect(PlayerSettings.isSettings({ sounds = true, effects = true })).to.equal(false)
			expect(PlayerSettings.isSettings({ sounds = 1, effects = true, guide = true })).to.equal(false)
			expect(PlayerSettings.isSettings({ sounds = true, effects = true, guide = true, volume = true })).to.equal(
				false
			)
			expect(PlayerSettings.isSettings({ sounds = true, effects = true, guide = true, [1] = true })).to.equal(
				false
			)
		end)

		it("validates SetSetting arguments: a known key and a boolean, nothing else", function()
			expect((setArgs("sounds", false))).to.equal(true)
			expect((setArgs("guide", true))).to.equal(true)
			expect((setArgs("volume", true))).to.equal(false)
			expect((setArgs("sounds", "false"))).to.equal(false)
			expect((setArgs("sounds", 0))).to.equal(false)
			expect((setArgs("sounds", 0 / 0))).to.equal(false)
			expect((setArgs("sounds"))).to.equal(false)
			expect((setArgs("sounds", true, true))).to.equal(false)
			expect((setArgs(string.rep("s", 100000), true))).to.equal(false)
			expect((setArgs({ "sounds" }, true))).to.equal(false)
			expect((setArgs(nil, true))).to.equal(false)
		end)

		it("applies a change and reports whether anything changed", function()
			local settings = PlayerSettings.defaults()
			expect(PlayerSettings.apply(settings, "effects", false)).to.equal(true)
			expect(settings.effects).to.equal(false)
			expect(PlayerSettings.apply(settings, "effects", false)).to.equal(false)
			expect(PlayerSettings.apply(settings, "volume" :: any, false)).to.equal(false)
			expect((settings :: any).volume).to.equal(nil)
			expect(PlayerSettings.apply(settings, "guide", "no" :: any)).to.equal(false)
			expect(settings.guide).to.equal(true)
		end)
	end)
end
