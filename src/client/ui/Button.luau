--!strict
--[[
	Button.luau
	Reusable tactile UI button component adhering to the SCP Game Design.
	- Supports Emphasized mode (Start button with amber accent fill)
	- Supports Standard mode (text button with hover slide & color highlight)
	- Minimum 48px height for touch ergonomics
	- TweenService hover transitions (<0.2s)
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared", 15) or error("[UI] ReplicatedStorage.Shared not found")
local Constants = require(Shared:WaitForChild("Constants"))
local Theme = require(script.Parent:WaitForChild("Theme"))

local Button = {}
Button.__index = Button

export type ButtonType = "Emphasized" | "Standard" | "Danger" | "Secondary"

export type ButtonConfig = {
	Text: string,
	Type: ButtonType?,
	Size: UDim2?,
	LayoutOrder: number?,
	OnClick: () -> (),
}

function Button.Create(config: ButtonConfig): TextButton
	local btnType = config.Type or "Standard"
	local btnHeight = math.max(48, Constants.THEME.BUTTON_MIN_HEIGHT)

	local button = Instance.new("TextButton")
	button.Name = config.Text .. "Button"
	button.Size = config.Size or UDim2.new(1, 0, 0, btnHeight)
	button.AutoButtonColor = false
	button.LayoutOrder = config.LayoutOrder or 0
	button.Text = "" -- Inner label handles text for crisp layout & padding

	-- Background styling based on button type
	if btnType == "Emphasized" then
		button.BackgroundColor3 = Constants.THEME.COLOR_BUTTON_START_BG
		button.BackgroundTransparency = 0
		Theme.CreateCorner(button, UDim.new(0, 4))
	elseif btnType == "Secondary" then
		button.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BORDER
		button.BackgroundTransparency = 0.5
		Theme.CreateCorner(button, UDim.new(0, 4))
		Theme.CreateStroke(button, Constants.THEME.COLOR_PANEL_BORDER, 1)
	else
		button.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
		button.BackgroundTransparency = 1
	end

	-- Accent indicator bar (animates on hover for standard buttons)
	local accentBar = Instance.new("Frame")
	accentBar.Name = "AccentBar"
	accentBar.Size = UDim2.new(0, 4, 0.7, 0)
	accentBar.Position = UDim2.new(0, 0, 0.15, 0)
	accentBar.BackgroundColor3 = Constants.THEME.COLOR_ACCENT
	accentBar.BackgroundTransparency = 1 -- Hidden until hovered
	accentBar.BorderSizePixel = 0
	accentBar.Parent = button

	-- Inner Text Label
	local label = Instance.new("TextLabel")
	label.Name = "ButtonLabel"
	label.Size = UDim2.new(1, -12, 1, 0)
	label.Position = UDim2.new(0, btnType == "Emphasized" and 16 or 8, 0, 0)
	label.BackgroundTransparency = 1
	label.Font = Constants.THEME.FONT_BUTTON
	label.TextSize = Constants.THEME.TEXT_SIZE_BUTTON
	label.TextXAlignment = (btnType == "Emphasized" or btnType == "Standard") and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
	label.Text = config.Text
	label.Parent = button

	if btnType == "Emphasized" then
		label.TextColor3 = Constants.THEME.COLOR_BUTTON_START_TEXT
	elseif btnType == "Danger" then
		label.TextColor3 = Constants.THEME.COLOR_DANGER
	else
		label.TextColor3 = Constants.THEME.COLOR_BUTTON_DEFAULT_TEXT
	end

	-- Hover animation states
	local function onHover()
		if btnType == "Emphasized" then
			Theme.Tween(button, { BackgroundColor3 = Constants.THEME.COLOR_BUTTON_START_HOVER_BG }, 0.15)
			Theme.Tween(label, { Position = UDim2.new(0, 20, 0, 0) }, 0.15)
		elseif btnType == "Danger" then
			Theme.Tween(label, { TextColor3 = Constants.THEME.COLOR_DANGER_HOVER, Position = UDim2.new(0, 14, 0, 0) }, 0.15)
			Theme.Tween(accentBar, { BackgroundTransparency = 0, BackgroundColor3 = Constants.THEME.COLOR_DANGER_HOVER }, 0.15)
		else
			Theme.Tween(label, { TextColor3 = Constants.THEME.COLOR_BUTTON_HOVER_TEXT, Position = UDim2.new(0, 14, 0, 0) }, 0.15)
			Theme.Tween(accentBar, { BackgroundTransparency = 0, BackgroundColor3 = Constants.THEME.COLOR_ACCENT }, 0.15)
		end
	end

	local function onUnhover()
		if btnType == "Emphasized" then
			Theme.Tween(button, { BackgroundColor3 = Constants.THEME.COLOR_BUTTON_START_BG }, 0.15)
			Theme.Tween(label, { Position = UDim2.new(0, 16, 0, 0) }, 0.15)
		elseif btnType == "Danger" then
			Theme.Tween(label, { TextColor3 = Constants.THEME.COLOR_DANGER, Position = UDim2.new(0, 8, 0, 0) }, 0.15)
			Theme.Tween(accentBar, { BackgroundTransparency = 1 }, 0.15)
		else
			Theme.Tween(label, { TextColor3 = Constants.THEME.COLOR_BUTTON_DEFAULT_TEXT, Position = UDim2.new(0, 8, 0, 0) }, 0.15)
			Theme.Tween(accentBar, { BackgroundTransparency = 1 }, 0.15)
		end
	end

	button.MouseEnter:Connect(onHover)
	button.MouseLeave:Connect(onUnhover)
	button.SelectionGained:Connect(onHover)
	button.SelectionLost:Connect(onUnhover)

	-- Click / Activate trigger
	button.Activated:Connect(function()
		-- Quick click tactile bounce
		if btnType == "Emphasized" then
			Theme.Tween(button, { Size = UDim2.new(1, -4, 0, btnHeight - 2) }, 0.05).Completed:Connect(function()
				Theme.Tween(button, { Size = config.Size or UDim2.new(1, 0, 0, btnHeight) }, 0.1)
			end)
		end
		config.OnClick()
	end)

	return button
end

return table.freeze(Button)

