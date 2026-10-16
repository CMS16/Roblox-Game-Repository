--!strict
--[[
	Theme.luau
	UI helper module that provides standardized creation helpers for text, frames,
	layouts, and tween animations adhering to the central Theme in Constants.luau.
--]]

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared", 15) or error("[UI] ReplicatedStorage.Shared not found")
local Constants = require(Shared:WaitForChild("Constants"))

local Theme = {}

Theme.THEME = Constants.THEME

--[[
	Creates a standard UIStroke outline for panels and elements.
--]]
function Theme.CreateStroke(parent: Instance, color: Color3?, thickness: number?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or Constants.THEME.COLOR_PANEL_BORDER
	stroke.Thickness = thickness or 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
	return stroke
end

--[[
	Creates a UICorner for rounded UI edges.
--]]
function Theme.CreateCorner(parent: Instance, radius: UDim?): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius or UDim.new(0, 4)
	corner.Parent = parent
	return corner
end

--[[
	Creates standardized UIPadding.
--]]
function Theme.CreatePadding(parent: Instance, top: number?, bottom: number?, left: number?, right: number?): UIPadding
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, top or 16)
	padding.PaddingBottom = UDim.new(0, bottom or 16)
	padding.PaddingLeft = UDim.new(0, left or 16)
	padding.PaddingRight = UDim.new(0, right or 16)
	padding.Parent = parent
	return padding
end

--[[
	Tweens any instance property with default transition speed.
--]]
function Theme.Tween(instance: Instance, properties: { [string]: any }, duration: number?, style: Enum.EasingStyle?): Tween
	local tweenInfo = TweenInfo.new(
		duration or Constants.THEME.TRANSITION_DURATION,
		style or Enum.EasingStyle.Quad,
		Enum.EasingDirection.Out
	)
	local tween = TweenService:Create(instance, tweenInfo, properties)
	tween:Play()
	return tween
end

return table.freeze(Theme)

