--!strict
--[[
	HatchController — the hatch moment. When your delivery hatches Starlings, the best one is
	revealed (HatchHype sizes it): the 3D Starling pops in and spins on a card, its rarity in giant
	letters, confetti bursts, rarer ones get light rays, a dimmed screen, a boom and a camera shake.
	Tier 1 (commons) is a quick card that never blocks play; from tier 2, tap anywhere to skip.
	When someone else hatches a big one (HatchHype.announces), everyone gets a toast and a chime.

	Purely cosmetic: driven by the "hatch" WorldEvent; the Starling exists server-side regardless.
	Effects off (⚙️) keeps the card but drops confetti, rays motion and the shake.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local ClientNet = require(ReplicatedStorage.Shared.Net.ClientNet)
local Create = require(script.Parent.Parent.UI.Create)
local Economy = require(ReplicatedStorage.Shared.Game.Economy)
local Format = require(ReplicatedStorage.Shared.Game.Format)
local HatchHype = require(ReplicatedStorage.Shared.Game.HatchHype)
local HatchReveal = require(script.Parent.Parent.UI.Components.HatchReveal)
local Layers = require(script.Parent.Parent.UI.Layers)
local NotificationController = require(script.Parent.NotificationController)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local Settings = require(script.Parent.Parent.Settings)
local Sfx = require(script.Parent.Parent.Effects.Sfx)
local StarlingViewport = require(script.Parent.Parent.UI.Components.StarlingViewport)
local Theme = require(script.Parent.Parent.UI.Theme)
local Vfx = require(script.Parent.Parent.Effects.Vfx)

local POP_SECONDS = 0.4
local FADE_SECONDS = 0.25
-- Degrees per second.
local RAYS_SPIN = 28
local MODEL_SPIN = 1.6 -- radians per second

local HatchController = {
	name = "HatchController",
}

local gui: ScreenGui
local scale: UIScale
type Showing = { tier: number, finish: () -> () }
local showing: Showing? = nil

local function throwConfetti(view: HatchReveal.HatchReveal)
	local random = Random.new()
	for _, piece in view.confetti:GetChildren() do
		if piece:IsA("GuiObject") then
			local angle = random:NextNumber(0, math.pi * 2)
			local distance = random:NextNumber(160, 520)
			local seconds = random:NextNumber(0.8, 1.5)
			local target = piece.Position
				+ UDim2.fromOffset(math.cos(angle) * distance, math.sin(angle) * distance * 0.75 + 90)
			TweenService:Create(piece, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = target,
				Rotation = piece.Rotation + random:NextNumber(-540, 540),
				BackgroundTransparency = 1,
			}):Play()
		end
	end
end

local function play(rarity: number, shiny: boolean, count: number)
	local reveal = HatchHype.reveal(rarity, shiny)
	local current = showing
	if current then
		-- One reveal at a time: a bigger hatch cuts in, a smaller one is left to its toast.
		if reveal.tier <= current.tier then
			return
		end
		current.finish()
	end

	local effects = Settings.get("effects")
	local income = Economy.starlingIncome({ rarity = rarity, shiny = shiny })
	local extra = if count > 1 then `  ·  +{count - 1} more` else ""
	local viewport = StarlingViewport.new(rarity, shiny)
	local view = HatchReveal.new({
		reveal = reveal,
		color = Rarities.get(rarity).color,
		subtitle = `+💰{Format.compact(income)}/s{extra}`,
		shiny = shiny,
		viewport = viewport,
	})
	if not effects then
		view.confetti:ClearAllChildren()
	end
	view.pop.Scale = 0
	view.title.Size = UDim2.fromScale(0.6, 0.16)
	view.root.Parent = gui

	TweenService:Create(view.pop, TweenInfo.new(POP_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1,
	}):Play()
	-- The title lands a beat after the card, a size bigger than it ends.
	task.delay(0.12, function()
		TweenService:Create(
			view.title,
			TweenInfo.new(0.45, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out),
			{ Size = UDim2.fromScale(1, 0.22) }
		):Play()
	end)
	if effects then
		throwConfetti(view)
	end

	if reveal.tier >= 3 then
		Sfx.play(Sfx.IMPACT, 0.55, 0.8)
		Vfx.cameraShake(reveal.shake, 0.7)
	end
	if reveal.tier >= 2 then
		Sfx.chime(0.7)
	end
	Sfx.play(Sfx.PICKUP, 0.6, reveal.pitch)

	local model = viewport:FindFirstChild("Starling") :: Model?
	local pivot = if model then model:GetPivot() else CFrame.new()
	local spin = 0
	local step = RunService.RenderStepped:Connect(function(dt: number)
		spin += dt * MODEL_SPIN
		if model and model.Parent then
			model:PivotTo(pivot * CFrame.Angles(0, math.sin(spin) * 0.9, 0))
		end
		local rays = view.rays
		if rays and effects then
			rays.Rotation = (rays.Rotation + dt * RAYS_SPIN) % 360
		end
	end)

	local done = false
	local skip: RBXScriptConnection? = nil
	local entry: Showing
	local function finish()
		if done then
			return
		end
		done = true
		step:Disconnect()
		if skip then
			skip:Disconnect()
		end
		if showing == entry then
			showing = nil
		end
		local fade =
			TweenService:Create(view.pop, TweenInfo.new(FADE_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
				Scale = 0,
			})
		fade.Completed:Once(function()
			view.root:Destroy()
		end)
		fade:Play()
		local dim = view.dim
		if dim then
			TweenService:Create(dim, TweenInfo.new(FADE_SECONDS), { BackgroundTransparency = 1 }):Play()
		end
		local rays = view.rays
		if rays then
			rays.Visible = false
		end
	end
	entry = { tier = reveal.tier, finish = finish }
	showing = entry
	local dim = view.dim
	if dim then
		skip = dim.Activated:Connect(finish)
	end
	task.delay(reveal.seconds, finish)
end

local function announce(userId: number, rarity: number, shiny: boolean)
	local other = Players:GetPlayerByUserId(userId)
	if other == nil then
		return
	end
	-- The name comes from the local Player object (never text sent by the server or a client).
	local name = `{if shiny then "SHINY " else ""}{string.upper(Rarities.get(rarity).name)}`
	NotificationController.show(`🌟 {other.DisplayName} hatched a {name} Starling!`, "rarity", rarity)
	Sfx.chime(0.45)
end

local function onWorldEvent(payload: unknown)
	if type(payload) ~= "table" then
		return
	end
	local event = payload :: any
	if
		event.kind ~= "hatch"
		or type(event.userId) ~= "number"
		or not Rarities.isValid(event.rarity)
		or type(event.shiny) ~= "boolean"
	then
		return
	end
	local count = if type(event.count) == "number" and event.count == event.count
		then math.clamp(math.floor(event.count), 1, 99)
		else 1
	if event.userId == Players.LocalPlayer.UserId then
		play(event.rarity, event.shiny, count)
	elseif HatchHype.announces(event.rarity, event.shiny) then
		announce(event.userId, event.rarity, event.shiny)
	end
end

function HatchController.init(_self: any)
	scale = Instance.new("UIScale")
	gui = Create("ScreenGui", {
		Name = "HatchReveal",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = Layers.Reveal,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, { scale }) :: ScreenGui
end

function HatchController.start(_self: any)
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	local camera = Workspace.CurrentCamera
	if camera then
		local function rescale()
			scale.Scale = Theme.scaleFor(camera.ViewportSize)
		end
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
		rescale()
	end
	ClientNet.onEvent("WorldEvent", onWorldEvent)
end

return HatchController
