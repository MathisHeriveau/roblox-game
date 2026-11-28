--!strict
--[[
	CountdownCue: the audible build-up before a meteor shower.
	Playtest 2026-11-28 (owner): "il faut tout le temps un truc en son" — the wait was silent.
]]

local StarterPlayer = game:GetService("StarterPlayer")

local CountdownCue = require(StarterPlayer.StarterPlayerScripts.Client.Hud.CountdownCue)

local function run(samples: { number? }): { number }
	local ticks = {}
	local last: number? = nil
	for _, remaining in samples do
		local tick
		tick, last = CountdownCue.step(last, remaining)
		if tick then
			table.insert(ticks, tick)
		end
	end
	return ticks
end

return function()
	describe("CountdownCue.step", function()
		it("ticks once per second over the last five seconds", function()
			local samples = {}
			for remaining = 8, -0.5, -0.25 do
				table.insert(samples, remaining)
			end
			expect(table.concat(run(samples), ",")).to.equal("5,4,3,2,1")
		end)

		it("stays quiet far from the shower", function()
			expect(#run({ 39.9, 30, 20.2, 10, 6 })).to.equal(0)
		end)

		it("starts ticking mid-countdown for a player who just joined", function()
			expect(table.concat(run({ 2.6, 2.3, 1.9, 1.1, 0.7 }), ",")).to.equal("3,2,1")
		end)

		it("does not tick again when the next shower is scheduled", function()
			-- The server moves NextMeteorAt 40 s ahead right after the shower starts.
			expect(table.concat(run({ 1.2, 0.4, 39.8, 39.5 }), ",")).to.equal("2,1")
		end)

		it("ignores missing or broken values", function()
			local nan = 0 / 0
			expect(#run({ nil, nan, nil })).to.equal(0)
			local tick, last = CountdownCue.step(4, nil)
			expect(tick).to.equal(nil)
			expect(last).to.equal(4)
		end)
	end)
end
