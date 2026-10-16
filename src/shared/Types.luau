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
}

-- Player persistent save data structure
export type PlayerSaveData = {
	schemaVersion: number,
	unlockedChapters: { [number]: boolean },
	completedChapters: { [number]: boolean },
	choiceFlags: { [string]: any },
	settings: {
		MasterVolume: number,
		MusicVolume: number,
		SfxVolume: number,
	},
	lastPlayedTimestamp: number,
}

-- Choice prompt system types
export type ChoiceOption = {
	id: string,
	text: string,
	flagValue: any,
}

export type ChoicePrompt = {
	promptId: string,
	title: string,
	description: string,
	timeLimitSeconds: number?,
	options: { ChoiceOption },
}

-- Objective system types
export type ObjectiveType = "Location" | "Interact" | "Survive" | "Defeat" | "Custom"

export type Objective = {
	id: string,
	description: string,
	objectiveType: ObjectiveType,
	targetIdentifier: string?,
	durationSeconds: number?,
	completed: boolean,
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

