--!strict
--[[
	ShopViews — pure view models of the shop cards (upgrades, zones, rebirth) and the scroll maths
	that opens the shop on a section. Display only: the server re-checks every purchase.

	  ShopViews.upgrade(upgrade)(state) / ShopViews.zone(zone)(state) / ShopViews.rebirth(state)
	      -> ShopCard.CardView
	  ShopViews.canvasOffset(pixelOffset, localHeight, pixelHeight, currentCanvas) -> number

	Locked cards still show their price ("🔒 💰 8K"): a goal you can see is a goal you play for
	(playtest 2026-11-28 #8: locked zones only showed a padlock).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Game.Economy)
local Format = require(ReplicatedStorage.Shared.Game.Format)
local PlayerStateTypes = require(ReplicatedStorage.Shared.Types.PlayerState)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local ShopCard = require(script.Parent.Parent.UI.Components.ShopCard)
local Upgrades = require(ReplicatedStorage.Shared.Config.Upgrades)
local Zones = require(ReplicatedStorage.Shared.Config.Zones)

type PlayerState = PlayerStateTypes.PlayerState
type CardView = ShopCard.CardView

local ShopViews = {}

local function number(value: number): string
	-- Magnet radius has decimals; everything else is whole.
	return if value == math.floor(value) then Format.compact(value) else string.format("%.1f", value)
end

local function costButton(cost: number, coins: number): (string, string)
	return `💰 {Format.compact(cost)}`, if coins >= cost then "buy" else "poor"
end

-- The padlock and the price you will pay once the previous step is done.
function ShopViews.lockedPrice(cost: number): string
	return `🔒 💰 {Format.compact(cost)}`
end

function ShopViews.upgrade(upgrade: Upgrades.Upgrade): (PlayerState) -> CardView
	return function(state)
		local level = (state.upgrades :: any)[upgrade.id] :: number
		local current = Economy.upgradeEffect(upgrade.id, level)
		local cost = Economy.upgradeCost(upgrade.id, level)
		if cost == nil then
			return {
				icon = upgrade.icon,
				title = upgrade.name,
				description = `{upgrade.description}: {number(current)}`,
				level = `Level {level} / {upgrade.maxLevel} · MAXED`,
				buttonText = "MAX",
				state = "max",
			}
		end
		local text, buttonState = costButton(cost, state.coins)
		return {
			icon = upgrade.icon,
			title = upgrade.name,
			description = `{upgrade.description}: {number(current)} → {number(
				Economy.upgradeEffect(upgrade.id, level + 1)
			)}`,
			level = `Level {level} / {upgrade.maxLevel}`,
			buttonText = text,
			state = buttonState,
		}
	end
end

local function bestRarity(zone: Zones.Zone): string
	local best = 1
	for id, weight in zone.weights do
		if weight > 0 then
			best = id
		end
	end
	return Rarities.get(best).name
end

function ShopViews.zone(zone: Zones.Zone): (PlayerState) -> CardView
	return function(state)
		local description = `Shards up to {bestRarity(zone)} rarity`
		local level = `Zone {zone.tier}`
		if zone.tier <= state.zoneTier then
			return {
				icon = zone.icon,
				title = zone.name,
				description = description,
				level = level,
				buttonText = "UNLOCKED",
				state = "owned",
			}
		elseif zone.tier > state.zoneTier + 1 then
			return {
				icon = zone.icon,
				title = zone.name,
				description = `Unlock {Zones.get(zone.tier - 1).name} first`,
				level = level,
				buttonText = ShopViews.lockedPrice(zone.unlockCost),
				state = "locked",
			}
		end
		local text, buttonState = costButton(zone.unlockCost, state.coins)
		return {
			icon = zone.icon,
			title = zone.name,
			description = description,
			level = level,
			buttonText = text,
			state = buttonState,
		}
	end
end

function ShopViews.rebirth(state: PlayerState): CardView
	local nextMultiplier = Economy.multiplier(state.rebirths + 1, state.indexCount)
	local level = `Rebirths: {state.rebirths} · income x{state.multiplier}`
	if state.zoneTier < Zones.COUNT then
		return {
			icon = "🌟",
			title = "Rebirth",
			description = `Unlock {Zones.get(Zones.COUNT).name} to rebirth`,
			level = level,
			buttonText = ShopViews.lockedPrice(state.rebirthCost),
			state = "locked",
		}
	end
	local text, buttonState = costButton(state.rebirthCost, state.coins)
	return {
		icon = "🌟",
		title = "Rebirth",
		description = `Reset progress, earn x{nextMultiplier} income forever`,
		level = level,
		buttonText = text,
		state = buttonState,
	}
end

--[[
	Canvas position that brings a list child `pixelOffset` screen pixels below the list's top edge
	to the top. AbsolutePosition is in screen pixels (after every UIScale, including the bounce of
	a panel that is still opening) while CanvasPosition is in the list's own units: the child's
	local height over its pixel height converts one to the other. Playtest: REBIRTH opened the shop
	with the rebirth card cut off, because the offset was used unconverted (UIScale 0.79 x 0.82).
]]
function ShopViews.canvasOffset(pixelOffset: number, localHeight: number, pixelHeight: number, current: number): number
	if pixelHeight <= 0 or localHeight <= 0 or pixelOffset ~= pixelOffset then
		return current
	end
	return math.max(0, current + pixelOffset * localHeight / pixelHeight)
end

return table.freeze(ShopViews)
