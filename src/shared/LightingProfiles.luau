--!strict
--[[
	LightingProfiles.luau
	Centralized lighting configurations and application logic for chapters and menu.
	Applies Lighting service properties and manages chapter-specific visual effects
	(Atmosphere, ColorCorrection, Bloom, SunRays) with CollectionService tagging
	for clean teardown.
--]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))

export type LightingProfile = Types.LightingProfile

local EFFECT_TAG = "ChapterLightingEffect"
local EFFECT_ATTRIBUTE = "IsChapterLightingEffect"

local LightingProfiles = {}

local profiles: { [string]: LightingProfile } = {
	["Menu"] = {
		ClockTime = 14.0,
		Brightness = 2.0,
		ExposureCompensation = 0.0,
		Ambient = Color3.fromRGB(0, 0, 0),
		OutdoorAmbient = Color3.fromRGB(127, 127, 127),
		ColorShift_Top = Color3.fromRGB(0, 0, 0),
		EnvironmentDiffuseScale = 0.0,
		EnvironmentSpecularScale = 0.0,
		GlobalShadows = true,
		Atmosphere = nil,
		ColorCorrection = nil,
		Bloom = nil,
		SunRays = nil,
	},

	["Dusk"] = {
		ClockTime = 17.4, -- ~5:24 PM, sun low over west ridge, long amber shadows
		Brightness = 1.6,
		-- Task 3: Raised slightly as a first guess to prevent ground from reading nearly black
		ExposureCompensation = 0.3,
		Ambient = Color3.fromRGB(60, 66, 86),
		OutdoorAmbient = Color3.fromRGB(100, 108, 130),
		ColorShift_Top = Color3.fromRGB(255, 170, 110), -- Warm amber sunlight on top faces
		EnvironmentDiffuseScale = 0.5,
		EnvironmentSpecularScale = 0.5,
		GlobalShadows = true,
		Atmosphere = {
			Density = 0.38, -- Thick valley mist
			Offset = 0.22,
			Color = Color3.fromRGB(150, 162, 178), -- Cool slate mist
			Decay = Color3.fromRGB(96, 88, 112), -- Purplish dusk fade into distance
			Glare = 0.15,
			Haze = 1.6,
		},
		ColorCorrection = {
			Saturation = -0.12, -- Muted, slightly desolate forest palette
			Contrast = 0.10, -- Crisp dusk silhouette against mist
			TintColor = Color3.fromRGB(236, 236, 255), -- Faint cool tint
		},
		Bloom = {
			Intensity = 0.35,
			Size = 20.0,
			Threshold = 1.1, -- Only bright lights and direct sun bleed
		},
		SunRays = {
			Intensity = 0.05, -- Subtle crepuscular rays through the mist
			Spread = 0.6,
		},
	},
}

LightingProfiles.Profiles = profiles

--[[
	Returns the profile definition for the given profile name, if registered.
--]]
function LightingProfiles.GetProfile(name: string): LightingProfile?
	return profiles[name]
end

--[[
	Removes all chapter-created lighting effects from Lighting.
	Identifies effects by CollectionService tag or attribute so non-chapter effects remain untouched.
--]]
local function clearChapterEffects()
	for _, child in ipairs(Lighting:GetChildren()) do
		if CollectionService:HasTag(child, EFFECT_TAG) or child:GetAttribute(EFFECT_ATTRIBUTE) == true then
			child:Destroy()
		end
	end
end

LightingProfiles.ClearChapterEffects = clearChapterEffects

--[[
	Applies a named lighting profile to game.Lighting.
	Creates Atmosphere, ColorCorrection, Bloom, and SunRays as needed and tags them for cleanup.
--]]
function LightingProfiles.ApplyProfile(name: string): boolean
	local profile = profiles[name]
	if not profile then
		warn(string.format("[LightingProfiles] Profile '%s' not found. Available profiles: Menu, Dusk", name))
		return false
	end

	-- Teardown any existing chapter effects before applying new ones
	clearChapterEffects()

	-- Apply core Lighting properties
	Lighting.ClockTime = profile.ClockTime
	Lighting.Brightness = profile.Brightness
	Lighting.ExposureCompensation = profile.ExposureCompensation
	Lighting.Ambient = profile.Ambient
	Lighting.OutdoorAmbient = profile.OutdoorAmbient
	Lighting.ColorShift_Top = profile.ColorShift_Top
	Lighting.EnvironmentDiffuseScale = profile.EnvironmentDiffuseScale
	Lighting.EnvironmentSpecularScale = profile.EnvironmentSpecularScale
	Lighting.GlobalShadows = profile.GlobalShadows

	-- Instantiate child effects if defined in profile
	if profile.Atmosphere then
		local atmo = Instance.new("Atmosphere")
		atmo.Name = "ChapterAtmosphere"
		atmo.Density = profile.Atmosphere.Density
		atmo.Offset = profile.Atmosphere.Offset
		atmo.Color = profile.Atmosphere.Color
		atmo.Decay = profile.Atmosphere.Decay
		atmo.Glare = profile.Atmosphere.Glare
		atmo.Haze = profile.Atmosphere.Haze
		CollectionService:AddTag(atmo, EFFECT_TAG)
		atmo:SetAttribute(EFFECT_ATTRIBUTE, true)
		atmo.Parent = Lighting
	end

	if profile.ColorCorrection then
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "ChapterColorCorrection"
		cc.Saturation = profile.ColorCorrection.Saturation
		cc.Contrast = profile.ColorCorrection.Contrast
		cc.TintColor = profile.ColorCorrection.TintColor
		CollectionService:AddTag(cc, EFFECT_TAG)
		cc:SetAttribute(EFFECT_ATTRIBUTE, true)
		cc.Parent = Lighting
	end

	if profile.Bloom then
		local bloom = Instance.new("BloomEffect")
		bloom.Name = "ChapterBloom"
		bloom.Intensity = profile.Bloom.Intensity
		bloom.Size = profile.Bloom.Size
		bloom.Threshold = profile.Bloom.Threshold
		CollectionService:AddTag(bloom, EFFECT_TAG)
		bloom:SetAttribute(EFFECT_ATTRIBUTE, true)
		bloom.Parent = Lighting
	end

	if profile.SunRays then
		local rays = Instance.new("SunRaysEffect")
		rays.Name = "ChapterSunRays"
		rays.Intensity = profile.SunRays.Intensity
		rays.Spread = profile.SunRays.Spread
		CollectionService:AddTag(rays, EFFECT_TAG)
		rays:SetAttribute(EFFECT_ATTRIBUTE, true)
		rays.Parent = Lighting
	end

	print(string.format("[LightingProfiles] Applied lighting profile '%s'.", name))
	return true
end

--[[
	Public Apply alias (supports Studio Command Bar preview):
		require(game.ReplicatedStorage.Shared.LightingProfiles).Apply("Dusk")
	To restore default Menu lighting afterwards, run:
		require(game.ReplicatedStorage.Shared.LightingProfiles).Apply("Menu")
--]]
LightingProfiles.Apply = LightingProfiles.ApplyProfile

--[[
	Restores the default Menu lighting profile and destroys any chapter lighting effects.
--]]
function LightingProfiles.RestoreMenuProfile()
	LightingProfiles.ApplyProfile("Menu")
end

return LightingProfiles

