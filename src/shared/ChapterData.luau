--!strict
--[[
	ChapterData.luau
	Data registry defining all story chapters.
	
	IMPORTANT SPOILER RULE:
	Nothing in this file may hint at the true identity of the characters, the chronological
	inversion, or the penultimate twist. All spoiler notes belong strictly in docs/STORY_SPOILERS.md.
--]]

local Types = require(script.Parent.Types)

type ChapterInfo = Types.ChapterInfo

local ChapterData: { ChapterInfo } = {
	{
		id = 1,
		title = "CHAPTER ONE",
		description = "[PLACEHOLDER: I will write this]",
		thumbnailId = "rbxassetid://0", -- Replace with final screenshot asset ID
		unlockedByDefault = true,
		estimatedDurationMinutes = 15,
		nextChapterId = 2,
	},
	{
		id = 2,
		title = "CHAPTER TWO",
		description = "[PLACEHOLDER: I will write this]",
		thumbnailId = "rbxassetid://0",
		unlockedByDefault = false,
		estimatedDurationMinutes = 15,
		nextChapterId = 3,
		mapName = "Chapter_2",
		lightingProfile = "Dusk",
	},
	{
		id = 3,
		title = "CHAPTER THREE",
		description = "[PLACEHOLDER: I will write this]",
		thumbnailId = "rbxassetid://0",
		unlockedByDefault = false,
		estimatedDurationMinutes = 15,
		nextChapterId = 4,
	},
	{
		id = 4,
		title = "CHAPTER FOUR",
		description = "[PLACEHOLDER: I will write this]",
		thumbnailId = "rbxassetid://0",
		unlockedByDefault = false,
		estimatedDurationMinutes = 15,
		nextChapterId = 5,
	},
	{
		id = 5,
		title = "CHAPTER FIVE",
		description = "[PLACEHOLDER: I will write this]",
		thumbnailId = "rbxassetid://0",
		unlockedByDefault = false,
		estimatedDurationMinutes = 15,
		nextChapterId = 6,
	},
	{
		id = 6,
		title = "CHAPTER SIX",
		description = "[PLACEHOLDER: I will write this]",
		thumbnailId = "rbxassetid://0",
		unlockedByDefault = false,
		estimatedDurationMinutes = 15,
		nextChapterId = nil,
	},
}

-- Quick lookup helper function by Chapter ID
local ChapterMap: { [number]: ChapterInfo } = {}
for _, chapter in ipairs(ChapterData) do
	ChapterMap[chapter.id] = chapter
end

local ChapterDataModule = {}

function ChapterDataModule.GetAllChapters(): { ChapterInfo }
	return ChapterData
end

function ChapterDataModule.GetChapterById(id: number): ChapterInfo?
	return ChapterMap[id]
end

return table.freeze(ChapterDataModule)

