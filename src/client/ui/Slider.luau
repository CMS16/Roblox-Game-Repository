--!strict
--[[
	Slider.luau
	Custom interactive volume slider component.
	- Supports both Mouse dragging and Mobile Touch dragging seamlessly
	- Real-time live callback while dragging (for immediate audio preview)
	- Release callback when dragging completes (for persisting to SaveService)
	- Crisp typography and percentage readout
--]]

local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared", 15) or error("[UI] ReplicatedStorage.Shared not found")
local Constants = require(Shared:WaitForChild("Constants"))
local Theme = require(script.Parent:WaitForChild("Theme"))

local Slider = {}
Slider.__index = Slider

export type SliderConfig = {
	Title: string,
	InitialValue: number,
	OnChanged: (value: number) -> (),
	OnReleased: (value: number) -> (),
}

function Slider.Create(config: SliderConfig): Frame
	local currentValue = math.clamp(config.InitialValue, 0, 1)
	local isDragging = false
	local activeInputObject: InputObject? = nil

	-- Root Container Frame
	local container = Instance.new("Frame")
	container.Name = config.Title .. "Slider"
	container.Size = UDim2.new(1, 0, 0, 68)
	container.BackgroundTransparency = 1

	-- Top Header Row (Title on Left, Percentage on Right)
	local headerRow = Instance.new("Frame")
	headerRow.Name = "HeaderRow"
	headerRow.Size = UDim2.new(1, 0, 0, 24)
	headerRow.BackgroundTransparency = 1
	headerRow.Parent = container

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "TitleLabel"
	titleLabel.Size = UDim2.new(0.7, 0, 1, 0)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Constants.THEME.FONT_BUTTON
	titleLabel.TextSize = 18
	titleLabel.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.Text = config.Title
	titleLabel.Parent = headerRow

	local valueLabel = Instance.new("TextLabel")
	valueLabel.Name = "ValueLabel"
	valueLabel.Size = UDim2.new(0.3, 0, 1, 0)
	valueLabel.Position = UDim2.new(0.7, 0, 0, 0)
	valueLabel.BackgroundTransparency = 1
	valueLabel.Font = Constants.THEME.FONT_BODY
	valueLabel.TextSize = 15
	valueLabel.TextColor3 = Constants.THEME.COLOR_ACCENT
	valueLabel.TextXAlignment = Enum.TextXAlignment.Right
	valueLabel.Text = string.format("%d%%", math.round(currentValue * 100))
	valueLabel.Parent = headerRow

	-- Interactive Track Container
	local trackTouchArea = Instance.new("TextButton")
	trackTouchArea.Name = "TrackTouchArea"
	trackTouchArea.Size = UDim2.new(1, 0, 0, 36)
	trackTouchArea.Position = UDim2.new(0, 0, 0, 28)
	trackTouchArea.BackgroundTransparency = 1
	trackTouchArea.Text = ""
	trackTouchArea.Parent = container

	-- Visual Track Bar
	local trackBar = Instance.new("Frame")
	trackBar.Name = "TrackBar"
	trackBar.Size = UDim2.new(1, 0, 0, 8)
	trackBar.Position = UDim2.new(0, 0, 0.5, -4)
	trackBar.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BORDER
	trackBar.BorderSizePixel = 0
	trackBar.Parent = trackTouchArea
	Theme.CreateCorner(trackBar, UDim.new(1, 0))

	-- Filled Progress Bar
	local fillBar = Instance.new("Frame")
	fillBar.Name = "FillBar"
	fillBar.Size = UDim2.new(currentValue, 0, 1, 0)
	fillBar.BackgroundColor3 = Constants.THEME.COLOR_ACCENT
	fillBar.BorderSizePixel = 0
	fillBar.Parent = trackBar
	Theme.CreateCorner(fillBar, UDim.new(1, 0))

	-- Draggable Thumb / Handle (Large touch target)
	local thumb = Instance.new("Frame")
	thumb.Name = "Thumb"
	thumb.Size = UDim2.new(0, 20, 0, 20)
	thumb.AnchorPoint = Vector2.new(0.5, 0.5)
	thumb.Position = UDim2.new(currentValue, 0, 0.5, 0)
	thumb.BackgroundColor3 = Constants.THEME.COLOR_ACCENT
	thumb.BorderSizePixel = 0
	thumb.Parent = trackTouchArea
	Theme.CreateCorner(thumb, UDim.new(1, 0))
	Theme.CreateStroke(thumb, Constants.THEME.COLOR_PANEL_BG, 2)

	-- Updates UI visuals from a fraction [0, 1]
	local function updateValue(fraction: number, notifyLive: boolean)
		currentValue = math.clamp(fraction, 0, 1)
		fillBar.Size = UDim2.new(currentValue, 0, 1, 0)
		thumb.Position = UDim2.new(currentValue, 0, 0.5, 0)
		valueLabel.Text = string.format("%d%%", math.round(currentValue * 100))
		if notifyLive then
			config.OnChanged(currentValue)
		end
	end

	-- Calculates value from screen X coordinate
	local function updateFromInputX(screenX: number, notifyLive: boolean)
		local trackAbsPos = trackBar.AbsolutePosition.X
		local trackAbsWidth = trackBar.AbsoluteSize.X
		if trackAbsWidth > 0 then
			local fraction = (screenX - trackAbsPos) / trackAbsWidth
			updateValue(fraction, notifyLive)
		end
	end

	-- Start Dragging on Touch / Mouse Click
	trackTouchArea.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			isDragging = true
			activeInputObject = input
			Theme.Tween(thumb, { Size = UDim2.new(0, 24, 0, 24) }, 0.1)
			updateFromInputX(input.Position.X, true)
		end
	end)

	-- Continuous Dragging
	UserInputService.InputChanged:Connect(function(input: InputObject)
		if isDragging and (input == activeInputObject or input.UserInputType == Enum.UserInputType.MouseMovement) then
			updateFromInputX(input.Position.X, true)
		end
	end)

	-- End Dragging & Save
	local function finishDragging(input: InputObject)
		if isDragging and (activeInputObject == nil or input == activeInputObject or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			isDragging = false
			activeInputObject = nil
			Theme.Tween(thumb, { Size = UDim2.new(0, 20, 0, 20) }, 0.1)
			config.OnReleased(currentValue)
		end
	end

	UserInputService.InputEnded:Connect(finishDragging)

	return container
end

return table.freeze(Slider)

