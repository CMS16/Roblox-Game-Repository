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
		Brightness = 1.6, -- Dim dusk illumination per art direction
		ExposureCompensation = 0.1, -- Moody exposure keeping silhouettes distinct
		Ambient = Color3.fromRGB(46, 52, 68), -- Cool shadowed valley ambient
		OutdoorAmbient = Color3.fromRGB(80, 88, 108), -- Diffuse dusk sky ambient
		ColorShift_Top = Color3.fromRGB(255, 170, 110), -- Warm amber sunset rim on top faces
		EnvironmentDiffuseScale = 0.4, -- Soft diffuse environmental lighting
		EnvironmentSpecularScale = 0.4, -- Subtle wet specular reflections
		GlobalShadows = true, -- Crisp conifer and terrain shadows
		ShadowSoftness = 0.2, -- Mildly softened realistic shadow penumbra
		Atmosphere = {
			Density = 0.38, -- Thick valley mist layering in lower ground
			Offset = 0.25, -- Elevated horizon fog line per art palette
			Color = Color3.fromRGB(110, 108, 133), -- #6E6C85 violet-grey fog per art palette
			Decay = Color3.fromRGB(70, 57, 95), -- #46395F deep violet distance haze
			Glare = 0.0, -- No direct camera glare
			Haze = 2.2, -- Heavy atmospheric mist layering
		},
		Sky = {
			CelestialBodiesShown = true, -- Moon and stars visible above mist
			StarCount = 3000, -- Dense starfield at dusk
			MoonAngularSize = 11.0, -- Standard realistic moon disc
			SunAngularSize = 11.0, -- Low sun disc over western mountains
		},
		ColorCorrection = {
			Saturation = -0.2, -- Desaturated cold forest aesthetic per art palette
			Contrast = 0.12, -- Mild contrast separating dark tree silhouettes from violet sky
			TintColor = Color3.fromRGB(236, 236, 255), -- Subtle cool violet tint
		},
		Bloom = {
			Intensity = 0.35, -- Subtle bleed for light sources
			Size = 24.0, -- Broad soft glow
			Threshold = 1.1, -- High threshold so only sodium lamps/sun bleed
		},
		SunRays = {
			Intensity = 0.03, -- Very low crepuscular rays through mist
			Spread = 0.5, -- Tight sunbeams
		},
		DepthOfField = {
			NearIntensity = 0.0, -- Zero near blur; player and foreground stay pin-sharp
			FarIntensity = 0.15, -- Subtle far background atmospheric softness
			FocusDistance = 60.0, -- Clear focus in gameplay range (60 studs)
			InFocusRadius = 45.0, -- Generous depth of field radius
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
	Lighting.LightingStyle = Enum.LightingStyle.Realistic
	if profile.ShadowSoftness ~= nil then
		Lighting.ShadowSoftness = profile.ShadowSoftness
	end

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

	if profile.Sky then
		local sky = Instance.new("Sky")
		sky.Name = "ChapterSky"
		sky.CelestialBodiesShown = profile.Sky.CelestialBodiesShown
		sky.StarCount = profile.Sky.StarCount
		if profile.Sky.MoonAngularSize then
			sky.MoonAngularSize = profile.Sky.MoonAngularSize
		end
		if profile.Sky.SunAngularSize then
			sky.SunAngularSize = profile.Sky.SunAngularSize
		end
		CollectionService:AddTag(sky, EFFECT_TAG)
		sky:SetAttribute(EFFECT_ATTRIBUTE, true)
		sky.Parent = Lighting
	end

	if profile.DepthOfField then
		local dof = Instance.new("DepthOfFieldEffect")
		dof.Name = "ChapterDepthOfField"
		dof.NearIntensity = profile.DepthOfField.NearIntensity
		dof.FarIntensity = profile.DepthOfField.FarIntensity
		dof.FocusDistance = profile.DepthOfField.FocusDistance
		dof.InFocusRadius = profile.DepthOfField.InFocusRadius
		CollectionService:AddTag(dof, EFFECT_TAG)
		dof:SetAttribute(EFFECT_ATTRIBUTE, true)
		dof.Parent = Lighting
	end

	print(string.format("[LightingProfiles] Applied lighting profile '%s'.", name))
	return true
end

--[[
	Studio Command Bar preview helper:
		require(game.ReplicatedStorage.Shared.LightingProfiles).Preview("Dusk")
	(defaults to "Dusk" if no profile name is passed).
--]]
function LightingProfiles.Preview(name: string?): boolean
	local targetName = if name ~= nil and name ~= "" then name else "Dusk"
	print(string.format("[LightingProfiles] Previewing profile '%s' in Studio edit mode...", targetName))
	return LightingProfiles.ApplyProfile(targetName)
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

