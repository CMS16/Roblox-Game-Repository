--!strict
--[[
	OptionsView.luau
	View controller for the Options / Audio configuration panel.
	- Music Volume and SFX Volume sliders with live preview
	- Persists changes to SaveService on release
	- Back button to return to Main Menu
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared", 15) or error("[UI] ReplicatedStorage.Shared not found")
local Constants = require(Shared:WaitForChild("Constants"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local Button = require(script.Parent:WaitForChild("Button"))
local Slider = require(script.Parent:WaitForChild("Slider"))

local OptionsView = {}
OptionsView.__index = OptionsView

export type OptionsViewCallbacks = {
	OnBack: () -> (),
	OnMusicVolumeChanged: (volume: number) -> (),
	OnSfxVolumeChanged: (volume: number) -> (),
	OnSettingsCommitted: (musicVol: number, sfxVol: number) -> (),
}

export type OptionsViewInstance = {
	Frame: Frame,
	Show: (self: OptionsViewInstance) -> (),
	Hide: (self: OptionsViewInstance) -> (),
	Destroy: (self: OptionsViewInstance) -> (),
}

function OptionsView.Create(
	parentGui: ScreenGui,
	initialMusicVolume: number,
	initialSfxVolume: number,
	callbacks: OptionsViewCallbacks
): OptionsViewInstance
	local currentMusicVol = initialMusicVolume
	local currentSfxVol = initialSfxVolume

	-- Root Container Frame (Hidden initially)
	local rootFrame = Instance.new("Frame")
	rootFrame.Name = "OptionsFrame"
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

	-- Centered Settings Card (Responsive across phone, tablet, and desktop)
	local card = Instance.new("Frame")
	card.Name = "OptionsCard"
	card.Size = UDim2.new(0.85, 0, 0.82, 0)
	card.Position = UDim2.new(0.5, 0, 0.5, 0)
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG
	card.Parent = rootFrame

	local cardConstraint = Instance.new("UISizeConstraint")
	cardConstraint.MinSize = Vector2.new(280, 240)
	cardConstraint.MaxSize = Vector2.new(460, 310)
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
	preheader.Text = "SYSTEM CONFIGURATION // AUDIO"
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
	title.Text = "OPTIONS"
	title.Parent = headerContainer

	-- Sliders Container
	local slidersContainer = Instance.new("Frame")
	slidersContainer.Name = "SlidersContainer"
	slidersContainer.Size = UDim2.new(1, 0, 0, 140)
	slidersContainer.Position = UDim2.new(0, 0, 0, 64)
	slidersContainer.BackgroundTransparency = 1
	slidersContainer.Parent = card

	local slidersLayout = Instance.new("UIListLayout")
	slidersLayout.Padding = UDim.new(0, 10)
	slidersLayout.Parent = slidersContainer

	-- 1. Music Volume Slider
	local musicSlider = Slider.Create({
		Title = "MUSIC VOLUME",
		InitialValue = currentMusicVol,
		OnChanged = function(newVol: number)
			currentMusicVol = newVol
			callbacks.OnMusicVolumeChanged(newVol)
		end,
		OnReleased = function(newVol: number)
			currentMusicVol = newVol
			callbacks.OnSettingsCommitted(currentMusicVol, currentSfxVol)
		end,
	})
	musicSlider.Parent = slidersContainer

	-- 2. SFX Volume Slider
	local sfxSlider = Slider.Create({
		Title = "SFX VOLUME",
		InitialValue = currentSfxVol,
		OnChanged = function(newVol: number)
			currentSfxVol = newVol
			callbacks.OnSfxVolumeChanged(newVol)
		end,
		OnReleased = function(newVol: number)
			currentSfxVol = newVol
			callbacks.OnSettingsCommitted(currentMusicVol, currentSfxVol)
		end,
	})
	sfxSlider.Parent = slidersContainer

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

	local selfObj = {} :: OptionsViewInstance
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

return table.freeze(OptionsView)

