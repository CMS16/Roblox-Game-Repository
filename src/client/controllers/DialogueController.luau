--!strict
--[[
	DialogueController.luau
	Client-side controller managing the line-by-line dialogue UI box and choice presentation.
	Listens to server events, presents dialogue lines, and transmits chosen options.
--]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared:WaitForChild("Constants"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local DialogueController = {}
DialogueController.__index = DialogueController

local dialogueGui: ScreenGui? = nil
local dialogBox: Frame? = nil
local speakerLabel: TextLabel? = nil
local contentLabel: TextLabel? = nil
local advanceLabel: TextLabel? = nil
local advanceButton: TextButton? = nil
local choicesContainer: Frame? = nil

local activeLines: { { speaker: string, text: string } } = {}
local activeChoices: { { id: string, text: string } }? = nil
local currentLineIndex = 1
local isDialogueActive = false
local isWaitingForChoice = false

-- Remotes
local submitChoiceEvent: RemoteEvent? = nil
local dialogueFinishedEvent: RemoteEvent? = nil

--[[
	Constructs the line-by-line dialogue box and choices container inside PlayerGui.
--]]
local function buildUI(): ScreenGui
	local existing = playerGui:FindFirstChild("DialogueGui")
	if existing then existing:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "DialogueGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 30
	gui.IgnoreGuiInset = false
	gui.Enabled = true
	gui.Parent = playerGui

	-- Dialogue Main Box
	local box = Instance.new("Frame")
	box.Name = "DialogueBox"
	box.AnchorPoint = Vector2.new(0.5, 1)
	box.Position = UDim2.new(0.5, 0, 1, -24)
	box.Size = UDim2.new(0.85, 0, 0, 140)
	box.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG
	box.BackgroundTransparency = 0.15
	box.BorderSizePixel = 0
	box.Visible = false
	box.Parent = gui

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MaxWidth = 720
	sizeConstraint.Parent = box

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = box

	local stroke = Instance.new("UIStroke")
	stroke.Color = Constants.THEME.COLOR_PANEL_BORDER
	stroke.Thickness = 1.5
	stroke.Parent = box

	-- Invisible full-box click capture button
	local clickBtn = Instance.new("TextButton")
	clickBtn.Name = "AdvanceButton"
	clickBtn.Size = UDim2.fromScale(1, 1)
	clickBtn.BackgroundTransparency = 1
	clickBtn.Text = ""
	clickBtn.ZIndex = 5
	clickBtn.Parent = box
	advanceButton = clickBtn

	-- Left Decorative Stencil Bar
	local stencilBar = Instance.new("Frame")
	stencilBar.Name = "StencilBar"
	stencilBar.Size = UDim2.new(0, 4, 1, 0)
	stencilBar.BackgroundColor3 = Constants.THEME.COLOR_ACCENT
	stencilBar.BorderSizePixel = 0
	stencilBar.Parent = box

	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 4)
	barCorner.Parent = stencilBar

	-- Speaker Name Tag
	local speaker = Instance.new("TextLabel")
	speaker.Name = "SpeakerTag"
	speaker.Size = UDim2.new(1, -36, 0, 20)
	speaker.Position = UDim2.new(0, 18, 0, 12)
	speaker.BackgroundTransparency = 1
	speaker.Font = Constants.THEME.FONT_TITLE
	speaker.TextSize = 15
	speaker.TextColor3 = Constants.THEME.COLOR_ACCENT
	speaker.TextXAlignment = Enum.TextXAlignment.Left
	speaker.Text = ""
	speaker.ZIndex = 6
	speaker.Parent = box
	speakerLabel = speaker

	-- Line Content
	local content = Instance.new("TextLabel")
	content.Name = "ContentText"
	content.Size = UDim2.new(1, -36, 0, 64)
	content.Position = UDim2.new(0, 18, 0, 36)
	content.BackgroundTransparency = 1
	content.Font = Constants.THEME.FONT_BODY
	content.TextSize = 15
	content.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	content.TextXAlignment = Enum.TextXAlignment.Left
	content.TextYAlignment = Enum.TextYAlignment.Top
	content.TextWrapped = true
	content.Text = ""
	content.ZIndex = 6
	content.Parent = box
	contentLabel = content

	-- Advance Indicator
	local advance = Instance.new("TextLabel")
	advance.Name = "AdvanceIndicator"
	advance.Size = UDim2.new(0, 200, 0, 20)
	advance.Position = UDim2.new(1, -214, 1, -26)
	advance.BackgroundTransparency = 1
	advance.Font = Constants.THEME.FONT_BODY
	advance.TextSize = 12
	advance.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
	advance.TextXAlignment = Enum.TextXAlignment.Right
	advance.Text = "[CLICK TO CONTINUE >]"
	advance.ZIndex = 6
	advance.Parent = box
	advanceLabel = advance

	-- Choices Container Frame (Appears above the dialog box when decision choices exist)
	local choicesFrame = Instance.new("Frame")
	choicesFrame.Name = "ChoicesContainer"
	choicesFrame.AnchorPoint = Vector2.new(0.5, 1)
	choicesFrame.Position = UDim2.new(0.5, 0, 1, -172)
	choicesFrame.Size = UDim2.new(0.85, 0, 0, 100)
	choicesFrame.BackgroundTransparency = 1
	choicesFrame.Visible = false
	choicesFrame.ZIndex = 10
	choicesFrame.Parent = gui

	local choicesConstraint = Instance.new("UISizeConstraint")
	choicesConstraint.MaxWidth = 720
	choicesConstraint.Parent = choicesFrame

	local choicesLayout = Instance.new("UIListLayout")
	choicesLayout.SortOrder = Enum.SortOrder.LayoutOrder
	choicesLayout.Padding = UDim.new(0, 8)
	choicesLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	choicesLayout.Parent = choicesFrame

	choicesContainer = choicesFrame
	dialogBox = box
	dialogueGui = gui

	-- Handle clicking to advance line
	clickBtn.Activated:Connect(function()
		if not isDialogueActive or isWaitingForChoice then return end
		DialogueController:AdvanceLine()
	end)

	return gui
end

function DialogueController:Init()
	print("[DialogueController] Initializing Dialogue UI...")
	buildUI()

	task.spawn(function()
		local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 15)
		if not remotesFolder then return end

		local startEvent = remotesFolder:WaitForChild("StartDialogue", 15) :: RemoteEvent?
		submitChoiceEvent = remotesFolder:WaitForChild("SubmitDialogueChoice", 15) :: RemoteEvent?
		dialogueFinishedEvent = remotesFolder:WaitForChild("DialogueFinished", 15) :: RemoteEvent?

		if startEvent and startEvent:IsA("RemoteEvent") then
			startEvent.OnClientEvent:Connect(function(payload: any)
				if typeof(payload) == "table" and payload.lines then
					self:StartDialogue(payload.lines, payload.choices)
				end
			end)
			print("[DialogueController] Connected to StartDialogue remote.")
		end
	end)
end

function DialogueController:Start()
	print("[DialogueController] Started.")
end

--[[
	Displays a new dialogue sequence.
--]]
function DialogueController:StartDialogue(lines: { { speaker: string, text: string } }, choices: { { id: string, text: string } }?)
	if #lines == 0 then return end

	print(string.format("[DialogueController] Dialogue started: %d lines, %d choices.",
		#lines, choices and #choices or 0))

	activeLines = lines
	activeChoices = choices
	currentLineIndex = 1
	isDialogueActive = true
	isWaitingForChoice = false

	if choicesContainer then
		choicesContainer.Visible = false
		for _, child in ipairs(choicesContainer:GetChildren()) do
			if child:IsA("GuiObject") and not child:IsA("UIListLayout") and not child:IsA("UISizeConstraint") then
				child:Destroy()
			end
		end
	end

	if dialogBox then
		dialogBox.Visible = true
	end

	self:DisplayCurrentLine()
end

--[[
	Renders the active line inside the dialogue box.
--]]
function DialogueController:DisplayCurrentLine()
	local line = activeLines[currentLineIndex]
	if not line or not speakerLabel or not contentLabel or not advanceLabel then return end

	speakerLabel.Text = line.speaker
	contentLabel.Text = line.text

	local isLastLine = (currentLineIndex == #activeLines)
	if isLastLine and activeChoices and #activeChoices > 0 then
		advanceLabel.Text = "[SELECT AN OPTION ABOVE]"
		self:PresentChoices()
	elseif isLastLine then
		advanceLabel.Text = "[CLICK TO FINISH >]"
	else
		advanceLabel.Text = "[CLICK TO CONTINUE >]"
	end
end

--[[
	Advances to the next line or concludes dialogue sequence.
--]]
function DialogueController:AdvanceLine()
	if currentLineIndex < #activeLines then
		currentLineIndex += 1
		self:DisplayCurrentLine()
	else
		-- Dialogue finished with no choices pending
		self:FinishDialogue()
	end
end

--[[
	Constructs interactive choice buttons when dialogue reaches the decision branch.
--]]
function DialogueController:PresentChoices()
	if not activeChoices or not choicesContainer then return end
	isWaitingForChoice = true

	for _, child in ipairs(choicesContainer:GetChildren()) do
		if child:IsA("GuiObject") and not child:IsA("UIListLayout") and not child:IsA("UISizeConstraint") then
			child:Destroy()
		end
	end

	for idx, choice in ipairs(activeChoices) do
		local btn = Instance.new("TextButton")
		btn.Name = string.format("Choice_%s", choice.id)
		btn.LayoutOrder = idx
		btn.Size = UDim2.new(1, 0, 0, 40)
		btn.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG
		btn.BackgroundTransparency = 0.15
		btn.Font = Constants.THEME.FONT_TITLE
		btn.TextSize = 15
		btn.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
		btn.Text = string.format(">  %s", choice.text)
		btn.TextXAlignment = Enum.TextXAlignment.Left
		btn.AutoButtonColor = false
		btn.ZIndex = 12
		btn.Parent = choicesContainer

		local btnPad = Instance.new("UIPadding")
		btnPad.PaddingLeft = UDim.new(0, 16)
		btnPad.Parent = btn

		local btnCorner = Instance.new("UICorner")
		btnCorner.CornerRadius = UDim.new(0, 4)
		btnCorner.Parent = btn

		local btnStroke = Instance.new("UIStroke")
		btnStroke.Color = Constants.THEME.COLOR_PANEL_BORDER
		btnStroke.Thickness = 1
		btnStroke.Parent = btn

		-- Hover effects
		btn.MouseEnter:Connect(function()
			TweenService:Create(btn, TweenInfo.new(0.12), {
				BackgroundColor3 = Constants.THEME.COLOR_ACCENT_DARK,
				TextColor3 = Constants.THEME.COLOR_ACCENT_HOVER,
			}):Play()
			btnStroke.Color = Constants.THEME.COLOR_ACCENT
		end)

		btn.MouseLeave:Connect(function()
			TweenService:Create(btn, TweenInfo.new(0.12), {
				BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG,
				TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY,
			}):Play()
			btnStroke.Color = Constants.THEME.COLOR_PANEL_BORDER
		end)

		-- Choice selection
		btn.Activated:Connect(function()
			print(string.format("[DialogueController] Choice made: '%s' ('%s').", choice.id, choice.text))
			if submitChoiceEvent then
				submitChoiceEvent:FireServer(choice.id)
			end
			self:FinishDialogue(false)
		end)
	end

	choicesContainer.Visible = true
end

--[[
	Hides the dialogue UI and optionally notifies the server that dialogue has concluded.
	If notifyServer is false (such as when submitting a choice), skips the redundant DialogueFinished remote.
--]]
function DialogueController:FinishDialogue(notifyServer: boolean?)
	isDialogueActive = false
	isWaitingForChoice = false

	if dialogBox then
		dialogBox.Visible = false
	end
	if choicesContainer then
		choicesContainer.Visible = false
	end

	if notifyServer ~= false and dialogueFinishedEvent then
		dialogueFinishedEvent:FireServer()
	end
	print("[DialogueController] Dialogue sequence closed.")
end

return DialogueController
