--!strict
--[[
	Types.luau
	Centralized Luau type definitions for the game.
	Maintains strong typing across client and server systems.
--]]

export type ChapterStatus = "LOCKED" | "UNLOCKED" | "COMPLETED"

-- Chapter metadata exposed to client (MUST NEVER contain story twist spoilers)
export type ChapterInfo = {
	id: number,
	title: string,
	subtitle: string?,
	description: string,
	thumbnailId: string,
	unlockedByDefault: boolean,
	estimatedDurationMinutes: number,
	nextChapterId: number?, -- Required by Phase 5: decides what unlocks next (never assume id + 1)
	mapName: string?, -- Optional: name of pre-built map in ServerStorage.ChapterMaps (defaults to "Chapter_" .. id)
	lightingProfile: string?, -- Optional: Lighting profile name (e.g. "Dusk", "Menu")
}

-- Player persistent save data structure (Phase 4 - UNTOUCHED)
export type PlayerSaveData = {
	version: number,
	unlockedChapters: { number },
	completedChapters: { number },
	choiceFlags: { [string]: any },
	settings: {
		MasterVolume: number,
		MusicVolume: number,
		SfxVolume: number,
	}?,
	lastPlayedTimestamp: number?,
}

-- Choice prompt & Dialogue system types (Phase 5)
export type DialogueChoice = {
	id: string,
	text: string,
	flagKey: string?,
	flagValue: any?,
	nextDialogueId: string?,
}

export type DialogueLine = {
	speaker: string,
	text: string,
}

export type DialogueDefinition = {
	id: string,
	lines: { DialogueLine },
	choices: { DialogueChoice }?,
}

-- Objective system types (Phase 5: GoTo, Interact, Wait)
export type ObjectiveType = "GoTo" | "Interact" | "Wait"

export type ObjectiveMarkerStyle = "beacon" | "none"
export type ObjectiveMarkerKind = "GoTo" | "Interact" | "End"

export type ObjectiveMarkerData = {
	kind: ObjectiveMarkerKind,
	position: Vector3,
	size: Vector3,
	label: string,
	style: ObjectiveMarkerStyle,
}

export type ObjectiveDefinition = {
	id: string,
	description: string,
	objectiveType: ObjectiveType,
	targetPartName: string?,    -- Part name in workspace/map for GoTo region
	promptPartName: string?,    -- Part name with ProximityPrompt for Interact
	durationSeconds: number?,   -- Wait duration in seconds
	checkpointId: string?,      -- Checkpoint registered upon starting/completing this objective
	dialogueId: string?,        -- Dialogue triggered on interaction/completion
	isEndTrigger: boolean?,     -- True if this objective completion ends the chapter
	markerStyle: ObjectiveMarkerStyle?, -- Guidance style: "beacon" (default) or "none"
	markerLabel: string?,       -- Custom label (defaults: GoTo="OBJECTIVE", Interact="INTERACT", End="EXTRACTION")
}

-- Checkpoint definition
export type CheckpointDefinition = {
	id: string,
	partName: string, -- Part in map model representing spawn location
}

-- Chapter configuration container
export type ChapterConfig = {
	chapterId: number,
	mapName: string?, -- Optional: name of pre-built map in ServerStorage.ChapterMaps (defaults to "Chapter_" .. chapterId)
	lightingProfile: string?, -- Optional: Lighting profile name (e.g. "Dusk", "Menu")
	objectives: { ObjectiveDefinition },
	dialogues: { [string]: DialogueDefinition },
	checkpoints: { [string]: CheckpointDefinition },
	defaultSpawnPartName: string,
}

-- Lighting profile property and effect types
export type LightingAtmosphereProps = {
	Density: number,
	Offset: number,
	Color: Color3,
	Decay: Color3,
	Glare: number,
	Haze: number,
}

export type LightingColorCorrectionProps = {
	Saturation: number,
	Contrast: number,
	TintColor: Color3,
}

export type LightingBloomProps = {
	Intensity: number,
	Size: number,
	Threshold: number,
}

export type LightingSunRaysProps = {
	Intensity: number,
	Spread: number,
}

export type LightingSkyProps = {
	CelestialBodiesShown: boolean,
	StarCount: number,
	MoonAngularSize: number?,
	SunAngularSize: number?,
}

export type LightingDepthOfFieldProps = {
	FarIntensity: number,
	FocusDistance: number,
	InFocusRadius: number,
	NearIntensity: number,
}

export type LightingProfile = {
	ClockTime: number,
	Brightness: number,
	ExposureCompensation: number,
	Ambient: Color3,
	OutdoorAmbient: Color3,
	ColorShift_Top: Color3,
	EnvironmentDiffuseScale: number,
	EnvironmentSpecularScale: number,
	GlobalShadows: boolean,
	ShadowSoftness: number?,
	Atmosphere: LightingAtmosphereProps?,
	ColorCorrection: LightingColorCorrectionProps?,
	Bloom: LightingBloomProps?,
	SunRays: LightingSunRaysProps?,
	Sky: LightingSkyProps?,
	DepthOfField: LightingDepthOfFieldProps?,
}

-- Service / Controller lifecycle contracts
export type Service = {
	Init: (self: Service) -> (),
	Start: (self: Service) -> (),
}

export type Controller = {
	Init: (self: Controller) -> (),
	Start: (self: Controller) -> (),
}

return {}

