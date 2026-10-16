--!strict
--[[
	CreditsView.luau
	View controller for the Credits & Licensing modal.
	- Mandatory CC BY-SA 3.0 SCP Foundation Attribution
	- Customizable credit lines for developers, builders, audio, and playtesters
	- Back button to return to Main Menu
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared", 15) or error("[UI] ReplicatedStorage.Shared not found")
local Constants = require(Shared:WaitForChild("Constants"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local Button = require(script.Parent:WaitForChild("Button"))

local CreditsView = {}
CreditsView.__index = CreditsView

export type CreditsViewCallbacks = {
	OnBack: () -> (),
}

export type CreditsViewInstance = {
	Frame: Frame,
	Show: (self: CreditsViewInstance) -> (),
	Hide: (self: CreditsViewInstance) -> (),
	Destroy: (self: CreditsViewInstance) -> (),
}

function CreditsView.Create(parentGui: ScreenGui, callbacks: CreditsViewCallbacks): CreditsViewInstance
	-- Root Container Frame (Hidden initially)
	local rootFrame = Instance.new("Frame")
	rootFrame.Name = "CreditsFrame"
	rootFrame.Size = UDim2.new(1, 0, 1, 0)
	rootFrame.BackgroundTransparency = 1
	rootFrame.Visible = false
	rootFrame.ZIndex = 20
	rootFrame.Parent = parentGui

	-- Dimmed background overlay
	local overlay = Instance.new("Frame")
	overlay.Name = "Overlay"
	overlay.Size = UDim2.new(1, 0, 1, 0)
	overlay.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	overlay.BackgroundTransparency = 0.5
	overlay.Parent = rootFrame

	-- Centered Credits Card (Responsive across phone, tablet, and desktop)
	local card = Instance.new("Frame")
	card.Name = "CreditsCard"
	card.Size = UDim2.new(0.88, 0, 0.88, 0)
	card.Position = UDim2.new(0.5, 0, 0.5, 0)
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG
	card.Parent = rootFrame

	local cardConstraint = Instance.new("UISizeConstraint")
	cardConstraint.MinSize = Vector2.new(300, 260)
	cardConstraint.MaxSize = Vector2.new(540, 460)
	cardConstraint.Parent = card

	Theme.CreateCorner(card, UDim.new(0, 6))
	Theme.CreateStroke(card, Constants.THEME.COLOR_PANEL_BORDER, 1)
	Theme.CreatePadding(card, 20, 20, 28, 28)

	-- Header: Preheader & Title
	local headerContainer = Instance.new("Frame")
	headerContainer.Name = "Header"
	headerContainer.Size = UDim2.new(1, 0, 0, 52)
	headerContainer.BackgroundTransparency = 1
	headerContainer.Parent = card

	local preheader = Instance.new("TextLabel")
	preheader.Name = "Preheader"
	preheader.Size = UDim2.new(1, 0, 0, 18)
	preheader.BackgroundTransparency = 1
	preheader.Font = Constants.THEME.FONT_PREHEADER
	preheader.TextSize = 13
	preheader.TextColor3 = Constants.THEME.COLOR_ACCENT
	preheader.TextXAlignment = Enum.TextXAlignment.Left
	preheader.Text = "ARCHIVAL RECORDS // ATTRIBUTIONS"
	preheader.Parent = headerContainer

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, 0, 0, 32)
	title.Position = UDim2.new(0, 0, 0, 18)
	title.BackgroundTransparency = 1
	title.Font = Constants.THEME.FONT_TITLE
	title.TextSize = 30
	title.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "CREDITS"
	title.Parent = headerContainer

	-- Scrolling Content Area
	local scrollArea = Instance.new("ScrollingFrame")
	scrollArea.Name = "ScrollArea"
	scrollArea.Size = UDim2.new(1, 0, 1, -104)
	scrollArea.Position = UDim2.new(0, 0, 0, 56)
	scrollArea.BackgroundTransparency = 1
	scrollArea.BorderSizePixel = 0
	scrollArea.ScrollBarThickness = 4
	scrollArea.ScrollBarImageColor3 = Constants.THEME.COLOR_ACCENT
	scrollArea.CanvasSize = UDim2.new(0, 0, 0, 480)
	scrollArea.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scrollArea.Parent = card

	local scrollLayout = Instance.new("UIListLayout")
	scrollLayout.Padding = UDim.new(0, 16)
	scrollLayout.Parent = scrollArea

	local function addSection(titleText: string, lines: { string }, isAccent: boolean?)
		local section = Instance.new("Frame")
		section.Name = titleText .. "Section"
		section.Size = UDim2.new(1, -12, 0, 0)
		section.AutomaticSize = Enum.AutomaticSize.Y
		section.BackgroundTransparency = 1
		section.Parent = scrollArea

		local sectionLayout = Instance.new("UIListLayout")
		sectionLayout.Padding = UDim.new(0, 4)
		sectionLayout.Parent = section

		local secHeader = Instance.new("TextLabel")
		secHeader.Size = UDim2.new(1, 0, 0, 22)
		secHeader.BackgroundTransparency = 1
		secHeader.Font = Constants.THEME.FONT_BUTTON
		secHeader.TextSize = 16
		secHeader.TextColor3 = isAccent and Constants.THEME.COLOR_ACCENT or Constants.THEME.COLOR_TEXT_PRIMARY
		secHeader.TextXAlignment = Enum.TextXAlignment.Left
		secHeader.Text = titleText
		secHeader.Parent = section

		for _, line in ipairs(lines) do
			local bodyLine = Instance.new("TextLabel")
			bodyLine.Size = UDim2.new(1, 0, 0, 18)
			bodyLine.AutomaticSize = Enum.AutomaticSize.Y
			bodyLine.BackgroundTransparency = 1
			bodyLine.Font = Constants.THEME.FONT_BODY
			bodyLine.TextSize = 13
			bodyLine.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
			bodyLine.TextXAlignment = Enum.TextXAlignment.Left
			bodyLine.TextWrapped = true
			bodyLine.Text = line
			bodyLine.Parent = section
		end
	end

	-- 1. SCP License Attribution (Mandatory for CC BY-SA 3.0)
	addSection("SCP FOUNDATION ATTRIBUTION & LICENSING", {
		"SCP Foundation content is licensed under CC BY-SA 3.0.",
		"Credit to the SCP Wiki and its authors (http://scp-wiki.wikidot.com).",
		"Content in this game derived from the SCP Wiki is shared under the same license.",
	}, true)

	-- 2. Project Leadership Placeholder
	addSection("PROJECT DEVELOPMENT", {
		"Project Lead: [Fill In Name]",
		"Systems & Programming: [Fill In Name]",
		"Narrative Design: [Fill In Name]",
	})

	-- 3. Art & Audio Placeholder
	addSection("ART & SOUND DESIGN", {
		"Environment & 3D Art: [Fill In Name]",
		"Music Composition: [Fill In Name / Asset Creator]",
		"Sound Effects: [Fill In Name]",
	})

	-- 4. Community & Playtesters
	addSection("SPECIAL THANKS", {
		"Special thanks to the playtesters, supporters, and the SCP community.",
	})

	-- Footer Row with Back Button
	local footerRow = Instance.new("Frame")
	footerRow.Name = "FooterRow"
	footerRow.Size = UDim2.new(1, 0, 0, 44)
	footerRow.Position = UDim2.new(0, 0, 1, -44)
	footerRow.BackgroundTransparency = 1
	footerRow.Parent = card

	local backBtn = Button.Create({
		Text = "< BACK",
		Type = "Secondary",
		Size = UDim2.new(0, 130, 0, 44),
		OnClick = callbacks.OnBack,
	})
	backBtn.Parent = footerRow

	local selfObj = {} :: CreditsViewInstance
	selfObj.Frame = rootFrame

	function selfObj:Show()
		rootFrame.Visible = true
		card.Position = UDim2.new(0.5, 0, 0.55, 0)
		card.BackgroundTransparency = 1
		Theme.Tween(card, { Position = UDim2.new(0.5, 0, 0.5, 0), BackgroundTransparency = 0 }, Constants.THEME.TRANSITION_DURATION)
		Theme.Tween(overlay, { BackgroundTransparency = 0.5 }, Constants.THEME.TRANSITION_DURATION)
	end

	function selfObj:Hide()
		Theme.Tween(card, { Position = UDim2.new(0.5, 0, 0.55, 0), BackgroundTransparency = 1 }, Constants.THEME.TRANSITION_DURATION)
		Theme.Tween(overlay, { BackgroundTransparency = 1 }, Constants.THEME.TRANSITION_DURATION).Completed:Connect(function()
			rootFrame.Visible = false
		end)
	end

	function selfObj:Destroy()
		rootFrame:Destroy()
	end

	return selfObj
end

return table.freeze(CreditsView)

