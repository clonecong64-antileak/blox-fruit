local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer

local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/congkun432-ops/CongSkibidiHub/refs/heads/main/menu_raw"))()

local Window = Library:CreateWindow({
	HubName = "Farm Level",
	AuthorName = "Công",
	ToggleKey = Enum.KeyCode.RightShift,
	SaveFolder = "FarmHub/config",
})

local function getChar(player)
	local char = (player or LocalPlayer).Character
	if not char then
		return nil, nil, nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or not root or hum.Health <= 0 then
		return nil, nil, nil
	end
	return char, hum, root
end

local function createInstance(className, props, parent)
	local inst = Instance.new(className)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function readJson(path)
	local ok, data = pcall(function()
		if isfile and isfile(path) then
			return HttpService:JSONDecode(readfile(path))
		end
	end)
	return ok and type(data) == "table" and data or nil
end

local function writeJson(path, tbl)
	pcall(function()
		if makefolder and isfolder and not isfolder("FarmHub") then
			makefolder("FarmHub")
		end
		if writefile then
			writefile(path, HttpService:JSONEncode(tbl))
		end
	end)
end

local LINKS = {
	{ "player", "https://raw.githubusercontent.com/clonecong64-antileak/blox-fruit/refs/heads/main/modules/player.luau" },
	{ "pvp", "https://raw.githubusercontent.com/clonecong64-antileak/blox-fruit/refs/heads/main/modules/pvp.luau" },
	{ "farm", "https://raw.githubusercontent.com/clonecong64-antileak/blox-fruit/refs/heads/main/modules/farm.luau" },
}

local screen = createInstance("ScreenGui", {
	Name = "FarmHubESP",
	IgnoreGuiInset = true,
	ResetOnSpawn = false,
}, (gethui and gethui()) or LocalPlayer:WaitForChild("PlayerGui"))

local cleanups = {}
local ctx = {
	Library = Library,
	Window = Window,
	screen = screen,
	getChar = getChar,
	createInstance = createInstance,
	readJson = readJson,
	writeJson = writeJson,
	isFarming = function() return false end,
	isAimCasting = function() return false end,
	refreshCollision = function() end,
	onDestroy = function(fn)
		table.insert(cleanups, fn)
	end,
}

Window:OnDestroy(function()
	for _, fn in cleanups do
		pcall(fn)
	end
	screen:Destroy()
end)

for _, entry in LINKS do
	local ok, err = pcall(function()
		loadstring(game:HttpGet(entry[2]))()(ctx)
	end)
	if not ok then
		warn("[Farm Level] " .. entry[1] .. ": " .. tostring(err))
		Library:Success("Farm Level", "Không tải được " .. entry[1])
	end
end
