--!strict
--[[
	Constants.luau
	Global game-wide constants, configuration values, and enumeration tables.
--]]

local Constants = {}

-- Game Metadata
Constants.GAME_TITLE = "SCP: REDACTED" -- To be customized (see docs/DECISIONS.md)
Constants.VERSION = "0.1.0-phase1"

-- Chapter Status Flags
Constants.CHAPTER_STATUS = {
	LOCKED = "LOCKED",
	UNLOCKED = "UNLOCKED",
	COMPLETED = "COMPLETED",
}

-- Choice & Progress Keys
Constants.DATA_STORE_KEY = "SCP_SaveData_v1"
Constants.DEFAULT_AUTOSAVE_INTERVAL = 120 -- seconds

-- Audio Settings
Constants.DEFAULT_SETTINGS = {
	MasterVolume = 1.0,
	MusicVolume = 0.8,
	SfxVolume = 1.0,
}

-- Collision Groups & Tags
Constants.TAGS = {
	INTERACTABLE = "Interactable",
	ENEMY = "SCP_Entity",
	CHECKPOINT = "Checkpoint",
}

-- UI Configuration
Constants.UI = {
	MENU_TRANSITION_SPEED = 0.4,
	CAROUSEL_CARD_WIDTH = 220,
	CAROUSEL_CARD_HEIGHT = 320,
	LOCKED_CARD_IMAGE = "rbxassetid://0", -- Placeholder for locked chapter thumbnail
}

return table.freeze(Constants)
