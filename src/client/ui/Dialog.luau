--!strict
--[[
	Dialog.luau
	Confirmation modal for Exit and critical player prompts.
	Displays a focused confirmation box with backdrop dimming and smooth tweens.
--]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared", 15) or error("[UI] ReplicatedStorage.Shared not found")
local Constants = require(Shared:WaitForChild("Constants"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local Button = require(script.Parent:WaitForChild("Button"))

local Dialog = {}
Dialog.__index = Dialog

local player = Players.LocalPlayer

--[[
	Displays the "Leave Game?" confirmation dialog.
--]]
function Dialog.ShowExitConfirm(parentScreenGui: ScreenGui)
	-- Dimmed modal backdrop
	local backdrop = Instance.new("TextButton")
	backdrop.Name = "ExitDialogBackdrop"
	backdrop.Size = UDim2.new(1, 0, 1, 0)
	backdrop.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	backdrop.BackgroundTransparency = 1
	backdrop.AutoButtonColor = false
	backdrop.Text = ""
	backdrop.ZIndex = 50
	backdrop.Parent = parentScreenGui

	-- Centered Dialog Box
	local dialogBox = Instance.new("Frame")
	dialogBox.Name = "DialogBox"
	dialogBox.Size = UDim2.new(0, 380, 0, 200)
	dialogBox.Position = UDim2.new(0.5, 0, 0.5, 0)
	dialogBox.AnchorPoint = Vector2.new(0.5, 0.5)
	dialogBox.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG
	dialogBox.BackgroundTransparency = 1
	dialogBox.ZIndex = 51
	dialogBox.Parent = backdrop

	Theme.CreateCorner(dialogBox, UDim.new(0, 6))
	Theme.CreateStroke(dialogBox, Constants.THEME.COLOR_PANEL_BORDER, 1)
	Theme.CreatePadding(dialogBox, 20, 20, 24, 24)

	-- Title
	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "DialogTitle"
	titleLabel.Size = UDim2.new(1, 0, 0, 32)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Constants.THEME.FONT_TITLE
	titleLabel.TextSize = 24
	titleLabel.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	titleLabel.TextXAlignment = Enum.TextXAlignment.Center
	titleLabel.Text = "LEAVE GAME?"
	titleLabel.ZIndex = 52
	titleLabel.Parent = dialogBox

	-- Body Description
	local descLabel = Instance.new("TextLabel")
	descLabel.Name = "DialogDesc"
	descLabel.Size = UDim2.new(1, 0, 0, 44)
	descLabel.Position = UDim2.new(0, 0, 0, 36)
	descLabel.BackgroundTransparency = 1
	descLabel.Font = Constants.THEME.FONT_BODY
	descLabel.TextSize = 14
	descLabel.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
	descLabel.TextWrapped = true
	descLabel.TextXAlignment = Enum.TextXAlignment.Center
	descLabel.Text = "Are you sure you want to exit to Roblox? Any unsaved progress will be saved."
	descLabel.ZIndex = 52
	descLabel.Parent = dialogBox

	-- Button Row Container
	local buttonRow = Instance.new("Frame")
	buttonRow.Name = "ButtonRow"
	buttonRow.Size = UDim2.new(1, 0, 0, 48)
	buttonRow.Position = UDim2.new(0, 0, 1, -48)
	buttonRow.BackgroundTransparency = 1
	buttonRow.ZIndex = 52
	buttonRow.Parent = dialogBox

	local listLayout = Instance.new("UIListLayout")
	listLayout.FillDirection = Enum.FillDirection.Horizontal
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	listLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	listLayout.Padding = UDim.new(0, 16)
	listLayout.Parent = buttonRow

	local isClosing = false
	local function closeDialog()
		if isClosing then return end
		isClosing = true
		Theme.Tween(backdrop, { BackgroundTransparency = 1 }, 0.15)
		Theme.Tween(dialogBox, { Size = UDim2.new(0, 340, 0, 180), BackgroundTransparency = 1 }, 0.15).Completed:Connect(function()
			backdrop:Destroy()
		end)
	end

	-- Cancel Button
	local cancelButton = Button.Create({
		Text = "CANCEL",
		Type = "Secondary",
		Size = UDim2.new(0, 140, 0, 44),
		OnClick = closeDialog,
	})
	cancelButton.ZIndex = 53
	cancelButton.Parent = buttonRow

	-- Confirm Leave Button (calls LocalPlayer:Kick)
	local leaveButton = Button.Create({
		Text = "YES, LEAVE",
		Type = "Danger",
		Size = UDim2.new(0, 140, 0, 44),
		OnClick = function()
			player:Kick("Thanks for playing!")
		end,
	})
	leaveButton.ZIndex = 53
	leaveButton.Parent = buttonRow

	-- Animate In
	dialogBox.Size = UDim2.new(0, 340, 0, 180)
	Theme.Tween(backdrop, { BackgroundTransparency = 0.5 }, 0.2)
	Theme.Tween(dialogBox, { Size = UDim2.new(0, 380, 0, 200), BackgroundTransparency = 0 }, 0.2)
end

return table.freeze(Dialog)

