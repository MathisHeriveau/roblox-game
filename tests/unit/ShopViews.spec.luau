--!strict
--[[
	ShopViews: the shop cards and the "open on a section" scroll.
	Playtest 2026-11-28: locked zones only showed 🔒 (#8); REBIRTH opened the shop with the rebirth
	card cut off (pixel offset used as canvas units under a 0.79 UIScale).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")

local ShopViews = require(StarterPlayer.StarterPlayerScripts.Client.Menu.ShopViews)
local Upgrades = require(ReplicatedStorage.Shared.Config.Upgrades)
local Zones = require(ReplicatedStorage.Shared.Config.Zones)

local function state(overrides: { [string]: any }?): any
	local base: { [string]: any } = {
		coins = 500,
		rebirths = 0,
		multiplier = 1,
		indexCount = 0,
		rebirthCost = 1000000,
		zoneTier = 1,
		upgrades = { speed = 0, carry = 0, magnet = 0, slots = 0 },
	}
	if overrides then
		for key, value in overrides do
			base[key] = value
		end
	end
	return base
end

return function()
	describe("ShopViews.zone", function()
		it("prices the next zone and colours the button by affordability", function()
			local desert = ShopViews.zone(Zones.get(2))
			expect(desert(state({ coins = 500 })).state).to.equal("buy")
			expect(desert(state({ coins = 10 })).state).to.equal("poor")
			expect(string.find(desert(state()).buttonText, "400", 1, true)).to.be.ok()
		end)

		it("shows the price of a zone that is still behind another one (#8)", function()
			local lava = ShopViews.zone(Zones.get(3))(state({ zoneTier = 1 }))
			expect(lava.state).to.equal("locked")
			expect(string.find(lava.buttonText, "🔒", 1, true)).to.be.ok()
			expect(string.find(lava.buttonText, "8K", 1, true)).to.be.ok()
			expect(string.find(lava.description, Zones.get(2).name, 1, true)).to.be.ok()
		end)

		it("marks owned zones", function()
			expect(ShopViews.zone(Zones.get(2))(state({ zoneTier = 3 })).state).to.equal("owned")
		end)
	end)

	describe("ShopViews.rebirth", function()
		it("shows the rebirth price behind the padlock until the last zone is open", function()
			local view = ShopViews.rebirth(state({ zoneTier = 2, rebirthCost = 2500000 }))
			expect(view.state).to.equal("locked")
			expect(string.find(view.buttonText, "2.5M", 1, true)).to.be.ok()
		end)

		it("becomes buyable once the last zone is open and coins suffice", function()
			local view = ShopViews.rebirth(state({ zoneTier = Zones.COUNT, coins = 3e6, rebirthCost = 1e6 }))
			expect(view.state).to.equal("buy")
		end)
	end)

	describe("ShopViews.upgrade", function()
		it("shows the next level's effect and its cost", function()
			local view = ShopViews.upgrade(Upgrades.list[1])(state())
			expect(string.find(view.description, "→", 1, true)).to.be.ok()
			expect(string.find(view.buttonText, "💰", 1, true)).to.be.ok()
		end)
	end)

	describe("ShopViews.canvasOffset", function()
		it("converts screen pixels to canvas units through the UI scale", function()
			-- Header 36 units tall drawn 28.3 px tall (UIScale 0.79): 342 px down = 435 units.
			expect(ShopViews.canvasOffset(342.3, 36, 28.3, 0)).to.be.near(435.4, 0.5)
			expect(ShopViews.canvasOffset(100, 36, 36, 50)).to.equal(150)
		end)

		it("never scrolls above the top and ignores broken layouts", function()
			expect(ShopViews.canvasOffset(-500, 36, 36, 100)).to.equal(0)
			expect(ShopViews.canvasOffset(100, 36, 0, 42)).to.equal(42)
			expect(ShopViews.canvasOffset(0 / 0, 36, 36, 42)).to.equal(42)
		end)
	end)
end
