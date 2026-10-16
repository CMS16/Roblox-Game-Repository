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
		title = "Chapter One",
		subtitle = "The Extraction",
		description = "A remote forward outpost deep in the woodland hills. Assist the extraction unit and ensure the package escapes.",
		thumbnailId = "rbxassetid://0", -- Replace with final screenshot asset ID
		unlockedByDefault = true,
		estimatedDurationMinutes = 12,
	},
	{
		id = 2,
		title = "Chapter Two",
		subtitle = "Evaluation Protocol",
		description = "Rural transit stop. D-Class screening and transfer into preliminary field assignments.",
		thumbnailId = "rbxassetid://0",
		unlockedByDefault = false,
		estimatedDurationMinutes = 15,
	},
	{
		id = 3,
		title = "Chapter Three",
		subtitle = "The Valley Patrol",
		description = "An isolated village reports localized anomalies. Search the outskirts for traces of breach activity.",
		thumbnailId = "rbxassetid://0",
		unlockedByDefault = false,
		estimatedDurationMinutes = 15,
	},
	{
		id = 4,
		title = "Chapter Four",
		subtitle = "The Old Mill",
		description = "Follow containment trails to the historic lumber mill. An unknown entity has established territory.",
		thumbnailId = "rbxassetid://0",
		unlockedByDefault = false,
		estimatedDurationMinutes = 18,
	},
	{
		id = 5,
		title = "Chapter Five",
		subtitle = "The Gathering Storm",
		description = "Suburban fringe blackout. Regional emergency teams lose communication. Containment is faltering.",
		thumbnailId = "rbxassetid://0",
		unlockedByDefault = false,
		estimatedDurationMinutes = 20,
	},
	{
		id = 6,
		title = "Chapter Six",
		subtitle = "Zero Hour",
		description = "Full tactical deployment. Reclaim the perimeter and secure humanity's survival.",
		thumbnailId = "rbxassetid://0",
		unlockedByDefault = false,
		estimatedDurationMinutes = 25,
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

