--!strict
--[[
	Constants.luau
	Global game-wide constants, configuration values, and enumeration tables.
	Centralizes UI theme, typography, audio IDs, and networking definitions.
--]]

local Constants = {}

-- Game Metadata & Placeholders
Constants.GAME_TITLE = "[GAME TITLE]" -- Replace with final game title
Constants.TAGLINE = "[TAGLINE: ONE SHORT LINE, NO SPOILERS]" -- Replace with final tagline
Constants.PREHEADER = "CLASSIFIED // FIELD FILE"
Constants.VERSION = "0.3.0-phase3"

-- Chapter Status Flags
Constants.CHAPTER_STATUS = {
	LOCKED = "LOCKED",
	UNLOCKED = "UNLOCKED",
	COMPLETED = "COMPLETED",
}

-- Persistence & DataStores (Phase 4)
Constants.DATA_STORE_KEY = "SCP_SaveData_v1"
Constants.DEFAULT_AUTOSAVE_INTERVAL = 300 -- 5 minutes (in seconds)
Constants.SAVE_COOLDOWN = 15              -- Cooldown between player saves (in seconds)

-- Networking Remote Identifiers
Constants.REMOTES = {
	UPDATE_SETTINGS = "UpdateSettings", -- RemoteEvent: client -> server
	GET_SETTINGS = "GetSettings",       -- RemoteFunction: client <-> server
	GET_PROGRESS = "GetProgress",       -- RemoteFunction: client <-> server (Phase 4 player progress)
}

-- Centralized Theme Configuration
Constants.THEME = {
	-- Fonts
	FONT_TITLE = Enum.Font.Oswald,
	FONT_BUTTON = Enum.Font.Oswald,
	FONT_BODY = Enum.Font.RobotoMono,
	FONT_PREHEADER = Enum.Font.RobotoMono,

	-- Colors
	COLOR_BACKGROUND_DARK = Color3.fromRGB(13, 19, 18),        -- Deep atmospheric pine-charcoal
	COLOR_PANEL_BG = Color3.fromRGB(18, 25, 23),               -- Modal backdrop
	COLOR_PANEL_BORDER = Color3.fromRGB(45, 60, 55),           -- Subtle dark green/slate border
	
	COLOR_TEXT_PRIMARY = Color3.fromRGB(245, 248, 246),        -- Pure readable off-white
	COLOR_TEXT_SECONDARY = Color3.fromRGB(222, 232, 228),      -- High-contrast light silver
	COLOR_TEXT_MUTED = Color3.fromRGB(205, 218, 212),          -- Crisp high-contrast slate-silver
	
	-- Accent (Warm Classification Ochre / Amber matching Design A sketch)
	COLOR_ACCENT = Color3.fromRGB(235, 175, 65),               -- Primary bright amber
	COLOR_ACCENT_HOVER = Color3.fromRGB(250, 195, 85),         -- Hover state amber
	COLOR_ACCENT_DARK = Color3.fromRGB(180, 130, 45),          -- Pressed / track background
	
	-- Button States
	COLOR_BUTTON_START_BG = Color3.fromRGB(235, 175, 65),      -- Emphasized Start button fill
	COLOR_BUTTON_START_TEXT = Color3.fromRGB(18, 24, 22),      -- High-contrast dark text on Start
	COLOR_BUTTON_START_HOVER_BG = Color3.fromRGB(250, 195, 85),
	
	COLOR_BUTTON_DEFAULT_TEXT = Color3.fromRGB(230, 238, 234), -- Standard menu button text (crisp white-silver)
	COLOR_BUTTON_HOVER_TEXT = Color3.fromRGB(255, 255, 255),   -- Bright white on hover
	COLOR_BUTTON_HOVER_ACCENT = Color3.fromRGB(235, 175, 65),  -- Accent line/glow on hover
	
	COLOR_DANGER = Color3.fromRGB(225, 75, 75),                 -- Red for Exit / Leave confirm
	COLOR_DANGER_HOVER = Color3.fromRGB(245, 95, 95),

	-- Typography Sizes (Scaled for touch & mobile readability)
	TEXT_SIZE_PREHEADER = 15,
	TEXT_SIZE_TITLE = 54,
	TEXT_SIZE_TAGLINE = 16,
	TEXT_SIZE_BUTTON = 25,
	TEXT_SIZE_BODY = 14,
	TEXT_SIZE_HEADER_2 = 26,

	-- Sizing & Animation
	BUTTON_MIN_HEIGHT = 48, -- Touch friendly minimum
	TRANSITION_DURATION = 0.25, -- Under 0.3s requirement
	TWEEN_HOVER_DURATION = 0.15,
}

-- Audio Settings & Placeholders
Constants.AUDIO = {
	-- PLACEHOLDER: Replace this asset ID with your official menu soundtrack
	MENU_MUSIC_ID = "rbxassetid://1837849285", -- Replace with final SoundId
	MUSIC_FADE_DURATION = 1.2, -- Fade in/out time in seconds
	DEFAULT_MUSIC_VOLUME = 0.7,
	DEFAULT_SFX_VOLUME = 1.0,
}

Constants.DEFAULT_SETTINGS = {
	MasterVolume = 1.0,
	MusicVolume = 0.7,
	SfxVolume = 1.0,
}

-- Cinematic Menu Camera Settings
Constants.CAMERA = {
	PATH_FOLDER_NAME = "MenuCameraPath",
	DRIFT_WAYPOINT_TIME = 8.0, -- Seconds per waypoint transition
	FALLBACK_CFRAME = CFrame.new(0, 18, 55, 1, 0, 0, 0, 0.9659, 0.2588, 0, -0.2588, 0.9659),
}

-- Collision Groups & Tags
Constants.TAGS = {
	INTERACTABLE = "Interactable",
	ENEMY = "SCP_Entity",
	CHECKPOINT = "Checkpoint",
}

-- UI Configuration (Shared / Carousel)
Constants.UI = {
	MENU_TRANSITION_SPEED = 0.25,
	CAROUSEL_CARD_WIDTH = 220,
	CAROUSEL_CARD_HEIGHT = 320,
	LOCKED_CARD_IMAGE = "rbxassetid://0",
}

return table.freeze(Constants)
