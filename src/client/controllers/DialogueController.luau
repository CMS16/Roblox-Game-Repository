--!strict
--[[
	DialogueController.luau
	Client-side controller managing the line-by-line dialogue UI box and choice presentation.
	Listens to server events, presents dialogue lines, and transmits chosen options.
--]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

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

local activeDialogueId: string = ""
local activeLines: { any } = {}
local activeChoices: { { id: string, text: string } }? = nil
local currentLineIndex = 1
local isDialogueActive = false
local isWaitingForChoice = false
local isClosing = false
local isInitialized = false
local isStarted = false

-- Player movement freeze tracking
local originalWalkSpeed = 16
local originalJumpPower = 50
local isMovementFrozen = false

-- Remotes
local startDialogueEvent: RemoteEvent? = nil
local submitChoiceEvent: RemoteEvent? = nil
local dialogueFinishedEvent: RemoteEvent? = nil
local dialogueOpenedEvent: RemoteEvent? = nil

--[[
	Freezes player movement and keeps mouse cursor available for UI interaction.
--]]
local function freezePlayer()
	local char = player.Character
	if char then
		local humanoid = char:FindFirstChildOfClass("Humanoid")
		if humanoid and not isMovementFrozen then
			originalWalkSpeed = humanoid.WalkSpeed
			originalJumpPower = humanoid.JumpPower
			humanoid.WalkSpeed = 0
			humanoid.JumpPower = 0
			isMovementFrozen = true
		end
	end
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
end

--[[
	Restores player movement upon dialogue dismissal.
--]]
local function unfreezePlayer()
	isMovementFrozen = false
	local char = player.Character
	if char then
		local humanoid = char:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.WalkSpeed = if originalWalkSpeed > 0 then originalWalkSpeed else 16
			humanoid.JumpPower = if originalJumpPower > 0 then originalJumpPower else 50
		end
	end
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
end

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
	sizeConstraint.MaxSize = Vector2.new(720, math.huge)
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
	choicesConstraint.MaxSize = Vector2.new(720, math.huge)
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

--[[
	Connects remotes reliably at startup.
--]]
local function connectRemotes()
	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 15)
	if not remotesFolder then
		warn("[DialogueController] ReplicatedStorage.Remotes not found within 15s!")
		return
	end

	startDialogueEvent = remotesFolder:WaitForChild("StartDialogue", 15) :: RemoteEvent?
	submitChoiceEvent = remotesFolder:WaitForChild("SubmitDialogueChoice", 15) :: RemoteEvent?
	dialogueFinishedEvent = remotesFolder:WaitForChild("DialogueFinished", 15) :: RemoteEvent?
	dialogueOpenedEvent = remotesFolder:WaitForChild("DialogueOpened", 15) :: RemoteEvent?

	if startDialogueEvent then
		startDialogueEvent.OnClientEvent:Connect(function(payload: any)
			if typeof(payload) == "table" and payload.lines then
				DialogueController:OnStartDialogue(payload)
			else
				warn("[DialogueController] Invalid StartDialogue payload received:", tostring(payload))
			end
		end)
		print("[DialogueController] Hooked StartDialogue remote event listener.")
	else
		warn("[DialogueController] Failed to hook: StartDialogue RemoteEvent not found!")
	end

	if dialogueFinishedEvent then
		dialogueFinishedEvent.OnClientEvent:Connect(function()
			DialogueController:FinishDialogue(false)
		end)
	end
end

function DialogueController:Init()
	print("[DialogueController] Initializing...")
	buildUI()
	connectRemotes()

	local guiReady = (dialogueGui ~= nil and dialogueGui.Parent ~= nil)
	local listenerReady = (startDialogueEvent ~= nil)

	if guiReady and listenerReady then
		isInitialized = true
		print("[DialogueController] Init complete: GUI built, listeners connected")
	else
		warn(string.format("[DialogueController] Init incomplete: guiReady=%s, listenerReady=%s",
			tostring(guiReady), tostring(listenerReady)))
	end
end

function DialogueController:Start()
	-- Client self-check: verify GUI and remotes
	local missing: { string } = {}
	if not dialogueGui or not dialogueGui.Parent then table.insert(missing, "DialogueGui") end
	if not startDialogueEvent then table.insert(missing, "StartDialogue RemoteEvent") end
	if not submitChoiceEvent then table.insert(missing, "SubmitDialogueChoice RemoteEvent") end
	if not dialogueFinishedEvent then table.insert(missing, "DialogueFinished RemoteEvent") end
	if not dialogueOpenedEvent then table.insert(missing, "DialogueOpened RemoteEvent") end

	if #missing > 0 then
		warn(string.format("[DialogueController] WARNING: Missing components at startup: %s", table.concat(missing, ", ")))
		return
	end

	isStarted = true
	print("[DialogueController] Ready, listening for StartDialogue")

	-- Cleanly dismiss active dialogue if character dies or respawns
	local function bindCharacterDeath(char: Model)
		local hum = char:WaitForChild("Humanoid", 5) :: Humanoid?
		if hum then
			hum.Died:Connect(function()
				if isDialogueActive then
					print("[DialogueController] Character died during active dialogue; closing UI cleanly.")
					self:FinishDialogue(false)
				end
			end)
		end
	end

	if player.Character then
		bindCharacterDeath(player.Character)
	end
	player.CharacterAdded:Connect(function(newChar)
		if isDialogueActive then
			print("[DialogueController] Character respawned while dialogue was flagged active; closing UI cleanly.")
			self:FinishDialogue(false)
		end
		bindCharacterDeath(newChar)
	end)
end

--[[
	Handles StartDialogue RemoteEvent from server.
--]]
function DialogueController:OnStartDialogue(payload: { id: string?, lines: { any }, choices: { { id: string, text: string } }? })
	local dialogueId = payload.id or "Unknown"
	local lines = payload.lines
	local choices = payload.choices

	if #lines == 0 then return end

	print(string.format("[DialogueController] StartDialogue received: %s, %d lines, %d choices",
		dialogueId, #lines, choices and #choices or 0))

	-- Confirm receipt back to server immediately
	if dialogueOpenedEvent then
		dialogueOpenedEvent:FireServer(dialogueId)
	end

	activeDialogueId = dialogueId
	activeLines = lines
	activeChoices = choices
	currentLineIndex = 1
	isDialogueActive = true
	isWaitingForChoice = false
	isClosing = false

	-- Freeze player and release mouse
	freezePlayer()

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
	Displays a new dialogue sequence directly (local or test helper).
--]]
function DialogueController:StartDialogue(lines: { any }, choices: { { id: string, text: string } }?, id: string?)
	self:OnStartDialogue({
		id = id or "LocalDialogue",
		lines = lines,
		choices = choices,
	})
end

--[[
	Renders the active line inside the dialogue box.
--]]
function DialogueController:DisplayCurrentLine()
	local line = activeLines[currentLineIndex]
	if not line or not speakerLabel or not contentLabel or not advanceLabel then return end

	local speaker = ""
	local content = ""

	if typeof(line) == "table" then
		speaker = line.speaker or ""
		content = line.text or ""
	elseif typeof(line) == "string" then
		local s, c = string.match(line, "^(%[.-%]):%s*(.*)$")
		if s and c then
			speaker = s
			content = c
		else
			speaker = ""
			content = line
		end
	end

	speakerLabel.Text = speaker
	speakerLabel.Visible = (speaker ~= "")
	contentLabel.Text = content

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
		-- Dialogue finished with no choices pending - notify server to complete objective
		self:FinishDialogue(true)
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
			if not isDialogueActive or isClosing then return end
			print(string.format("[DialogueController] Choice made: '%s' ('%s').", choice.id, choice.text))

			-- Disable all choice buttons to avoid duplicate clicks
			for _, c in ipairs(choicesContainer:GetChildren()) do
				if c:IsA("TextButton") then c.Active = false end
			end

			if submitChoiceEvent then
				submitChoiceEvent:FireServer(choice.id)
			end

			-- Cleanly close UI without race
			self:FinishDialogue(false)
		end)
	end

	choicesContainer.Visible = true
end

--[[
	Hides the dialogue UI, unfreezes the player, and optionally notifies the server.
	Guarded against duplicate closing calls.
--]]
function DialogueController:FinishDialogue(notifyServer: boolean?)
	if not isDialogueActive or isClosing then return end
	isClosing = true
	isDialogueActive = false
	isWaitingForChoice = false

	unfreezePlayer()

	if dialogBox then
		dialogBox.Visible = false
	end
	if choicesContainer then
		choicesContainer.Visible = false
	end

	if notifyServer and dialogueFinishedEvent then
		dialogueFinishedEvent:FireServer()
	end

	isClosing = false
	print("[DialogueController] Dialogue sequence closed.")
end

--[[
	Returns status diagnostics for /testclient ping validation.
--]]
function DialogueController:GetStatus(): { [string]: any }
	return {
		initialized = isInitialized,
		started = isStarted,
		listening = (startDialogueEvent ~= nil),
		guiExists = (dialogueGui ~= nil and dialogueGui.Parent ~= nil),
		guiEnabled = (dialogueGui ~= nil and dialogueGui.Enabled == true),
		boxExists = (dialogBox ~= nil and dialogBox.Parent ~= nil),
		isDialogueActive = isDialogueActive,
	}
end

return DialogueController
