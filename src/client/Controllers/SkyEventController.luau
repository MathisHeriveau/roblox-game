--!strict
--[[
	SkyEventController — makes the sky events felt: countdowns (the last five seconds tick, the
	countdown pill pops), a whistle and a toast when a shower falls, the comet banner and target
	marker, a violet dusk while a comet is on (SkyMood), meteor/comet visuals timed on the server
	clock, bump shockwaves and camera shake, and the ⚡ LUCKY STORM banner (coming / on) with its
	fanfare.
	The banners live in the HUD's top-centre column (HudController.mountTop).
	Purely cosmetic: shards exist and are collected server-side regardless.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local ClientNet = require(ReplicatedStorage.Shared.Net.ClientNet)
local CometTracker = require(script.Parent.Parent.Hud.CometTracker)
local CountdownCue = require(script.Parent.Parent.Hud.CountdownCue)
local EventBanner = require(script.Parent.Parent.UI.Components.EventBanner)
local Format = require(ReplicatedStorage.Shared.Game.Format)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local HudController = require(script.Parent.HudController)
local Luck = require(ReplicatedStorage.Shared.Game.Luck)
local LuckBanner = require(script.Parent.Parent.UI.Components.LuckBanner)
local NotificationController = require(script.Parent.NotificationController)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local Sfx = require(script.Parent.Parent.Effects.Sfx)
local SkyMood = require(script.Parent.Parent.Effects.SkyMood)
local Theme = require(script.Parent.Parent.UI.Theme)
local Vfx = require(script.Parent.Parent.Effects.Vfx)

local events = GameConfig.Events
local DUSK_SECONDS = 6
local DAWN_SECONDS = 10

local SkyEventController = {
	name = "SkyEventController",
}

local banner: EventBanner.EventBanner
local luckBanner: LuckBanner.LuckBanner
local luckPop: UIScale
local tracker = CometTracker.new()
local lastCountdownSecond: number? = nil
local countdownPop: UIScale
-- Removes the current comet's target marker (kept until the banner ends: it shows where the core is).
local removeMarker: (() -> ())? = nil

local function rarityColor(value: unknown): Color3
	return if Rarities.isValid(value) then Rarities.get(value :: number).color else Theme.Color.Gold
end

local function localRootPosition(): Vector3?
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.Position else nil
end

local function clearMarker()
	local remove = removeMarker
	removeMarker = nil
	if remove then
		remove()
	end
end

local function onWorldEvent(payload: unknown)
	if type(payload) ~= "table" then
		return
	end
	local event = payload :: any
	if event.kind == "meteors" and type(event.impacts) == "table" and type(event.impactAt) == "number" then
		local count = 0
		for _, impact in event.impacts do
			count += 1
			if count > 40 then
				break
			end
			if type(impact) == "table" and typeof(impact.position) == "Vector3" then
				Vfx.meteor(impact.position, rarityColor(impact.rarity), event.impactAt, events.ImpactDelaySeconds, 1)
			end
		end
		if count > 0 then
			-- The falling whistle, pitched up: the shower is the moment to run.
			Sfx.play(Sfx.WHISTLE, 0.5, 1.5)
			NotificationController.show(`☄️ METEOR SHOWER! {count} shards are falling!`, "info")
		end
	elseif
		event.kind == "cometWarning"
		and typeof(event.position) == "Vector3"
		and type(event.impactAt) == "number"
		and type(event.zoneName) == "string"
	then
		clearMarker()
		local color = rarityColor(event.rarity)
		tracker:warn(event.impactAt, string.sub(event.zoneName, 1, 40))
		removeMarker = Vfx.targetMarker(event.position, Theme.Color.Red, 16)
		Vfx.meteor(event.position, color, event.impactAt, events.CometImpactDelaySeconds, 2.6)
	elseif event.kind == "cometImpact" and typeof(event.position) == "Vector3" then
		local here = localRootPosition()
		if here and (here - event.position).Magnitude < 220 then
			Vfx.cameraShake(1.4, 0.9)
		end
		-- Not the end of the comet: the banner now calls players to the core (CometTracker).
		tracker:impact(Workspace:GetServerTimeNow())
	elseif event.kind == "raid" and typeof(event.position) == "Vector3" then
		Vfx.shockwave(event.position, rarityColor(event.rarity), 18)
		Sfx.playAt(Sfx.IMPACT, event.position, 0.5)
	elseif event.kind == "bump" and typeof(event.position) == "Vector3" then
		Vfx.shockwave(event.position, Theme.Color.Gold, 10)
		Sfx.playAt(Sfx.BUMP, event.position, 0.7)
	elseif event.kind == "luck" then
		-- Fanfare: the storm is on (the server's toast says what it does).
		Sfx.chime(0.8)
		Sfx.play(Sfx.WHISTLE, 0.45, 1.9)
		luckPop.Scale = 1.3
		TweenService:Create(luckPop, TweenInfo.new(0.6, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out), {
			Scale = 1,
		}):Play()
	end
end

local function countdown(attribute: string): number?
	local at = Workspace:GetAttribute(attribute)
	if type(at) ~= "number" then
		return nil
	end
	return at - Workspace:GetServerTimeNow()
end

-- The last seconds before a shower tick, higher and higher, and the countdown pill pops.
local function cueCountdown(meteorIn: number?)
	local tick
	tick, lastCountdownSecond = CountdownCue.step(lastCountdownSecond, meteorIn)
	if tick then
		Sfx.play(Sfx.CLICK, 0.45, 0.8 + (CountdownCue.TICK_FROM - tick) * 0.12)
		countdownPop.Scale = 1.12
		TweenService:Create(countdownPop, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Scale = 1,
		}):Play()
	end
end

local function updateTexts()
	local meteorIn = countdown("NextMeteorAt")
	cueCountdown(meteorIn)
	local cometIn = countdown("NextCometAt")
	local meteorText = if meteorIn == nil
		then ""
		elseif meteorIn > 0 then `☄️ Meteor shower in {Format.duration(meteorIn)}`
		else "☄️ Meteor shower!"
	local cometText = if cometIn == nil
		then ""
		elseif cometIn > 0 then `🌠 Next comet in {Format.duration(cometIn)}`
		else ""
	banner.setCountdowns(meteorText, cometText)

	local now = Workspace:GetServerTimeNow()
	local luck = Luck.status(now, Workspace:GetAttribute("LuckStartsAt"), Workspace:GetAttribute("LuckEndsAt"), events)
	if luck.phase == "active" then
		luckBanner.show(
			"LUCKY STORM!",
			`x{events.LuckMultiplier} LUCK · double showers · {Format.duration(luck.seconds)} left`,
			true
		)
		-- A slow heartbeat while it lasts (this runs 4 times a second).
		luckPop.Scale = 1 + 0.035 * math.sin(now * 5)
	elseif luck.phase == "soon" then
		luckBanner.show("LUCKY STORM SOON", `x{events.LuckMultiplier} luck in {Format.duration(luck.seconds)}!`, false)
	else
		luckBanner.hide()
	end

	local status = tracker:status(Workspace:GetServerTimeNow())
	if status then
		banner.showComet(status.title, status.subtitle)
		SkyMood.set("dusk", DUSK_SECONDS)
	else
		clearMarker()
		banner.hideComet()
		SkyMood.set("day", DAWN_SECONDS)
	end
end

function SkyEventController.init(_self: any)
	banner = EventBanner.new()
	countdownPop = Instance.new("UIScale")
	countdownPop.Name = "CountdownPop"
	countdownPop.Parent = banner.countdowns
	HudController.mountTop(banner.countdowns, HudController.TopSlot.Countdowns)
	HudController.mountTop(banner.comet, HudController.TopSlot.Comet)
	luckBanner = LuckBanner.new()
	luckPop = Instance.new("UIScale")
	luckPop.Name = "LuckPop"
	luckPop.Parent = luckBanner.root
	HudController.mountTop(luckBanner.root, HudController.TopSlot.Luck)
end

function SkyEventController.start(_self: any)
	ClientNet.onEvent("WorldEvent", onWorldEvent)
	while true do
		updateTexts()
		task.wait(0.25)
	end
end

return SkyEventController
