--!strict
--[[
	Remotes.luau
	Centralized networking helper for Server <-> Client communication.
	
	WHAT ARE REMOTES? (Plain English Guide):
	In Roblox, the server and the client (each player's computer/phone) run separately.
	- A "RemoteEvent" is like a one-way walkie-talkie message:
	  The client calls it to say: "Hey server, the player changed their volume settings to 80%!"
	  The server hears it and saves the new setting.
	- A "RemoteFunction" is like a two-way phone call:
	  The client calls it to ask: "Hey server, what are my saved settings?"
	  The server looks up the save data and sends the answer back to the client.
--]]

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Constants = require(script.Parent:WaitForChild("Constants"))

local Remotes = {}

local REMOTES_FOLDER_NAME = "Remotes"

--[[
	Returns or creates the Remotes folder under ReplicatedStorage.
	On the server, it creates the folder if it doesn't exist yet.
	On the client, it waits for the server to replicate it.
--]]
local function getRemotesFolder(): Folder
	if RunService:IsServer() then
		local folder = ReplicatedStorage:FindFirstChild(REMOTES_FOLDER_NAME)
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = REMOTES_FOLDER_NAME
			folder.Parent = ReplicatedStorage
		end
		return folder :: Folder
	else
		return ReplicatedStorage:WaitForChild(REMOTES_FOLDER_NAME, 10) :: Folder
	end
end

--[[
	Server-only: Ensures all necessary RemoteEvents and RemoteFunctions exist.
	Called once when ServerLoader starts.
--]]
function Remotes.InitServer()
	assert(RunService:IsServer(), "[Remotes] InitServer can only be called from the server!")
	local folder = getRemotesFolder()

	-- 1. RemoteEvent for sending setting updates (Music/SFX volume) from client to server
	if not folder:FindFirstChild(Constants.REMOTES.UPDATE_SETTINGS) then
		local remoteEvent = Instance.new("RemoteEvent")
		remoteEvent.Name = Constants.REMOTES.UPDATE_SETTINGS
		remoteEvent.Parent = folder
	end

	-- 2. RemoteFunction for querying saved settings on client join
	if not folder:FindFirstChild(Constants.REMOTES.GET_SETTINGS) then
		local remoteFunction = Instance.new("RemoteFunction")
		remoteFunction.Name = Constants.REMOTES.GET_SETTINGS
		remoteFunction.Parent = folder
	end

	-- 3. RemoteFunction for querying player progress (unlocked chapters, completed chapters, choice flags)
	if not folder:FindFirstChild(Constants.REMOTES.GET_PROGRESS) then
		local progressFunction = Instance.new("RemoteFunction")
		progressFunction.Name = Constants.REMOTES.GET_PROGRESS
		progressFunction.Parent = folder
	end

	print("[Remotes] All server Remote instances initialized.")
end

--[[
	Retrieves a RemoteEvent by name.
	Safe for both client and server.
--]]
function Remotes.GetRemoteEvent(name: string): RemoteEvent
	local folder = getRemotesFolder()
	local remote = folder:WaitForChild(name, 10)
	if not remote or not remote:IsA("RemoteEvent") then
		error(string.format("[Remotes] RemoteEvent '%s' not found!", name))
	end
	return remote :: RemoteEvent
end

--[[
	Retrieves a RemoteFunction by name.
	Safe for both client and server.
--]]
function Remotes.GetRemoteFunction(name: string): RemoteFunction
	local folder = getRemotesFolder()
	local remote = folder:WaitForChild(name, 10)
	if not remote or not remote:IsA("RemoteFunction") then
		error(string.format("[Remotes] RemoteFunction '%s' not found!", name))
	end
	return remote :: RemoteFunction
end

return table.freeze(Remotes)

