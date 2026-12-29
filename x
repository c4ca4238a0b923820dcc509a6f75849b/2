local ScriptKey = _G.ScriptKey

if type(ScriptKey) ~= "string" or ScriptKey == "" or ScriptKey == "KEY_HERE" then
    error("Lucid: Please enter a valid script key")
end

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer

if not LocalPlayer then
    error("Lucid: Could not find LocalPlayer")
end

local RobloxUserId = tostring(LocalPlayer.UserId)

if RobloxUserId == "" or RobloxUserId == "0" then
    error("Lucid: Invalid Roblox UserId")
end

-------------------------------------------------
-- HTTP Request Support
-------------------------------------------------

local httpRequest =
    request
    or http_request
    or (syn and syn.request)

if type(httpRequest) ~= "function" then
    error("Lucid: Your executor does not support HTTP requests")
end

-------------------------------------------------
-- License Authentication
-------------------------------------------------

local requestSuccess, Response = pcall(httpRequest, {
    Url = "https://lucid-api.kazoorest.workers.dev/license",
    Method = "POST",
    Headers = {
        ["Content-Type"] = "application/json"
    },
    Body = HttpService:JSONEncode({
        key = ScriptKey,
        robloxUserId = tostring(RobloxUserId)
    })
})

if not requestSuccess then
    error("Lucid: HTTP request failed: " .. tostring(Response))
end

if type(Response) ~= "table" then
    error("Lucid: Invalid HTTP response")
end

-------------------------------------------------
-- Response Handling
-------------------------------------------------
local StatusCode = tonumber(Response.StatusCode or Response.Status)
local ResponseBody = tostring(Response.Body or "")

if not StatusCode then
    error("Lucid: Server returned an invalid status code")
end

if ResponseBody == "" then
    error("Lucid: Empty server response")
end

-------------------------------------------------
-- Decode Server Response
-------------------------------------------------

local decodeSuccess, Data = pcall(function()
    return HttpService:JSONDecode(ResponseBody)
end)

if not decodeSuccess or type(Data) ~= "table" then
    if StatusCode ~= 200 then
        error("Lucid: Authentication rejected (HTTP " .. StatusCode .. ")")
    end

    error("Lucid: Invalid authentication response")
end

-------------------------------------------------
-- Validate License
-------------------------------------------------

if StatusCode ~= 200 or Data.success ~= true then
    local message = tostring(
        Data.message
        or Data.error
        or "Authentication failed"
    )

    error("Lucid: " .. message)
end

print("Lucid: Authentication successful!")

-------------------------------------------------
-- Cleanup
-------------------------------------------------

Response = nil
Data = nil
ResponseBody = nil
httpRequest = nil

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local VirtualInputManager = game:GetService("VirtualInputManager")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
local ScriptAlive = true
local Connections = {}

local function track(c)
	if c then
		Connections[#Connections + 1] = c
	end
	return c
end

local function safeConnect(sig, fn)
	if not sig then
		return nil
	end
	return track(sig:Connect(function(...)
		if not ScriptAlive then
			return
		end
		return fn(...)
	end))
end

-------------------------------------------------
-- Pluto
-------------------------------------------------
local repo = "https://raw.githubusercontent.com/Ser1771/Pluto-Library/main/"
local Library
do
	local ok, lib = pcall(function()
		return loadstring(game:HttpGet(repo .. "Library.lua"))()
	end)
	if not ok or type(lib) ~= "table" then
		error("[Lucid] Failed to load Pluto: " .. tostring(lib))
	end
	Library = lib
	pcall(function()
		local ThemeManager = loadstring(game:HttpGet(repo .. "addons/ThemeManager.lua"))()
		local SaveManager = loadstring(game:HttpGet(repo .. "addons/SaveManager.lua"))()
		if ThemeManager and ThemeManager.SetLibrary then
			ThemeManager:SetLibrary(Library)
		end
		if SaveManager and SaveManager.SetLibrary then
			SaveManager:SetLibrary(Library)
			SaveManager:SetFolder("lucidmb")
		end
		getgenv().LucidTheme = ThemeManager
		getgenv().LucidSave = SaveManager

		-- Guard missing KeybindMenu APIs that break config Load on some Pluto builds
		pcall(function()
			local function patchKeybindMenu()
				local km = Library and Library.KeybindMenu
				if type(km) == "table" then
					if type(km.SetSettingsOpen) ~= "function" then
						km.SetSettingsOpen = function() end
					end
					if type(km.SetCollapsed) ~= "function" then
						km.SetCollapsed = function() end
					end
				end
			end
			patchKeybindMenu()

			if SaveManager and type(SaveManager.Load) == "function" then
				local oldLoad = SaveManager.Load
				SaveManager.Load = function(self, name)
					patchKeybindMenu()
					local ok, a, b = pcall(oldLoad, self, name)
					if not ok then
						-- Retry: strip keybind section errors by loading JSON manually if needed
						local errMsg = tostring(a)
						if errMsg:find("SetSettingsOpen", 1, true) or errMsg:find("SetCollapsed", 1, true) then
							patchKeybindMenu()
							ok, a, b = pcall(oldLoad, self, name)
						end
						if not ok then
							return false, errMsg
						end
					end
					return a, b
				end
			end

			if SaveManager and type(SaveManager.LoadJSON) == "function" then
				local oldJSON = SaveManager.LoadJSON
				SaveManager.LoadJSON = function(self, content)
					patchKeybindMenu()
					local ok, a, b = pcall(oldJSON, self, content)
					if not ok then
						-- Fallback: decode and apply objects only (skip keybind menu restore)
						local HttpService = game:GetService("HttpService")
						local decodeOk, decoded = pcall(HttpService.JSONDecode, HttpService, content)
						if not decodeOk or type(decoded) ~= "table" or type(decoded.objects) ~= "table" then
							return false, tostring(a)
						end
						for _, option in ipairs(decoded.objects) do
							pcall(function()
								local idx = option.idx
								local lib = SaveManager.Library
								if not lib then
									return
								end
								-- Toggles
								if lib.Toggles and lib.Toggles[idx] and lib.Toggles[idx].SetValue then
									lib.Toggles[idx]:SetValue(option.value)
								end
								-- Options (dropdowns, inputs, sliders)
								if lib.Options and lib.Options[idx] then
									local opt = lib.Options[idx]
									if opt.SetValue then
										opt:SetValue(option.value)
									elseif opt.SetValueText then
										opt:SetValueText(tostring(option.value or ""))
									end
								end
							end)
						end
						return true
					end
					return a, b
				end
			end
		end)
	end)
end

local function notify(title, desc, dur)
	pcall(function()
		Library:Notify({
			Title = title or "Lucid",
			Description = desc or "",
			Duration = dur or 3,
		})
	end)
end

-------------------------------------------------
-- Settings
-------------------------------------------------
local REP_TITLES = {
	[1] = "Rookie I",
	[2] = "Prodigy I",
	[3] = "Phenom I",
	[4] = "Jovial I",
	[5] = "Icon I",
	[6] = "Legend I",
	[7] = "Rookie II",
	[8] = "Prodigy II",
	[9] = "Phenom II",
	[10] = "Jovial II",
	[11] = "Icon II",
	[12] = "Legend II",
	[13] = "Rookie III",
	[14] = "Prodigy III",
	[15] = "Phenom III",
	[16] = "Jovial III",
	[17] = "Icon III",
	[18] = "Legend III",
	[19] = "Immortal",
}
local REP_DROPDOWN = {}
for i = 1, 19 do
	REP_DROPDOWN[i] = string.format("%d — %s", i, REP_TITLES[i])
end

local Settings = {
	AG_Enabled = false,
	AG_ControllerMode = true,
	AG_Mobile = false,
	NoMeter = false,
	GreenStart = 0.07,
	GreenEnd = 0.120,

	NameSpoof = false,
	NameSpoofMode = "/Lucid",
	NameSpoofCustom = "Lucid",
	LogoSpoof = false,
	LogoType = "Content",

	MBPLUS = false,
	RepSpoof = false,
	RepValue = 1,

	GreenGoal = "",
	GreenHand = "",
	GreenSound = "",
	GreenFeet = "",
	BallTrail = "",
	GreenOverHead = "",
	GreenTrail = "",

	SelectedMascot = "",
	SelectedShirt = "",
	SelectedPants = "",
	SelectedJacket = "",
	SelectedKicks = "",
	SelectedAccessories = {},
	AutoApplyClothes = true,
	NoShirt = false,
	ForceSprint = false,
}

-------------------------------------------------
-- Attributes on Players.LocalPlayer (exact names)
-------------------------------------------------
local function setPlayerAttr(name, value)
	pcall(function()
		if value == nil then
			LocalPlayer:SetAttribute(name, nil)
		else
			LocalPlayer:SetAttribute(name, value)
		end
	end)
end

local function getPlayerAttr(name)
	local ok, v = pcall(function()
		return LocalPlayer:GetAttribute(name)
	end)
	if ok then
		return v
	end
	return nil
end

local function applyMBPLUS()
	-- exact attribute from your dump: NT_MBPlus
	if Settings.MBPLUS then
		setPlayerAttr("NT_MBPlus", true)
	else
		setPlayerAttr("NT_MBPlus", false)
	end
end

local function applyRepSpoof()
	-- exact attribute from your dump: NT_Rep
	local val = math.clamp(tonumber(Settings.RepValue) or 1, 1, 19)
	if Settings.RepSpoof then
		setPlayerAttr("NT_Rep", val)
	else
		-- leave game default; only force when enabled
		-- setPlayerAttr("NT_Rep", nil) -- optional clear
	end
end

local function applyGreenFXAttrs()
	local map = {
		GreenGoal = Settings.GreenGoal,
		GreenHand = Settings.GreenHand,
		GreenSound = Settings.GreenSound,
		GreenFeet = Settings.GreenFeet,
		BallTrail = Settings.BallTrail,
		GreenOverHead = Settings.GreenOverHead,
		GreenTrail = Settings.GreenTrail,
	}
	for attr, val in pairs(map) do
		if type(val) == "string" and val ~= "" and val ~= "(none)" then
			setPlayerAttr(attr, val)
		end
	end
end

task.spawn(function()
	while ScriptAlive do
		task.wait(1.25)
		if Settings.MBPLUS then
			if getPlayerAttr("NT_MBPlus") ~= true then
				setPlayerAttr("NT_MBPlus", true)
			end
		end
		if Settings.RepSpoof then
			local want = math.clamp(tonumber(Settings.RepValue) or 1, 1, 19)
			if getPlayerAttr("NT_Rep") ~= want then
				setPlayerAttr("NT_Rep", want)
			end
		end
		-- green FX attrs only when something is selected (cheap early out)
		if Settings.GreenGoal ~= "" or Settings.GreenHand ~= "" or Settings.GreenSound ~= ""
			or Settings.GreenFeet ~= "" or Settings.BallTrail ~= "" or Settings.GreenOverHead ~= "" then
			applyGreenFXAttrs()
		end
	end
end)

-------------------------------------------------
-- FloatingToggle visibility (mobile only)
-------------------------------------------------
local function getFloatingToggle()
	local paths = {
		function()
			return CoreGui:FindFirstChild("RobloxGui")
				and CoreGui.RobloxGui:FindFirstChild("PlutoLibrary")
				and CoreGui.RobloxGui.PlutoLibrary:FindFirstChild("Floats")
				and CoreGui.RobloxGui.PlutoLibrary.Floats:FindFirstChild("FloatingToggle")
		end,
		function()
			local pl = CoreGui:FindFirstChild("PlutoLibrary")
			return pl and pl:FindFirstChild("Floats") and pl.Floats:FindFirstChild("FloatingToggle")
		end,
		function()
			for _, d in ipairs(CoreGui:GetDescendants()) do
				if d.Name == "FloatingToggle" then
					return d
				end
			end
			return nil
		end,
	}
	for _, fn in ipairs(paths) do
		local ok, obj = pcall(fn)
		if ok and obj then
			return obj
		end
	end
	return nil
end

local function setFloatingToggleVisible(on)
	local ft = getFloatingToggle()
	if ft then
		pcall(function()
			ft.Visible = on and true or false
		end)
	end
end

local function applyFloatingTogglePolicy()
	-- only show when mobile mode is on
	setFloatingToggleVisible(Settings.AG_Mobile == true)
end

-------------------------------------------------
-- World player
-------------------------------------------------
local function getWorldPlayer()
	local name = LocalPlayer and LocalPlayer.Name
	local world = Workspace:FindFirstChild("World")
	local playersFolder = world and world:FindFirstChild("Players")
	if playersFolder then
		local found = playersFolder:FindFirstChild(name)
			or playersFolder:FindFirstChild("localplayer")
			or playersFolder:FindFirstChild("Localplayer")
			or (name and playersFolder:FindFirstChild(string.lower(name)))
		if found then
			return found
		end
		-- fuzzy: any child whose name matches player name case-insensitive
		for _, child in ipairs(playersFolder:GetChildren()) do
			if name and string.lower(child.Name) == string.lower(name) then
				return child
			end
		end
	end
	return (name and Workspace:FindFirstChild(name)) or LocalPlayer.Character
end

local function getOtherPlayersFolder()
	return Players:FindFirstChild("Other Players") or Players:FindFirstChild("OtherPlayers")
end

-------------------------------------------------
-- Fuel Gauge / MeterBase
-------------------------------------------------
local fuelGaugeBound = {}

local function setOtherPlayersMeterBase(on)
	if not on then
		return
	end
	local folder = getOtherPlayersFolder()
	if folder then
		for _, child in ipairs(folder:GetChildren()) do
			-- skip if already set (cheap attribute read vs write spam)
			if child:GetAttribute("MeterBase") ~= "Fuel Gauge" then
				pcall(function()
					child:SetAttribute("MeterBase", "Fuel Gauge")
				end)
			end
		end
	else
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= LocalPlayer and plr:GetAttribute("MeterBase") ~= "Fuel Gauge" then
				pcall(function()
					plr:SetAttribute("MeterBase", "Fuel Gauge")
				end)
			end
		end
	end
end

local function hideFuelGaugeCanvas(inst)
	if not inst then
		return
	end
	pcall(function()
		local cg = inst:FindFirstChild("CanvasGroup")
		if not cg then
			for _, d in ipairs(inst:GetDescendants()) do
				if d.Name == "CanvasGroup" and d:IsA("CanvasGroup") then
					cg = d
					break
				end
			end
		end
		if cg then
			cg.Visible = false
			if not fuelGaugeBound[cg] then
				local conn = cg:GetPropertyChangedSignal("Visible"):Connect(function()
					if Settings.AG_Enabled and cg.Parent and cg.Visible then
						cg.Visible = false
					end
				end)
				fuelGaugeBound[cg] = conn
				track(conn)
			end
		elseif inst:IsA("BillboardGui") or inst:IsA("GuiObject") then
			inst.Visible = false
		end
	end)
end

local function scanAndHideFuelGauges()
	if not Settings.AG_Enabled then
		return
	end
	local world = Workspace:FindFirstChild("World")
	local function scan(root)
		if not root then
			return
		end
		for _, d in ipairs(root:GetDescendants()) do
			if d.Name == "Fuel Gauge" or d.Name == "FuelGauge" then
				hideFuelGaugeCanvas(d)
			end
		end
	end
	if world then
		scan(world:FindFirstChild("Visuals"))
		scan(world)
	end
end

-- Only react to Fuel Gauge instances by name (cheap Name check, no deep work)
safeConnect(Workspace.DescendantAdded, function(inst)
	if not Settings.AG_Enabled then
		return
	end
	local n = inst.Name
	if n == "Fuel Gauge" or n == "FuelGauge" then
		task.defer(hideFuelGaugeCanvas, inst)
	end
end)

-- Lightweight: set MeterBase on other players occasionally (no World GetDescendants spam)
local lastMeterBasePass = 0
task.spawn(function()
	while ScriptAlive do
		task.wait(3)
		if Settings.AG_Enabled then
			if os.clock() - lastMeterBasePass >= 3 then
				lastMeterBasePass = os.clock()
				setOtherPlayersMeterBase(true)
			end
		end
	end
end)

-- One-shot fuel gauge hide when AG turns on (scanAndHideFuelGauges still used from toggle)
-- DescendantAdded already covers new gauges without a constant full-tree scan

-------------------------------------------------
-- Input / AG
-------------------------------------------------
local holdingShot, activeHoldKey, userHoldingE = false, nil, false

local function HoldKey_Press(keyCode)
	pcall(function()
		if typeof(keypress) == "function" then
			keypress(keyCode)
		end
	end)
	pcall(function()
		VirtualInputManager:SendKeyEvent(true, keyCode, false, game)
	end)
end

local function HoldKey_Release(keyCode)
	if keyCode == Enum.KeyCode.ButtonX or keyCode == Enum.KeyCode.ButtonY then
		keyCode = Enum.KeyCode.E
	end
	pcall(function()
		if typeof(keyrelease) == "function" then
			keyrelease(keyCode)
		end
	end)
	pcall(function()
		VirtualInputManager:SendKeyEvent(false, keyCode, false, game)
	end)
end

local function releaseShot()
	if activeHoldKey then
		HoldKey_Release(activeHoldKey)
		activeHoldKey = nil
	end
	holdingShot = false
	userHoldingE = false
end

local noMeterBound, lastHiddenMeter = {}, nil

local function getMeterCanvasGroup(meter)
	if not meter then
		return nil
	end
	local cg = meter:FindFirstChild("CanvasGroup")
	if cg then
		return cg
	end
	for _, d in ipairs(meter:GetDescendants()) do
		if d.Name == "CanvasGroup" and d:IsA("CanvasGroup") then
			return d
		end
	end
	return nil
end

local function forceMeterHidden(meter)
	if not meter or not meter.Parent then
		return
	end
	local cg = getMeterCanvasGroup(meter)
	pcall(function()
		if cg then
			cg.Visible = false
		else
			meter.Visible = false
		end
		local frame = meter:FindFirstChild("Frame")
		if frame then
			frame.Visible = false
		end
		meter:SetAttribute("LucidNoMeter", true)
	end)
	lastHiddenMeter = meter
	local lockTarget = cg or meter
	if lockTarget and not noMeterBound[meter] then
		local ok, conn = pcall(function()
			return lockTarget:GetPropertyChangedSignal("Visible"):Connect(function()
				if Settings.NoMeter and lockTarget.Parent and lockTarget.Visible then
					lockTarget.Visible = false
				end
			end)
		end)
		if ok and conn then
			noMeterBound[meter] = conn
			track(conn)
		end
	end
end

local function forceMeterVisible(meter)
	if not meter or not meter.Parent then
		return
	end
	local cg = getMeterCanvasGroup(meter)
	pcall(function()
		if cg then
			cg.Visible = true
		end
		meter.Visible = true
		local frame = meter:FindFirstChild("Frame")
		if frame then
			frame.Visible = true
		end
		meter:SetAttribute("LucidNoMeter", nil)
	end)
	if noMeterBound[meter] then
		pcall(function()
			noMeterBound[meter]:Disconnect()
		end)
		noMeterBound[meter] = nil
	end
end

local function applyNoMeterVisibility(meter)
	if Settings.NoMeter then
		forceMeterHidden(meter)
	else
		forceMeterVisible(meter)
	end
end

local function setNoMeterEnabled(on)
	Settings.NoMeter = on and true or false
	if lastHiddenMeter and lastHiddenMeter.Parent then
		applyNoMeterVisibility(lastHiddenMeter)
	end
end

local function findVerticalMeter()
	local visuals = Workspace:FindFirstChild("World")
	visuals = visuals and visuals:FindFirstChild("Visuals")
	if not visuals then
		return nil
	end
	for _, child in ipairs(visuals:GetChildren()) do
		if child.Name == "Vertical" or child:FindFirstChild("CanvasGroup") then
			local cg = child:FindFirstChild("CanvasGroup")
			if cg and cg:FindFirstChild("Green") then
				applyNoMeterVisibility(child)
				return child
			end
		end
	end
	return nil
end

local function getIndicatorPosition(meter)
	local cg = meter:FindFirstChild("CanvasGroup")
	local vertical = cg and cg:FindFirstChild("Vertical")
	local grad = vertical and vertical:FindFirstChildOfClass("UIGradient")
	return grad and grad.Offset.Y or nil
end

local function findDunkMeter()
	local visuals = Workspace:FindFirstChild("World")
	visuals = visuals and visuals:FindFirstChild("Visuals")
	if not visuals then
		return nil
	end
	for _, child in ipairs(visuals:GetChildren()) do
		if child.Name == "Dunk2" then
			local frame = child:FindFirstChild("Frame")
			if frame and frame:FindFirstChild("Green") then
				applyNoMeterVisibility(child)
				return child
			end
		end
	end
	return nil
end

local function getDunkGreenZones(meter)
	local green = meter:FindFirstChild("Frame") and meter.Frame:FindFirstChild("Green")
	if not green then
		return nil
	end
	local zones = {}
	for _, zoneName in ipairs({ "Zone1", "Zone2" }) do
		local zone = green:FindFirstChild(zoneName)
		local img = zone and zone:FindFirstChild("ImageLabel")
		local grad = img and img:FindFirstChildOfClass("UIGradient")
		if grad then
			zones[#zones + 1] = { rot = grad.Rotation }
		end
	end
	return zones
end

local function getDunkCircleProgress(meter)
	local circle = meter:FindFirstChild("Frame") and meter.Frame:FindFirstChild("Circle")
	if not circle then
		return nil
	end
	local results = {}
	for _, frameName in ipairs({ "Frame1", "Frame2" }) do
		local f = circle:FindFirstChild(frameName)
		local img = f and f:FindFirstChild("ImageLabel")
		local grad = img and img:FindFirstChildOfClass("UIGradient")
		if grad then
			results[#results + 1] = { rot = grad.Rotation }
		end
	end
	return results
end

-- ============================================================
-- Auto Green (low-cost, lag-tolerant exact release)
-- Meters are resolved ONLY while holding a shot.
-- Gradients are cached so each frame is a single number read.
-- ============================================================
local cachedVerticalMeter, cachedDunkMeter = nil, nil
local cachedVertGrad = nil -- UIGradient on vertical indicator
local cachedDunkGreenRot = nil -- function/number source
local cachedDunkCircleRot = nil
local lastMeterResolve = 0

local function cacheVerticalGradient(meter)
	cachedVertGrad = nil
	if not meter then
		return
	end
	local cg = meter:FindFirstChild("CanvasGroup")
	local vertical = cg and cg:FindFirstChild("Vertical")
	local grad = vertical and vertical:FindFirstChildOfClass("UIGradient")
	cachedVertGrad = grad
end

local function cacheDunkGradients(meter)
	cachedDunkGreenRot, cachedDunkCircleRot = nil, nil
	if not meter then
		return
	end
	local frame = meter:FindFirstChild("Frame")
	if not frame then
		return
	end
	local green = frame:FindFirstChild("Green")
	local zone2 = green and green:FindFirstChild("Zone2")
	local zImg = zone2 and zone2:FindFirstChild("ImageLabel")
	local zGrad = zImg and zImg:FindFirstChildOfClass("UIGradient")
	local circle = frame:FindFirstChild("Circle")
	local f2 = circle and circle:FindFirstChild("Frame2")
	local cImg = f2 and f2:FindFirstChild("ImageLabel")
	local cGrad = cImg and cImg:FindFirstChildOfClass("UIGradient")
	if zGrad then
		cachedDunkGreenRot = zGrad
	end
	if cGrad then
		cachedDunkCircleRot = cGrad
	end
end

-- 2k21 meter (World.Visuals["2k21"]) — only resolved while holding
-- Release when indicator center crosses GREEN_POINT inside GreenWindow
local TWOK21_GREEN_POINT = 0.7249
local cached2k21Meter = nil
local cached2k21Indicator = nil -- Frame
local cached2k21Green = nil -- GreenWindow

local function find2k21Meter()
	local visuals = Workspace:FindFirstChild("World")
	visuals = visuals and visuals:FindFirstChild("Visuals")
	if not visuals then
		return nil
	end
	local meter = visuals:FindFirstChild("2k21")
	if not meter then
		return nil
	end
	applyNoMeterVisibility(meter)
	return meter
end

local function cache2k21Parts(meter)
	cached2k21Indicator, cached2k21Green = nil, nil
	if not meter then
		return
	end
	local cg = meter:FindFirstChild("CanvasGroup")
	local container = cg and cg:FindFirstChild("Frame")
	if not container then
		return
	end
	cached2k21Indicator = container:FindFirstChild("Frame")
	cached2k21Green = container:FindFirstChild("GreenWindow")
end

local function get2k21Relative()
	local indicator, green = cached2k21Indicator, cached2k21Green
	if not indicator or not green or not indicator.Parent or not green.Parent then
		return nil
	end
	local width = green.AbsoluteSize.X
	if width <= 0 then
		return nil
	end
	local center = indicator.AbsolutePosition.X + indicator.AbsoluteSize.X * 0.5
	return (center - green.AbsolutePosition.X) / width
end

local function resolveMetersIfNeeded(force)
	if not holdingShot and not force then
		return
	end
	if not force and (os.clock() - lastMeterResolve) < 0.2 then
		return
	end
	lastMeterResolve = os.clock()
	if not cachedVerticalMeter or not cachedVerticalMeter.Parent then
		cachedVerticalMeter = findVerticalMeter()
		cacheVerticalGradient(cachedVerticalMeter)
	elseif not cachedVertGrad or not cachedVertGrad.Parent then
		cacheVerticalGradient(cachedVerticalMeter)
	end
	if not cachedDunkMeter or not cachedDunkMeter.Parent then
		cachedDunkMeter = findDunkMeter()
		cacheDunkGradients(cachedDunkMeter)
	elseif (not cachedDunkGreenRot or not cachedDunkGreenRot.Parent) or (not cachedDunkCircleRot or not cachedDunkCircleRot.Parent) then
		cacheDunkGradients(cachedDunkMeter)
	end
	if not cached2k21Meter or not cached2k21Meter.Parent then
		cached2k21Meter = find2k21Meter()
		cache2k21Parts(cached2k21Meter)
	elseif (not cached2k21Indicator or not cached2k21Indicator.Parent) or (not cached2k21Green or not cached2k21Green.Parent) then
		cache2k21Parts(cached2k21Meter)
	end
end

local function HoldKeyUntilGreen(keyCode)
	if holdingShot then
		return
	end
	holdingShot = true
	userHoldingE = true
	activeHoldKey = keyCode
	HoldKey_Press(keyCode)

	resolveMetersIfNeeded(true)

	local deadline = os.clock() + 2.6
	local startedMoving = false
	local previousPos = nil
	local previousRot = nil
	local smoothVel = 0
	local lastSampleTime = os.clock()
	local lastAcceptedSample = 0
	-- Vertical green window (meter decreases 1 -> 0); aim near top of green
	local greenStart = 0.07
	local greenEnd = 0.120
	local greenPad = 0.045
	local released = false
	local conns = {}
	-- Typical input pipeline delay (executor + game) ~20-35ms; always lead at least this much
	local INPUT_LATENCY = 0.028

	local function finishRelease()
		if released then
			return
		end
		released = true
		holdingShot = false
		userHoldingE = false
		HoldKey_Release(keyCode)
		activeHoldKey = nil
		for _, c in ipairs(conns) do
			pcall(function()
				c:Disconnect()
			end)
		end
		table.clear(conns)
	end

	local function sampleTick(dtHint)
		if released or not holdingShot then
			return
		end
		local now = os.clock()
		if now > deadline then
			finishRelease()
			return
		end

		-- Deduplicate Heartbeat+RenderStepped firing same frame (kills velocity estimate)
		local rawDt = now - lastSampleTime
		if rawDt < 0.003 then
			-- still allow if we have no prior sample
			if lastAcceptedSample > 0 then
				return
			end
		end
		local dt = dtHint or rawDt
		if not dt or dt <= 0 then
			dt = rawDt
		end
		if dt <= 0 then
			dt = 1 / 60
		end
		if dt > 0.15 then
			dt = 0.15
		end
		lastSampleTime = now
		lastAcceptedSample = now

		local fps = 1 / math.max(dt, 1 / 240)
		-- At 60 FPS lead ~2.5 frames; at 30 FPS ~4 frames; always add input latency
		local frameLead = math.clamp(90 / math.max(fps, 18), 1.5, 5.0)
		local leadTime = math.max(dt * frameLead, INPUT_LATENCY)

		-- Dunk path (original simple rotation compare)
		if cachedDunkCircleRot and cachedDunkGreenRot and cachedDunkCircleRot.Parent and cachedDunkGreenRot.Parent then
			local indicator = cachedDunkCircleRot.Rotation
			local greenZone = cachedDunkGreenRot.Rotation
			if indicator >= (greenZone - 5) and indicator <= (greenZone + 10) then
				finishRelease()
				return
			end
		end

		-- 2k21 path (increasing toward target)
		if cached2k21Indicator and cached2k21Green and cached2k21Indicator.Parent and cached2k21Green.Parent then
			local rel = get2k21Relative()
			if rel then
				local target = TWOK21_GREEN_POINT
				local earlyTarget = target - 0.012 -- slight early bias for lag
				if previousPos and math.abs(rel - previousPos) > 0.001 then
					startedMoving = true
				end
				-- crossed or at target
				if rel >= earlyTarget and (startedMoving or (previousPos and previousPos < target)) then
					finishRelease()
					return
				end
				if previousPos and previousPos < target and rel >= target then
					finishRelease()
					return
				end
				if previousPos and startedMoving then
					local vel = (rel - previousPos) / dt
					smoothVel = smoothVel * 0.5 + vel * 0.5
					if smoothVel > 0 then
						local predicted = rel + smoothVel * leadTime
						if predicted >= earlyTarget then
							finishRelease()
							return
						end
						-- ETA-based: if time to target <= lead, release now
						local dist = target - rel
						if dist > 0 then
							local eta = dist / smoothVel
							if eta <= leadTime * 1.15 then
								finishRelease()
								return
							end
						end
					end
				end
				previousPos = rel
			end
		-- Vertical path (decreasing Offset.Y toward green)
		elseif cachedVertGrad and cachedVertGrad.Parent then
			local pos = cachedVertGrad.Offset.Y
			local lo = greenStart - greenPad
			local hi = greenEnd + greenPad
			if previousPos and math.abs(pos - previousPos) > 0.002 then
				startedMoving = true
			end
			-- Detect move even from first meaningful drop from near 1.0
			if not startedMoving and previousPos and previousPos > 0.85 and pos < previousPos - 0.01 then
				startedMoving = true
			end

			if startedMoving then
				-- already in padded window
				if pos >= lo and pos <= hi then
					finishRelease()
					return
				end
				-- crossed top of green (greenEnd) from above
				if previousPos and previousPos > greenEnd and pos <= greenEnd then
					finishRelease()
					return
				end
				-- skipped entire window (lag spike)
				if previousPos and previousPos > hi and pos < lo then
					finishRelease()
					return
				end
				if previousPos then
					local vel = (pos - previousPos) / dt
					smoothVel = smoothVel * 0.5 + vel * 0.5
					-- decreasing toward green
					if smoothVel < 0 and pos > greenEnd then
						local predicted = pos + smoothVel * leadTime
						if predicted <= greenEnd + 0.01 then
							finishRelease()
							return
						end
						local dist = pos - greenEnd
						local speed = -smoothVel
						if speed > 0.0001 then
							local eta = dist / speed
							if eta <= leadTime * 1.2 then
								finishRelease()
								return
							end
						end
					end
					-- also handle increasing meters if direction flips
					if smoothVel > 0 and pos < greenStart then
						local predicted = pos + smoothVel * leadTime
						if predicted >= greenStart then
							finishRelease()
							return
						end
					end
				end
			end
			previousPos = pos
		else
			resolveMetersIfNeeded(false)
			if (os.clock() - lastMeterResolve) > 0.06 then
				lastMeterResolve = 0
				resolveMetersIfNeeded(true)
			end
		end
	end

	-- Triple sample sources for laggy / 60 FPS servers
	conns[#conns + 1] = RunService.Heartbeat:Connect(function(dt)
		sampleTick(dt)
	end)
	conns[#conns + 1] = RunService.RenderStepped:Connect(function(dt)
		sampleTick(dt)
	end)
	conns[#conns + 1] = RunService.Stepped:Connect(function(_, dt)
		sampleTick(dt)
	end)

	while holdingShot and os.clock() < deadline do
		task.wait(0.016)
	end
	if not released then
		finishRelease()
	end
	for _, c in ipairs(conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(conns)
	holdingShot, userHoldingE, activeHoldKey = false, false, nil
	cachedVerticalMeter, cachedDunkMeter, cached2k21Meter = nil, nil, nil
	cachedVertGrad, cachedDunkGreenRot, cachedDunkCircleRot = nil, nil, nil
	cached2k21Indicator, cached2k21Green = nil, nil
end

local function resolveHoldKey(triggerKey)
	if triggerKey == Enum.KeyCode.ButtonX then
		return Enum.KeyCode.E
	elseif triggerKey == Enum.KeyCode.ButtonY then
		return Enum.KeyCode.Space
	end
	return triggerKey or Enum.KeyCode.E
end

local suppressShotUntil = 0

-- Keys that are ALLOWED to start Auto Green. Everything else is ignored.
local AG_TRIGGER_KEYS = {
	[Enum.KeyCode.E] = true,
	[Enum.KeyCode.Space] = true,
	[Enum.KeyCode.ButtonX] = true, -- Xbox X / PS Square
	[Enum.KeyCode.ButtonY] = true, -- Xbox Y / PS Triangle
}

-- Keys that must NEVER start a shot (game native shoot / triggers / bumpers / sticks)
local AG_BLOCKED_KEYS = {
	[Enum.KeyCode.ButtonR2] = true,
	[Enum.KeyCode.ButtonL2] = true,
	[Enum.KeyCode.ButtonR1] = true,
	[Enum.KeyCode.ButtonL1] = true,
	[Enum.KeyCode.ButtonL3] = true,
	[Enum.KeyCode.ButtonR3] = true,
	[Enum.KeyCode.LeftShift] = true,
	[Enum.KeyCode.RightShift] = true,
	[Enum.KeyCode.LeftControl] = true,
	[Enum.KeyCode.RightControl] = true,
	[Enum.KeyCode.W] = true,
	[Enum.KeyCode.A] = true,
	[Enum.KeyCode.S] = true,
	[Enum.KeyCode.D] = true,
	[Enum.KeyCode.Thumbstick1] = true,
	[Enum.KeyCode.Thumbstick2] = true,
}

local function doAutoGreen(triggerKey)
	if not Settings.AG_Enabled or not ScriptAlive or holdingShot then
		return
	end
	-- Hard gate: only explicit AG keys
	if triggerKey and AG_BLOCKED_KEYS[triggerKey] then
		return
	end
	if triggerKey and not AG_TRIGGER_KEYS[triggerKey] then
		-- allow nil / already-resolved E/Space from internal calls
		if triggerKey ~= Enum.KeyCode.E and triggerKey ~= Enum.KeyCode.Space then
			return
		end
	end
	local holdKey = resolveHoldKey(triggerKey)
	if holdKey ~= Enum.KeyCode.E and holdKey ~= Enum.KeyCode.Space then
		holdKey = Enum.KeyCode.E
	end
	HoldKeyUntilGreen(holdKey)
end

-- When AG is on, sink R2/L2 so the game never receives native shoot from triggers
local ContextActionService = game:GetService("ContextActionService")
-- Do NOT sink R2/L2/Shift — that blocked sprint. AG only ignores those keys
-- as shot triggers via AG_BLOCKED_KEYS (they still reach the game for sprint).
local R2_SINK_NAME = "LucidBlockR2Shoot"

local function setR2Sink(enabled)
	-- Always unbind any previous sink so sprint / L2 / R2 work normally
	pcall(function()
		ContextActionService:UnbindAction(R2_SINK_NAME)
	end)
	-- intentionally never re-bind a sink
end

-- Clear any leftover sink from older script sessions
pcall(function()
	ContextActionService:UnbindAction(R2_SINK_NAME)
end)

safeConnect(UserInputService.InputBegan, function(input, gpe)
	if not ScriptAlive or holdingShot then
		return
	end
	if not Settings.AG_Enabled then
		return
	end

	local key = input.KeyCode
	if not key or key == Enum.KeyCode.Unknown then
		return
	end

	-- Never start AG from triggers, bumpers, sprint, movement, sticks
	if AG_BLOCKED_KEYS[key] then
		return
	end
	-- Only the explicit trigger set
	if not AG_TRIGGER_KEYS[key] then
		return
	end

	if key == Enum.KeyCode.E then
		task.spawn(function()
			doAutoGreen(Enum.KeyCode.E)
		end)
		return
	end
	if key == Enum.KeyCode.Space then
		task.spawn(function()
			doAutoGreen(Enum.KeyCode.Space)
		end)
		return
	end
	if key == Enum.KeyCode.ButtonX and Settings.AG_ControllerMode then
		if os.clock() < suppressShotUntil then
			return
		end
		suppressShotUntil = os.clock() + 0.15
		-- cancel the pad button so the game doesn't also process Square as shoot
		pcall(function()
			VirtualInputManager:SendKeyEvent(false, key, false, game)
		end)
		task.spawn(function()
			doAutoGreen(Enum.KeyCode.ButtonX)
		end)
		return
	end
	if key == Enum.KeyCode.ButtonY and Settings.AG_ControllerMode then
		if os.clock() < suppressShotUntil then
			return
		end
		suppressShotUntil = os.clock() + 0.15
		task.spawn(function()
			doAutoGreen(Enum.KeyCode.ButtonY)
		end)
		return
	end
end)

-- Safety: if a shot is active too long, force-release E so movement/sprint can't keep shooting
task.spawn(function()
	while ScriptAlive do
		task.wait(0.25)
		if holdingShot and activeHoldKey then
			-- watchdog is inside HoldKeyUntilGreen; extra belt-and-suspenders release spam on end
		end
	end
end)

-------------------------------------------------
-- Mobile
-------------------------------------------------
local mobileBtn, mobileConn = nil, nil
local function destroyMobileBtn()
	if mobileConn then
		pcall(function()
			mobileConn:Disconnect()
		end)
		mobileConn = nil
	end
	if mobileBtn then
		pcall(function()
			mobileBtn:Destroy()
		end)
		mobileBtn = nil
	end
end
local function createMobileBtn()
	local pg = LocalPlayer:FindFirstChild("PlayerGui")
	if not pg then
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "LucidShoot"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1000
	gui.IgnoreGuiInset = true
	gui.Parent = pg
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(98, 98)
	btn.Position = UDim2.new(1, -120, 1, -140)
	btn.BackgroundColor3 = Color3.fromRGB(30, 180, 90)
	btn.Text = "SHOOT"
	btn.TextColor3 = Color3.new(1, 1, 1)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 16
	btn.Parent = gui
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 12)
	mobileConn = btn.Activated:Connect(function()
		if Settings.AG_Enabled then
			task.spawn(function()
				doAutoGreen(Enum.KeyCode.E)
			end)
		end
	end)
	track(mobileConn)
	mobileBtn = gui
end

local function setMobileSupport(on)
	Settings.AG_Mobile = on and true or false
	destroyMobileBtn()
	if on then
		createMobileBtn()
	end
	applyFloatingTogglePolicy()
end

-------------------------------------------------
-- Forward decls
-------------------------------------------------
local setLogoSpoofEnabled, applyLogoSpoof, removeLogoBillboard
local setNameSpoofEnabled, applyNameSpoof
local applySavedClothing, restoreAllClothing

-------------------------------------------------
-- UI
-------------------------------------------------
local Window = Library:CreateWindow({
	Title = "Lucid",
	Center = true,
	AutoShow = true,
	Size = UDim2.fromOffset(760, 560),
	ShowFloatingToggle = false,
})

-- Force floating toggle hidden on load; only Mobile mode shows it
task.defer(function()
	setFloatingToggleVisible(false)
	for _ = 1, 30 do
		task.wait(0.1)
		if Settings.AG_Mobile then
			setFloatingToggleVisible(true)
			break
		end
		setFloatingToggleVisible(false)
		applyFloatingTogglePolicy()
	end
end)

local function leftBox(tab, name, icon)
	if tab.AddLeftGroupbox then
		return tab:AddLeftGroupbox(name, icon or "box")
	end
	return tab:AddGroupbox({ Column = 1, Name = name, IconName = icon or "box" })
end
local function rightBox(tab, name, icon)
	if tab.AddRightGroupbox then
		return tab:AddRightGroupbox(name, icon or "box")
	end
	return tab:AddGroupbox({ Column = 2, Name = name, IconName = icon or "box" })
end

local MainTab = Window:AddTab({ Name = "Auto Green", Icon = "crosshair", Section = "Main" })
local ShootSec = leftBox(MainTab, "Vertical Meter", "target")
ShootSec:AddToggle("AG_Enabled", {
	Text = "Enable Auto Green",
	Default = false,
	Callback = function(v)
		Settings.AG_Enabled = v
		if v then
			setOtherPlayersMeterBase(true)
			scanAndHideFuelGauges()
			setR2Sink(true) -- block native R2 shoot while AG is on
		else
			releaseShot()
			setR2Sink(false)
		end
	end,
})
ShootSec:AddToggle("NoMeter", {
	Text = "No Meter (self)",
	Default = false,
	Callback = function(v)
		setNoMeterEnabled(v)
	end,
})
ShootSec:AddToggle("AG_ControllerMode", {
	Text = "Controller Support",
	Default = true,
	Callback = function(v)
		Settings.AG_ControllerMode = v
	end,
})
ShootSec:AddToggle("AG_Mobile", {
	Text = "Mobile Mode",
	Default = false,
	Callback = function(v)
		setMobileSupport(v)
	end,
})


-------------------------------------------------
-- Spoofer tab
-------------------------------------------------
local SpoofTab = Window:AddTab({ Name = "Spoofer", Icon = "user", Section = "Main" })
local AttrSec = leftBox(SpoofTab, "Attributes", "shield")
AttrSec:AddToggle("MBPLUS", {
	Text = "MB Plus",
	Default = false,
	Callback = function(v)
		Settings.MBPLUS = v and true or false
		applyMBPLUS()
		notify("Spoofer", Settings.MBPLUS and "MB Plus on" or "MB Plus off", 2)
	end,
})
AttrSec:AddToggle("RepSpoof", {
	Text = "Rep Spoof",
	Default = false,
	Callback = function(v)
		Settings.RepSpoof = v and true or false
		applyRepSpoof()
		notify("Spoofer", Settings.RepSpoof and ("Rep " .. tostring(Settings.RepValue)) or "Rep spoof off", 2)
	end,
})
AttrSec:AddDropdown("RepValue", {
	Text = "Rep Rank",
	Values = REP_DROPDOWN,
	Default = REP_DROPDOWN[1],
	Callback = function(v)
		local text = type(v) == "table" and (v[1] or "") or tostring(v)
		local num = tonumber(string.match(text, "^(%d+)")) or 1
		Settings.RepValue = math.clamp(num, 1, 19)
		if Settings.RepSpoof then
			applyRepSpoof()
		end
	end,
})
AttrSec:AddButton({
	Text = "Force Re-Apply",
	Func = function()
		applyMBPLUS()
		applyRepSpoof()
		applyGreenFXAttrs()
		notify(
			"Spoofer",
			string.format("MBPlus=%s Rep=%s", tostring(getPlayerAttr("NT_MBPlus")), tostring(getPlayerAttr("NT_Rep"))),
			2
		)
	end,
})

local NameSec = leftBox(SpoofTab, "Name Spoof", "user")
NameSec:AddToggle("NameSpoof", {
	Text = "Name Spoof",
	Default = false,
	Callback = function(v)
		setNameSpoofEnabled(v)
	end,
})
NameSec:AddDropdown("NameSpoofMode", {
	Text = "Mode",
	Values = { "/Lucid", "Custom" },
	Default = "/Lucid",
	Callback = function(v)
		Settings.NameSpoofMode = type(v) == "table" and (v[1] or "/Lucid") or tostring(v)
		if Settings.NameSpoof then
			applyNameSpoof()
		end
	end,
})
NameSec:AddInput("NameSpoofCustom", {
	Text = "Custom Name",
	Default = "Lucid",
	Callback = function(v)
		Settings.NameSpoofCustom = tostring(v or "")
		if Settings.NameSpoof then
			applyNameSpoof()
		end
	end,
})

local LogoSec = rightBox(SpoofTab, "Logo Spoof", "image")
LogoSec:AddToggle("LogoSpoof", {
	Text = "Logo Spoof",
	Default = false,
	Callback = function(v)
		setLogoSpoofEnabled(v)
	end,
})
LogoSec:AddDropdown("LogoType", {
	Text = "Logo Type",
	Values = { "Content", "Developer", "Music", "GameMod" },
	Default = "Content",
	Callback = function(v)
		Settings.LogoType = type(v) == "table" and (v[1] or "Content") or tostring(v)
		if Settings.LogoSpoof then
			applyLogoSpoof(Settings.LogoType)
		end
	end,
})
LogoSec:AddButton({
	Text = "Apply Logo",
	Func = function()
		Settings.LogoSpoof = true
		applyLogoSpoof(Settings.LogoType)
	end,
})
LogoSec:AddButton({
	Text = "Remove Logo",
	Func = function()
		removeLogoBillboard()
	end,
})

local function getGreenEffectsRoot()
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local ge = assets and assets:FindFirstChild("GameEffects")
	return ge and ge:FindFirstChild("GreenEffects")
end

local function listChildNames(folder)
	local names = { "(none)" }
	if not folder then
		return names
	end
	for _, c in ipairs(folder:GetChildren()) do
		names[#names + 1] = c.Name
	end
	table.sort(names, function(a, b)
		if a == "(none)" then
			return true
		end
		if b == "(none)" then
			return false
		end
		return a < b
	end)
	return names
end

local greenFX = {
	GoalEffects = { "(none)" },
	HandEffects = { "(none)" },
	GreenSounds = { "(none)" },
	UnderFeet = { "(none)" },
	BallTrails = { "(none)" },
	OverHead = { "(none)" },
}

local function refreshGreenFXLists()
	local root = getGreenEffectsRoot()
	if not root then
		return
	end
	greenFX.GoalEffects = listChildNames(root:FindFirstChild("GoalEffects"))
	greenFX.HandEffects = listChildNames(root:FindFirstChild("HandEffects"))
	greenFX.GreenSounds = listChildNames(root:FindFirstChild("GreenSounds"))
	greenFX.UnderFeet = listChildNames(root:FindFirstChild("UnderFeet"))
	greenFX.BallTrails = listChildNames(root:FindFirstChild("BallTrails"))
	greenFX.OverHead = listChildNames(root:FindFirstChild("Over Head") or root:FindFirstChild("OverHead"))
end
refreshGreenFXLists()

local GreenSec = rightBox(SpoofTab, "Green FX Spoof", "sparkles")
GreenSec:AddDropdown("GreenGoal", {
	Text = "Green Goal",
	Values = greenFX.GoalEffects,
	Default = "(none)",
	Callback = function(v)
		Settings.GreenGoal = type(v) == "table" and (v[1] or "") or tostring(v)
		if Settings.GreenGoal ~= "(none)" then
			setPlayerAttr("GreenGoal", Settings.GreenGoal)
		end
	end,
})
GreenSec:AddDropdown("GreenHand", {
	Text = "Green Hand",
	Values = greenFX.HandEffects,
	Default = "(none)",
	Callback = function(v)
		Settings.GreenHand = type(v) == "table" and (v[1] or "") or tostring(v)
		if Settings.GreenHand ~= "(none)" then
			setPlayerAttr("GreenHand", Settings.GreenHand)
		end
	end,
})
GreenSec:AddDropdown("GreenSound", {
	Text = "Green Sound",
	Values = greenFX.GreenSounds,
	Default = "(none)",
	Callback = function(v)
		Settings.GreenSound = type(v) == "table" and (v[1] or "") or tostring(v)
		if Settings.GreenSound ~= "(none)" then
			setPlayerAttr("GreenSound", Settings.GreenSound)
		end
	end,
})
GreenSec:AddDropdown("GreenFeet", {
	Text = "Green Feet",
	Values = greenFX.UnderFeet,
	Default = "(none)",
	Callback = function(v)
		Settings.GreenFeet = type(v) == "table" and (v[1] or "") or tostring(v)
		if Settings.GreenFeet ~= "(none)" then
			setPlayerAttr("GreenFeet", Settings.GreenFeet)
		end
	end,
})
GreenSec:AddDropdown("BallTrail", {
	Text = "Ball Trail",
	Values = greenFX.BallTrails,
	Default = "(none)",
	Callback = function(v)
		Settings.BallTrail = type(v) == "table" and (v[1] or "") or tostring(v)
		if Settings.BallTrail ~= "(none)" then
			setPlayerAttr("BallTrail", Settings.BallTrail)
		end
	end,
})
GreenSec:AddDropdown("GreenOverHead", {
	Text = "Over Head",
	Values = greenFX.OverHead,
	Default = "(none)",
	Callback = function(v)
		Settings.GreenOverHead = type(v) == "table" and (v[1] or "") or tostring(v)
		if Settings.GreenOverHead ~= "(none)" then
			setPlayerAttr("GreenOverHead", Settings.GreenOverHead)
		end
	end,
})
GreenSec:AddButton({
	Text = "Refresh Green FX",
	Func = function()
		refreshGreenFXLists()
		notify("Green FX", "Refreshed", 1)
	end,
})
GreenSec:AddButton({
	Text = "Apply Green FX",
	Func = function()
		applyGreenFXAttrs()
		notify("Green FX", "Applied", 2)
	end,
})

-------------------------------------------------
-- Clothing
-------------------------------------------------
local function getClothesRoot()
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local appearence = assets and assets:FindFirstChild("Appearence")
	return appearence and appearence:FindFirstChild("Clothes")
end

local function classifyClothingName(name)
	local n = string.lower(name or "")
	if n:find("jacket") or n:find("coat") then
		return "Jackets"
	end
	if n:find("kick") or n:find("shoe") then
		return "Kicks"
	end
	if n:find("pant") or n:find("sweat") or n:find("jean") or n:find("short") then
		return "Pants"
	end
	if n:find("shirt") or n:find("sweater") or n:find("hoodie") or n:find("jersey") or n:find("tee") or n:find("top") then
		return "Shirts"
	end
	if n:find("mascot") then
		return "Mascot"
	end
	if n:find("hat") or n:find("acc") or n:find("chain") or n:find("glass") or n:find("mask") or n:find("band") or n:find("watch") or n:find("bag") then
		return "Accessories"
	end
	return "Other"
end

local originalMeshStates = {}
local hiddenHairBeard = {}

local function saveMeshState(part)
	if not part or originalMeshStates[part] then
		return
	end
	if not (part:IsA("MeshPart") or part:IsA("BasePart")) then
		return
	end
	-- Clone SurfaceAppearance NOW — a live reference is destroyed on apply and can't be restored
	local saClone = nil
	local sa = part:FindFirstChildOfClass("SurfaceAppearance")
	if sa then
		local ok, c = pcall(function()
			return sa:Clone()
		end)
		if ok then
			saClone = c
		end
	end
	local matVar = nil
	pcall(function()
		matVar = part.MaterialVariant
	end)
	originalMeshStates[part] = {
		MeshId = part:IsA("MeshPart") and part.MeshId or nil,
		TextureID = part:IsA("MeshPart") and part.TextureID or nil,
		Size = part.Size,
		Transparency = part.Transparency,
		Color = part.Color,
		Material = part.Material,
		MaterialVariant = matVar,
		Reflectance = part.Reflectance,
		SA = saClone, -- independent clone for restore
	}
end

local function hideShirtPantsHandles()
	local dest = getWorldPlayer()
	if not dest then
		return
	end
	-- Only clothing containers — never CORE body / Skin
	for _, clothName in ipairs({ "Pants", "Shirt", "Jersey", "Jacket", "Hoodie", "Top" }) do
		local cloth = dest:FindFirstChild(clothName)
		if cloth and not CORE_BODY_NAMES[cloth.Name] then
			for _, handle in ipairs(cloth:GetDescendants()) do
				if handle:IsA("BasePart") then
					-- skip any part that is a real body mesh
					if CORE_BODY_NAMES[handle.Name] or handle:GetAttribute("LucidMascotPart") then
						-- keep visible
					else
						saveMeshState(handle)
						pcall(function()
							handle:SetAttribute("LucidHidden", true)
							handle.Transparency = 1
							handle.LocalTransparencyModifier = 0
						end)
					end
				end
			end
		end
	end
end

local function stashHairBeard()
	local dest = getWorldPlayer()
	if not dest then
		return
	end
	for _, name in ipairs({ "Hair", "Beard" }) do
		local inst = dest:FindFirstChild(name)
		if inst and not hiddenHairBeard[name] then
			hiddenHairBeard[name] = { inst = inst, parent = inst.Parent }
			pcall(function()
				inst.Parent = nil
			end)
		end
	end
end

local function restoreHairBeard()
	for name, data in pairs(hiddenHairBeard) do
		pcall(function()
			if data.inst and data.parent then
				data.inst.Parent = data.parent
			end
		end)
		hiddenHairBeard[name] = nil
	end
end

local function restoreMeshStates()
	mascotOpaqueActive = false
	pcall(function()
		if clearTorsoLocks then
			clearTorsoLocks()
		end
	end)
	local n = 0
	for part, state in pairs(originalMeshStates) do
		if part and part.Parent then
			pcall(function()
				-- Always restore core mesh + size first so torso/clothing fit again
				if state.MeshId ~= nil and part:IsA("MeshPart") then
					part.MeshId = state.MeshId
				end
				if state.TextureID ~= nil and part:IsA("MeshPart") then
					part.TextureID = state.TextureID
				end
				if state.Size then
					part.Size = state.Size
					-- Keep OriginalSize in sync so game scale systems do not re-stretch
					local os = part:FindFirstChild("OriginalSize")
					if os and os:IsA("Vector3Value") then
						os.Value = state.Size
					end
					part:SetAttribute("LucidKeepOS", nil)
				end
				if state.Color then
					part.Color = state.Color -- skintone
				end
				if state.Material then
					part.Material = state.Material
				end
				if state.MaterialVariant ~= nil then
					pcall(function()
						part.MaterialVariant = state.MaterialVariant
					end)
				end
				if state.Reflectance ~= nil then
					part.Reflectance = state.Reflectance
				end
				part.Transparency = state.Transparency or 0
				pcall(function()
					part.LocalTransparencyModifier = 0
				end)
				part:SetAttribute("LucidMascotPart", nil)
				part:SetAttribute("LucidKeepOS", nil)
				-- strip applied SA / lucid visual children
				for _, ch in ipairs(part:GetChildren()) do
					if ch:GetAttribute("LucidClothing") then
						ch:Destroy()
					elseif ch:IsA("SurfaceAppearance") then
						ch:Destroy()
					end
				end
				if state.SA then
					local ok, clone = pcall(function()
						return state.SA:Clone()
					end)
					if ok and clone then
						clone.Parent = part
					end
				end
			end)
			n += 1
		end
	end
	originalMeshStates = {}
	return n
end

local KEEP_CHILD_CLASSES = {
	SurfaceAppearance = true,
	WrapLayer = true,
	WrapTarget = true,
	Attachment = true,
	StringValue = true,
	NumberValue = true,
	BoolValue = true,
	Vector3Value = true,
	Color3Value = true,
	ObjectValue = true,
}

local mascotCache = {}

-- Explicit limited-time Christmas mascot paths (names do not contain "mascot")
local EXTRA_MASCOT_NAMES = {
	"Gingerbread Man",
	"Krampus",
	"Rollerskating Santa",
}
local EXTRA_MASCOT_PATHS = {
	{ "Flex", "Limited Time", "Christmas", "Mascots", "Gingerbread Man" },
	{ "Flex", "Limited Time", "Christmas", "Mascots", "Krampus" },
	{ "Flex", "Limited Time", "Christmas", "Mascots", "Rollerskating Santa" },
}

local function resolveClothesPath(segments)
	local node = getClothesRoot()
	if not node then
		return nil
	end
	for _, name in ipairs(segments) do
		-- case-insensitive child lookup
		local nextNode = node:FindFirstChild(name)
		if not nextNode then
			local want = string.lower(name)
			for _, ch in ipairs(node:GetChildren()) do
				if string.lower(ch.Name) == want then
					nextNode = ch
					break
				end
			end
		end
		node = nextNode
		if not node then
			return nil
		end
	end
	return node
end

local function addMascotToCache(item, seen)
	if not item then
		return
	end
	-- Accept Model OR Folder that contains MeshParts
	local isContainer = item:IsA("Model") or item:IsA("Folder")
	if not isContainer then
		return
	end
	if seen[item] or seen[item.Name] then
		return
	end
	local hasMesh = item:IsA("Model")
	if not hasMesh then
		for _, d in ipairs(item:GetDescendants()) do
			if d:IsA("MeshPart") then
				hasMesh = true
				break
			end
		end
	end
	if not hasMesh then
		return
	end
	seen[item] = true
	seen[item.Name] = true
	mascotCache[#mascotCache + 1] = item
end

local function scanMascots()
	mascotCache = {}
	local seen = {}
	local root = getClothesRoot()
	if not root then
		return {}
	end

	-- 1) Any model whose name contains "mascot"
	for _, item in ipairs(root:GetDescendants()) do
		if item:IsA("Model") and string.lower(item.Name):find("mascot", 1, true) then
			addMascotToCache(item, seen)
		end
	end

	-- 2) Everything under any folder named "Mascots" (Christmas etc.)
	for _, folder in ipairs(root:GetDescendants()) do
		if (folder:IsA("Folder") or folder:IsA("Model")) and string.lower(folder.Name) == "mascots" then
			for _, child in ipairs(folder:GetChildren()) do
				addMascotToCache(child, seen)
			end
		end
	end

	-- 3) Explicit Christmas paths
	for _, segs in ipairs(EXTRA_MASCOT_PATHS) do
		local model = resolveClothesPath(segs)
		if model then
			addMascotToCache(model, seen)
		end
	end

	-- 4) Deep name search for Christmas mascots (path may differ per update)
	for _, wantName in ipairs(EXTRA_MASCOT_NAMES) do
		local wantLower = string.lower(wantName)
		for _, d in ipairs(root:GetDescendants()) do
			if string.lower(d.Name) == wantLower then
				addMascotToCache(d, seen)
			end
		end
	end

	table.sort(mascotCache, function(a, b)
		return tostring(a.Name) < tostring(b.Name)
	end)
	return mascotCache
end

-- Body-part name aliases so mascot catalogs map onto R6 / R15 / custom rigs
local BODY_NAME_ALIASES = {
	torso = { "Torso", "UpperTorso", "LowerTorso", "Body", "Chest" },
	uppertorso = { "UpperTorso", "Torso", "Body" },
	lowertorso = { "LowerTorso", "Torso", "Body" },
	body = { "Body", "Torso", "UpperTorso" },
	head = { "Head" },
	leftarm = { "LeftArm", "LeftUpperArm", "LeftLowerArm", "LeftHand" },
	rightarm = { "RightArm", "RightUpperArm", "RightLowerArm", "RightHand" },
	leftleg = { "LeftLeg", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" },
	rightleg = { "RightLeg", "RightUpperLeg", "RightLowerLeg", "RightFoot" },
}

local function normalizePartKey(name)
	return string.lower(tostring(name or "")):gsub("%s+", ""):gsub("_", "")
end

local function findDestTargets(dest, srcName)
	local found = {}
	local seen = {}
	local function add(inst)
		if inst and inst:IsA("MeshPart") and not seen[inst] then
			seen[inst] = true
			found[#found + 1] = inst
		end
	end
	-- exact name first
	add(dest:FindFirstChild(srcName, true))
	local key = normalizePartKey(srcName)
	local aliases = BODY_NAME_ALIASES[key]
	if aliases then
		for _, alias in ipairs(aliases) do
			add(dest:FindFirstChild(alias, true))
		end
	end
	-- fuzzy contains match for compound names (e.g. "GingerbreadTorso")
	if #found == 0 then
		for _, d in ipairs(dest:GetDescendants()) do
			if d:IsA("MeshPart") then
				local dn = normalizePartKey(d.Name)
				if dn == key or (key ~= "" and (string.find(dn, key, 1, true) or string.find(key, dn, 1, true))) then
					add(d)
				end
			end
		end
	end
	return found
end

local CORE_BODY_NAMES = {
	Head = true,
	Torso = true,
	UpperTorso = true,
	LowerTorso = true,
	Body = true,
	Skin = true,
	Face = true,
	Chest = true,
	LeftArm = true,
	RightArm = true,
	LeftLeg = true,
	RightLeg = true,
	LeftUpperArm = true,
	LeftLowerArm = true,
	LeftHand = true,
	RightUpperArm = true,
	RightLowerArm = true,
	RightHand = true,
	LeftUpperLeg = true,
	LeftLowerLeg = true,
	LeftFoot = true,
	RightUpperLeg = true,
	RightLowerLeg = true,
	RightFoot = true,
}

local function snapshotBodySizes(dest)
	local sizes = {}
	if not dest then
		return sizes
	end
	for _, d in ipairs(dest:GetDescendants()) do
		if d:IsA("MeshPart") then
			sizes[d] = d.Size
			local os = d:FindFirstChild("OriginalSize")
			if os and os:IsA("Vector3Value") then
				sizes[d] = sizes[d] -- size is live scale; keep OriginalSize separate via attribute
				d:SetAttribute("LucidKeepOS", os.Value)
			end
		end
	end
	return sizes
end

local function forceFitSize(part, sizeMap)
	if not part or not part:IsA("BasePart") then
		return
	end
	local sz = sizeMap and sizeMap[part]
	if not sz then
		local st = originalMeshStates[part]
		sz = st and st.Size
	end
	if sz then
		pcall(function()
			part.Size = sz
			local os = part:FindFirstChild("OriginalSize")
			local keepOS = part:GetAttribute("LucidKeepOS")
			if os and os:IsA("Vector3Value") and keepOS then
				os.Value = keepOS
			end
		end)
	end
end

local function forceBodyOpaque(dest)
	if not dest then
		return
	end
	for _, d in ipairs(dest:GetDescendants()) do
		if d:IsA("BasePart") then
			local isBody = CORE_BODY_NAMES[d.Name] or d:GetAttribute("LucidMascotPart") == true
			if isBody then
				pcall(function()
					d.Transparency = 0
					d.LocalTransparencyModifier = 0
					-- never leave mascot body fully see-through
					if d.Transparency ~= 0 then
						d.Transparency = 0
					end
				end)
			end
		end
	end
end

-- Continuous opacity watchdog while a mascot is equipped
local mascotOpaqueActive = false
task.spawn(function()
	while ScriptAlive do
		task.wait(0.2)
		if mascotOpaqueActive then
			local dest = getWorldPlayer()
			if dest then
				forceBodyOpaque(dest)
			end
		end
	end
end)

--[[
	Fit mascot mesh onto player part at ANY character scale.
	Size always comes from a pre-apply snapshot of the player's body.
]]
local function copyPartVisuals(srcPart, target, sizeMap)
	if not srcPart or not target then
		return false
	end
	if not (srcPart:IsA("MeshPart") and target:IsA("MeshPart")) then
		return false
	end

	saveMeshState(target)
	target:SetAttribute("LucidMascotPart", true)

	local keepSize = (sizeMap and sizeMap[target]) or target.Size
	local keepOS = target:GetAttribute("LucidKeepOS")
	if not keepOS then
		local os = target:FindFirstChild("OriginalSize")
		if os and os:IsA("Vector3Value") then
			keepOS = os.Value
			target:SetAttribute("LucidKeepOS", keepOS)
		end
	end

	pcall(function()
		target.MeshId = srcPart.MeshId
		if srcPart.TextureID and srcPart.TextureID ~= "" then
			target.TextureID = srcPart.TextureID
		else
			-- clear stale texture so SA can drive look
			target.TextureID = ""
		end
		target.Size = keepSize
		target.Transparency = 0
		target.LocalTransparencyModifier = 0
		target.Color = srcPart.Color
		target.Material = srcPart.Material
		pcall(function()
			if srcPart.MaterialVariant then
				target.MaterialVariant = srcPart.MaterialVariant
			end
		end)
	end)

	-- Replace SurfaceAppearance
	local oldSA = target:FindFirstChildOfClass("SurfaceAppearance")
	if oldSA then
		pcall(function()
			oldSA:Destroy()
		end)
	end
	local srcSA = srcPart:FindFirstChildOfClass("SurfaceAppearance")
	if srcSA then
		local c = srcSA:Clone()
		c:SetAttribute("LucidClothing", true)
		c.Parent = target
	end

	-- Wraps only (no attachments)
	for _, child in ipairs(srcPart:GetChildren()) do
		local cls = child.ClassName
		if cls == "SurfaceAppearance" or string.find(cls, "Wrap", 1, true) then
			local existing = target:FindFirstChild(child.Name)
			if existing and (existing:GetAttribute("LucidClothing") or existing:IsA("SurfaceAppearance") or string.find(tostring(existing.ClassName), "Wrap", 1, true)) then
				pcall(function()
					existing:Destroy()
				end)
			end
			local ok, copy = pcall(function()
				return child:Clone()
			end)
			if ok and copy then
				copy:SetAttribute("LucidClothing", true)
				copy.Parent = target
			end
		end
	end

	forceFitSize(target, sizeMap)
	pcall(function()
		target.Transparency = 0
		target.LocalTransparencyModifier = 0
		target.Size = keepSize
		if keepOS then
			local os = target:FindFirstChild("OriginalSize")
			if os and os:IsA("Vector3Value") then
				os.Value = keepOS
			end
		end
	end)

	return true
end

-- Strip prefix like "Gingerbread", "Krampus", "Santa" from part names for matching
local function stripMascotPrefix(name)
	local n = tostring(name or "")
	n = n:gsub("^[Gg]ingerbread%s*", "")
	n = n:gsub("^[Kk]rampus%s*", "")
	n = n:gsub("^[Rr]ollerskating%s*", "")
	n = n:gsub("^[Ss]anta%s*", "")
	n = n:gsub("^[%s%-_]+", "")
	return n ~= "" and n or tostring(name)
end

local torsoLockConns = {}
local function clearTorsoLocks()
	for _, c in pairs(torsoLockConns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(torsoLockConns)
end

local function lockBodyOpaque(dest)
	clearTorsoLocks()
	if not dest then
		return
	end
	for _, d in ipairs(dest:GetDescendants()) do
		if d:IsA("BasePart") and (CORE_BODY_NAMES[d.Name] or d:GetAttribute("LucidMascotPart")) then
			pcall(function()
				d.Transparency = 0
				d.LocalTransparencyModifier = 0
			end)
			local c1 = d:GetPropertyChangedSignal("Transparency"):Connect(function()
				if mascotOpaqueActive and d.Parent and d.Transparency ~= 0 then
					d.Transparency = 0
				end
			end)
			local c2 = d:GetPropertyChangedSignal("LocalTransparencyModifier"):Connect(function()
				if mascotOpaqueActive and d.Parent and d.LocalTransparencyModifier ~= 0 then
					d.LocalTransparencyModifier = 0
				end
			end)
			torsoLockConns[#torsoLockConns + 1] = c1
			torsoLockConns[#torsoLockConns + 1] = c2
			track(c1)
			track(c2)
		end
	end
end

local function applyMascotModel(mascotModel)
	local dest = getWorldPlayer()
	if not dest then
		return false, "No character"
	end
	if not mascotModel then
		return false, "No mascot"
	end

	clearTorsoLocks()

	-- Restore previous mascot before applying a new one
	pcall(restoreMeshStates)
	pcall(restoreHairBeard)
	pcall(function()
		for _, clothName in ipairs({ "Pants", "Shirt" }) do
			local cloth = dest:FindFirstChild(clothName)
			local handle = cloth and cloth:FindFirstChild("Handle")
			if handle and handle:IsA("BasePart") and handle.Parent == cloth then
				handle.Transparency = 0
			end
		end
	end)

	local sizeMap = snapshotBodySizes(dest)
	local applied, seen = 0, {}

	local function tryMap(srcPart)
		if not srcPart:IsA("MeshPart") then
			return
		end
		local namesToTry = { srcPart.Name, stripMascotPrefix(srcPart.Name) }
		for _, tryName in ipairs(namesToTry) do
			local targets = findDestTargets(dest, tryName)
			for _, target in ipairs(targets) do
				if not seen[target] then
					if copyPartVisuals(srcPart, target, sizeMap) then
						seen[target] = true
						applied += 1
					end
				end
			end
		end
	end

	for _, srcPart in ipairs(mascotModel:GetDescendants()) do
		tryMap(srcPart)
	end

	-- Fallback: if almost nothing matched, map by order of core body MeshParts
	if applied < 2 then
		local srcMeshes, dstMeshes = {}, {}
		for _, s in ipairs(mascotModel:GetDescendants()) do
			if s:IsA("MeshPart") then
				srcMeshes[#srcMeshes + 1] = s
			end
		end
		for _, name in ipairs({
			"Head", "UpperTorso", "LowerTorso", "Torso", "Body",
			"LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm",
			"LeftHand", "RightHand", "LeftUpperLeg", "RightUpperLeg",
			"LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot",
			"LeftArm", "RightArm", "LeftLeg", "RightLeg",
		}) do
			local p = dest:FindFirstChild(name, true)
			if p and p:IsA("MeshPart") and not seen[p] then
				dstMeshes[#dstMeshes + 1] = p
			end
		end
		local n = math.min(#srcMeshes, #dstMeshes)
		for i = 1, n do
			if copyPartVisuals(srcMeshes[i], dstMeshes[i], sizeMap) then
				seen[dstMeshes[i]] = true
				applied += 1
			end
		end
	end

	for target in pairs(seen) do
		if target and target.Parent then
			forceFitSize(target, sizeMap)
			pcall(function()
				target.Transparency = 0
				target.LocalTransparencyModifier = 0
			end)
		end
	end
	forceBodyOpaque(dest)

	-- Hide clothing layers AFTER body is opaque so torso never sits at Transparency 1
	hideShirtPantsHandles()
	stashHairBeard()

	-- Re-assert body visibility (game often flashes clothing hide onto body for a frame)
	mascotOpaqueActive = true
	forceBodyOpaque(dest)
	lockBodyOpaque(dest)
	for target in pairs(seen) do
		if target and target.Parent then
			forceFitSize(target, sizeMap)
			pcall(function()
				target.Transparency = 0
				target.LocalTransparencyModifier = 0
			end)
		end
	end

	Settings.SelectedMascot = mascotModel.Name
	mascotOpaqueActive = applied > 0
	if applied > 0 then
		pcall(markClothesApplied)
	end
	-- Keep forcing opaque longer — game systems re-hide torso/arms briefly after apply
	task.spawn(function()
		for _ = 1, 40 do
			if not ScriptAlive or not mascotOpaqueActive then
				break
			end
			forceBodyOpaque(dest)
			task.wait(0.05)
		end
	end)
	return applied > 0, applied .. " parts fitted"
end

local catalog = { Shirts = {}, Pants = {}, Jackets = {}, Kicks = {}, Accessories = {} }
local function addCatalog(kind, displayName, model)
	local list = catalog[kind]
	if not list then
		return
	end
	for _, e in ipairs(list) do
		if e.name == displayName then
			return
		end
	end
	list[#list + 1] = { name = displayName, model = model }
end

local function scanClothingCatalog()
	catalog = { Shirts = {}, Pants = {}, Jackets = {}, Kicks = {}, Accessories = {} }
	local root = getClothesRoot()
	if not root then
		return catalog
	end
	for _, child in ipairs(root:GetChildren()) do
		if child.Name == "Kicks" then
			for _, brand in ipairs(child:GetChildren()) do
				for _, style in ipairs(brand:GetChildren()) do
					if style:FindFirstChild("Left") or style:FindFirstChild("Right") then
						addCatalog("Kicks", brand.Name .. " / " .. style.Name, style)
					else
						for _, sub in ipairs(style:GetChildren()) do
							if sub:FindFirstChild("Left") or sub:FindFirstChild("Right") then
								addCatalog("Kicks", brand.Name .. " / " .. style.Name .. " / " .. sub.Name, sub)
							end
						end
					end
				end
			end
		else
			local kind = classifyClothingName(child.Name)
			if kind == "Other" then
				kind = "Accessories"
			end
			if kind ~= "Mascot" then
				addCatalog(kind, child.Name, child)
				for _, d in ipairs(child:GetDescendants()) do
					if d:IsA("Model") or d:IsA("Accessory") then
						local dk = classifyClothingName(d.Name)
						if dk == "Other" then
							dk = kind
						end
						if dk ~= "Mascot" then
							addCatalog(dk, child.Name .. " / " .. d.Name, d)
						end
					end
				end
			end
		end
	end
	for _, key in ipairs({ "Shirts", "Pants", "Jackets", "Kicks", "Accessories" }) do
		table.sort(catalog[key], function(a, b)
			return a.name < b.name
		end)
	end
	return catalog
end

local function namesOf(list)
	local out = { "(none)" }
	for _, e in ipairs(list) do
		out[#out + 1] = e.name
	end
	return out
end
local function namesOfMulti(list)
	local out = {}
	for _, e in ipairs(list) do
		out[#out + 1] = e.name
	end
	if #out == 0 then
		out[1] = "(none)"
	end
	return out
end
local function findInCatalog(list, name)
	if not name or name == "" or name == "(none)" then
		return nil
	end
	for _, e in ipairs(list) do
		if e.name == name then
			return e.model
		end
	end
	return nil
end

local function copyVisualChildren(srcParent, dstParent)
	if not srcParent or not dstParent then
		return 0
	end
	local n = 0
	for _, child in ipairs(srcParent:GetChildren()) do
		local cls = child.ClassName
		if KEEP_CHILD_CLASSES[cls] or child:IsA("SurfaceAppearance") or string.find(cls, "Wrap", 1, true) then
			local existing = dstParent:FindFirstChild(child.Name)
			if existing and (existing:GetAttribute("LucidClothing") or existing:IsA("SurfaceAppearance") or string.find(existing.ClassName, "Wrap", 1, true)) then
				if existing:GetAttribute("LucidClothing") or existing:IsA("SurfaceAppearance") then
					existing:Destroy()
				end
			end
			local ok, copy = pcall(function()
				return child:Clone()
			end)
			if ok and copy then
				copy:SetAttribute("LucidClothing", true)
				copy.Parent = dstParent
				n += 1
			end
		end
	end
	return n
end

--[[
	applyMeshOnto
	copySize:
	  true  = force source Size (accessories / kicks)
	  false = keep destination Size (shirts / hoodies / pants — keeps scale + animation)
	  nil   = keep dest Size (safe default for body clothing)
]]
local function applyMeshOnto(dstMesh, srcMesh, copySize)
	if not dstMesh or not srcMesh then
		return false
	end
	if not (dstMesh:IsA("BasePart") and srcMesh:IsA("BasePart")) then
		return false
	end
	saveMeshState(dstMesh)
	pcall(function()
		if dstMesh:IsA("MeshPart") and srcMesh:IsA("MeshPart") then
			dstMesh.MeshId = srcMesh.MeshId
			if srcMesh.TextureID and srcMesh.TextureID ~= "" then
				dstMesh.TextureID = srcMesh.TextureID
			end
		end
		-- Only overwrite Size when explicitly requested (kicks/accessories).
		-- Body clothing keeps the player's scaled Size so joints/animation stay correct.
		if copySize == true then
			dstMesh.Size = srcMesh.Size
		end
		dstMesh.Transparency = 0
		dstMesh.LocalTransparencyModifier = 0
		dstMesh.Color = srcMesh.Color
		dstMesh.Material = srcMesh.Material
		pcall(function()
			if srcMesh.MaterialVariant then
				dstMesh.MaterialVariant = srcMesh.MaterialVariant
			end
		end)
	end)
	-- OriginalSize: keep dest scale ratio when not forcing size
	pcall(function()
		local srcOS = srcMesh:FindFirstChild("OriginalSize")
		local dstOS = dstMesh:FindFirstChild("OriginalSize")
		if copySize == true then
			if srcOS and dstOS and srcOS:IsA("Vector3Value") and dstOS:IsA("Vector3Value") then
				dstOS.Value = srcOS.Value
			elseif srcOS and srcOS:IsA("Vector3Value") and not dstOS then
				local v = srcOS:Clone()
				v:SetAttribute("LucidClothing", true)
				v.Parent = dstMesh
			end
		end
	end)
	-- Replace SurfaceAppearance fully
	local oldSA = dstMesh:FindFirstChildOfClass("SurfaceAppearance")
	if oldSA then
		oldSA:Destroy()
	end
	local srcSA = srcMesh:FindFirstChildOfClass("SurfaceAppearance")
	if srcSA then
		local c = srcSA:Clone()
		c:SetAttribute("LucidClothing", true)
		c.Parent = dstMesh
	end
	-- Wraps + visual children (critical for hoodies/shirts deformation)
	copyVisualChildren(srcMesh, dstMesh)
	return true
end

local function findSourceHandle(sourceModel)
	if not sourceModel then
		return nil
	end
	return sourceModel:FindFirstChild("Handle") or sourceModel:FindFirstChildWhichIsA("MeshPart", true)
end


-- Full slot backups so Restore All returns exact original clothing
local clothingSlotBackups = {} -- slotName -> clone of original slot instance
local clothingSlotCreated = {} -- slotName -> true if we created the slot from catalog

local function backupClothingSlot(slotName, slot)
	if not slot or clothingSlotBackups[slotName] then
		return
	end
	pcall(function()
		local clone = slot:Clone()
		clone.Name = slot.Name
		clothingSlotBackups[slotName] = clone
	end)
end

local function restoreClothingSlotFromBackup(slotName)
	local dest = getWorldPlayer()
	if not dest then
		return false
	end
	-- If we created this slot from catalog, just remove it
	if clothingSlotCreated and clothingSlotCreated[slotName] then
		pcall(function()
			local existing = dest:FindFirstChild(slotName)
			if existing and existing:GetAttribute("LucidCreatedSlot") then
				existing:Destroy()
			elseif existing then
				existing:Destroy()
			end
		end)
		clothingSlotCreated[slotName] = nil
		clothingSlotBackups[slotName] = nil
		return true
	end
	local backup = clothingSlotBackups[slotName]
	if not backup then
		return false
	end
	pcall(function()
		-- Remove any current slot (including LucidCreated)
		for _, child in ipairs(dest:GetChildren()) do
			if child.Name == slotName or (slotName == "Shirt" and (child.Name == "Jersey" or child.Name == "Top")) then
				if child:GetAttribute("LucidCreatedSlot") or clothingSlotBackups[slotName] then
					-- only remove the clothing slot we manage
				end
			end
		end
		local existing = dest:FindFirstChild(slotName)
		if existing then
			existing:Destroy()
		end
		local fresh = backup:Clone()
		fresh.Parent = dest
		for _, d in ipairs(fresh:GetDescendants()) do
			if d:IsA("BasePart") then
				d.Transparency = 0
				d.LocalTransparencyModifier = 0
				d:SetAttribute("LucidHidden", nil)
			end
			-- rebind motors to current root
			if d:IsA("Motor6D") or d:IsA("Weld") then
				local root = dest:FindFirstChild("RootPart") or dest:FindFirstChild("HumanoidRootPart") or dest.PrimaryPart
				if root and d.Part0 and not d.Part0:IsDescendantOf(fresh) then
					d.Part0 = root
				end
			end
		end
	end)
	return true
end

local function ensureClothingSlot(dest, slotName, sourceModel)
	local slot = dest:FindFirstChild(slotName)
	if not slot then
		slot = dest:FindFirstChild(slotName, true)
	end
	-- Alternate names some builds use
	if not slot and slotName == "Shirt" then
		for _, n in ipairs({ "Jersey", "Top", "Hoodie", "shirt" }) do
			slot = dest:FindFirstChild(n)
			if slot then
				break
			end
		end
	end
	if not slot and slotName == "Pants" then
		for _, n in ipairs({ "Shorts", "Bottom", "pants" }) do
			slot = dest:FindFirstChild(n)
			if slot then
				break
			end
		end
	end
	if slot then
		return slot, false
	end
	-- No shirt/pants on player — clone catalog model onto character
	if not sourceModel then
		return nil, false
	end
	local ok, clone = pcall(function()
		return sourceModel:Clone()
	end)
	if not ok or not clone then
		return nil, false
	end
	clone.Name = slotName
	clone:SetAttribute("LucidCreatedSlot", true)
	local root = dest:FindFirstChild("RootPart")
		or dest:FindFirstChild("HumanoidRootPart")
		or dest.PrimaryPart
	pcall(function()
		for _, m in ipairs(clone:GetDescendants()) do
			if m:IsA("Motor6D") or m:IsA("Weld") or m:IsA("WeldConstraint") then
				-- Rebind Part0 to character root when it pointed outside the clone
				if root and (not m.Part0 or not m.Part0:IsDescendantOf(clone)) then
					m.Part0 = root
				end
			end
		end
	end)
	clone.Parent = dest
	clothingSlotCreated[slotName] = true
	return clone, true
end

local function applyClothingToSlot(slotName, sourceModel)
	local dest = getWorldPlayer()
	if not dest or not sourceModel then
		return false, "Missing"
	end
	local slot, created = ensureClothingSlot(dest, slotName, sourceModel)
	if not slot then
		return false, "No " .. slotName .. " on player and could not create"
	end

	-- Snapshot original slot once (skip if we just created it — restore will delete)
	if not created then
		backupClothingSlot(slotName, slot)
	end

	local dstHandle = slot:FindFirstChild("Handle") or slot:FindFirstChildWhichIsA("MeshPart", true)
	local srcHandle = findSourceHandle(sourceModel)
	local applied = 0

	-- Body clothing: keep player Size so fit / animation stay correct
	local forceSize = false
	local keepSize = dstHandle and dstHandle.Size or nil

	if dstHandle and srcHandle then
		if applyMeshOnto(dstHandle, srcHandle, forceSize) then
			applied = applied + 1
			if keepSize then
				pcall(function()
					dstHandle.Size = keepSize
					local os = dstHandle:FindFirstChild("OriginalSize")
					if os and os:IsA("Vector3Value") then
						os.Value = keepSize
					end
				end)
			end
		end
		applied += copyVisualChildren(srcHandle, dstHandle)
		applied += copyVisualChildren(sourceModel, slot)
	end

	-- Multi-part hoodies/shirts: match every MeshPart by name under the slot + character
	for _, srcPart in ipairs(sourceModel:GetDescendants()) do
		if srcPart:IsA("MeshPart") then
			local target = slot:FindFirstChild(srcPart.Name, true) or dest:FindFirstChild(srcPart.Name, true)
			if target and target:IsA("MeshPart") and target ~= dstHandle then
				if applyMeshOnto(target, srcPart, forceSize) then
					applied += 1
				end
			end
		end
	end

	-- Always show applied clothing
	pcall(function()
		for _, part in ipairs(slot:GetDescendants()) do
			if part:IsA("BasePart") then
				part.Transparency = 0
				part.LocalTransparencyModifier = 0
				part:SetAttribute("LucidHidden", nil)
			end
		end
		if dstHandle and keepSize then
			dstHandle.Size = keepSize
			local os = dstHandle:FindFirstChild("OriginalSize")
			if os and os:IsA("Vector3Value") then
				os.Value = keepSize
			end
		end
	end)

	if applied > 0 then
		pcall(markClothesApplied)
	end
	return applied > 0, string.format("%s: %d", slotName, applied)
end

local function applyAccessoryVisual(src)
	local dest = getWorldPlayer()
	if not dest or not src then
		return false, "Missing"
	end
	local applied = 0
	for _, srcPart in ipairs(src:GetDescendants()) do
		if srcPart:IsA("MeshPart") then
			local target = dest:FindFirstChild(srcPart.Name, true)
			if target and target:IsA("MeshPart") then
				if applyMeshOnto(target, srcPart, true) then
					applied += 1
				end
			end
		end
	end
	local existing = dest:FindFirstChild(src.Name)
	local srcHandle = findSourceHandle(src)
	if existing and srcHandle then
		local dstHandle = existing:FindFirstChild("Handle") or existing:FindFirstChildWhichIsA("MeshPart", true)
		if dstHandle and applyMeshOnto(dstHandle, srcHandle, true) then
			applied += 1
		end
		applied += copyVisualChildren(src, existing)
	end
	return applied > 0, applied .. " accessory meshes"
end

local function applyKicksModel(kicksModel)
	local destKick = getWorldPlayer()
	if destKick then
		local ls = destKick:FindFirstChild("localplayerLShoe") or destKick:FindFirstChild("LShoe")
		local rs = destKick:FindFirstChild("localplayerRShoe") or destKick:FindFirstChild("RShoe")
		if ls then backupClothingSlot("LShoe", ls) end
		if rs then backupClothingSlot("RShoe", rs) end
	end
	local dest = getWorldPlayer()
	if not dest or not kicksModel then
		return false, "Missing"
	end
	local shoes = dest:FindFirstChild("SHOES")
	if not shoes then
		return false, "No SHOES"
	end

	local function applySide(sideName, shoeFolderName)
		local srcSide = kicksModel:FindFirstChild(sideName)
		if not srcSide then
			return 0
		end
		local shoeFolder = shoes:FindFirstChild(shoeFolderName)
		if not shoeFolder then
			for _, c in ipairs(shoes:GetChildren()) do
				local ln = string.lower(c.Name)
				if sideName == "Left" and (ln:find("lshoe") or ln:find("left")) then
					shoeFolder = c
					break
				end
				if sideName == "Right" and (ln:find("rshoe") or ln:find("right")) then
					shoeFolder = c
					break
				end
			end
		end
		if not shoeFolder then
			return 0
		end
		local shoeMesh = shoeFolder:FindFirstChild("Shoe") or shoeFolder:FindFirstChildWhichIsA("MeshPart")
		local srcMesh = srcSide:IsA("MeshPart") and srcSide or srcSide:FindFirstChildWhichIsA("MeshPart")
		local n = 0
		if shoeMesh and srcMesh and applyMeshOnto(shoeMesh, srcMesh, true) then
			n += 1
		end
		local targetParent = shoeMesh or shoeFolder
		for _, child in ipairs(srcSide:GetChildren()) do
			if not child:IsA("MeshPart") then
				local cls = child.ClassName
				if KEEP_CHILD_CLASSES[cls] or child:IsA("SurfaceAppearance") or child:IsA("Attachment") or child:IsA("Folder") then
					local old = targetParent:FindFirstChild(child.Name)
					if old and old:GetAttribute("LucidClothing") then
						old:Destroy()
					end
					local copy = child:Clone()
					copy:SetAttribute("LucidClothing", true)
					copy.Parent = targetParent
					n += 1
				end
			end
		end
		return n
	end

	local total = applySide("Left", "localplayerLShoe") + applySide("Right", "localplayerRShoe")
	if total == 0 then
		total = applySide("Left", "LShoe") + applySide("Right", "RShoe")
	end
	Settings.SelectedKicks = kicksModel.Name
	return total > 0, total .. " kick pieces"
end

-- Persistent flags on the world player so re-execute does not re-layer clothes
local function clothingSelectionHash()
	local acc = Settings.SelectedAccessories
	local accStr = ""
	if type(acc) == "table" then
		accStr = table.concat(acc, ",")
	end
	return table.concat({
		tostring(Settings.SelectedMascot or ""),
		tostring(Settings.SelectedShirt or ""),
		tostring(Settings.SelectedPants or ""),
		tostring(Settings.SelectedJacket or ""),
		tostring(Settings.SelectedKicks or ""),
		accStr,
	}, "|")
end

local function getClothesFlagTarget()
	return getWorldPlayer()
end

local function markClothesApplied()
	local dest = getClothesFlagTarget()
	if not dest then
		return
	end
	pcall(function()
		dest:SetAttribute("LucidClothesApplied", true)
		dest:SetAttribute("LucidClothesHash", clothingSelectionHash())
	end)
end

local function clearClothesAppliedFlag()
	local dest = getClothesFlagTarget()
	if not dest then
		return
	end
	pcall(function()
		dest:SetAttribute("LucidClothesApplied", nil)
		dest:SetAttribute("LucidClothesHash", nil)
	end)
end

local function clothesAlreadyApplied()
	local dest = getClothesFlagTarget()
	if not dest then
		return false
	end
	local ok, applied = pcall(function()
		return dest:GetAttribute("LucidClothesApplied") == true
	end)
	if not ok or not applied then
		return false
	end
	local ok2, hash = pcall(function()
		return dest:GetAttribute("LucidClothesHash")
	end)
	-- Same selection already on character — skip re-apply
	if ok2 and hash and hash == clothingSelectionHash() then
		return true
	end
	return false
end

applySavedClothing = function(force)
	if not Settings.AutoApplyClothes and not force then
		return
	end
	-- Skip if a previous session already applied this exact loadout
	if not force and clothesAlreadyApplied() then
		return
	end
	scanClothingCatalog()
	scanMascots()
	if Settings.SelectedMascot ~= "" and Settings.SelectedMascot ~= "(none)" then
		for _, m in ipairs(mascotCache) do
			if m.Name == Settings.SelectedMascot then
				applyMascotModel(m)
				break
			end
		end
	end
	local shirt = findInCatalog(catalog.Shirts, Settings.SelectedShirt)
	if shirt then
		applyClothingToSlot("Shirt", shirt)
	end
	local pants = findInCatalog(catalog.Pants, Settings.SelectedPants)
	if pants then
		applyClothingToSlot("Pants", pants)
	end
	local jacket = findInCatalog(catalog.Jackets, Settings.SelectedJacket)
	if jacket then
		applyClothingToSlot("Jacket", jacket)
	end
	local kicks = findInCatalog(catalog.Kicks, Settings.SelectedKicks)
	if kicks then
		applyKicksModel(kicks)
	end
	for _, name in ipairs(Settings.SelectedAccessories or {}) do
		local acc = findInCatalog(catalog.Accessories, name)
		if acc then
			applyAccessoryVisual(acc)
		end
	end
	markClothesApplied()
end

restoreAllClothing = function()
	pcall(restoreMeshStates)
	pcall(restoreHairBeard)
	pcall(clearClothesAppliedFlag)
	local dest = getWorldPlayer()
	-- Restore / remove every tracked slot
	for _, slotName in ipairs({ "Shirt", "Pants", "Jacket", "LShoe", "RShoe" }) do
		pcall(function()
			if (clothingSlotCreated and clothingSlotCreated[slotName]) or (clothingSlotBackups and clothingSlotBackups[slotName]) then
				restoreClothingSlotFromBackup(slotName)
			end
		end)
	end
	-- Also drop any LucidCreatedSlot leftovers
	if dest then
		for _, child in ipairs(dest:GetChildren()) do
			if child:GetAttribute("LucidCreatedSlot") then
				pcall(function()
					child:Destroy()
				end)
			end
		end
		for _, d in ipairs(dest:GetDescendants()) do
			if d:GetAttribute("LucidClothing") then
				pcall(function()
					d:Destroy()
				end)
			end
			if d:IsA("BasePart") and d:GetAttribute("LucidHidden") then
				pcall(function()
					d.Transparency = 0
					d.LocalTransparencyModifier = 0
					d:SetAttribute("LucidHidden", nil)
				end)
			end
		end
		for _, clothName in ipairs({ "Pants", "Shirt", "Jacket", "Jersey", "Shorts" }) do
			local cloth = dest:FindFirstChild(clothName)
			if cloth then
				for _, handle in ipairs(cloth:GetDescendants()) do
					if handle:IsA("BasePart") then
						pcall(function()
							handle.Transparency = 0
							handle.LocalTransparencyModifier = 0
							handle:SetAttribute("LucidHidden", nil)
						end)
					end
				end
			end
		end
	end
	-- Always try to put No-Shirt vault back on full restore
	pcall(function()
		if restoreRemovedShirt then
			restoreRemovedShirt()
		end
	end)
	-- Clear creation tracking
	if clothingSlotCreated then
		table.clear(clothingSlotCreated)
	end
end


-------------------------------------------------
-- No Shirt: remove Shirt under local build, restore on disable
-------------------------------------------------
-------------------------------------------------
-- No Shirt: vault original Shirt instance + keep a full clone backup
-------------------------------------------------
local shirtVault = Instance.new("Folder")
shirtVault.Name = "LucidShirtVault"

local removedShirtInst = nil
local removedShirtName = nil
local removedShirtBackup = nil -- permanent Clone for perfect restore
local removedShirtParentName = nil

local function findShirtOnBuild()
	local dest = getWorldPlayer()
	if not dest then
		return nil
	end
	local shirt = dest:FindFirstChild("Shirt")
	if shirt then
		return shirt
	end
	for _, name in ipairs({ "shirt", "Top", "Jersey", "Hoodie" }) do
		local c = dest:FindFirstChild(name)
		if c then
			return c
		end
	end
	return nil
end

local function restoreRemovedShirt()
	local dest = getWorldPlayer()
	if not dest then
		return false
	end
	local ok = false
	pcall(function()
		-- Remove any broken/partial shirt currently on the character
		local existing = nil
		if removedShirtName then
			existing = dest:FindFirstChild(removedShirtName)
		end
		if not existing then
			existing = dest:FindFirstChild("Shirt")
		end
		if existing and existing ~= removedShirtInst then
			existing:Destroy()
		end

		-- Prefer live vaulted instance
		if removedShirtInst and removedShirtInst.Parent then
			removedShirtInst.Parent = dest
			-- Ensure all parts visible
			for _, d in ipairs(removedShirtInst:GetDescendants()) do
				if d:IsA("BasePart") then
					d.Transparency = 0
					d.LocalTransparencyModifier = 0
					d:SetAttribute("LucidHidden", nil)
				end
			end
			ok = true
		elseif removedShirtBackup then
			local fresh = removedShirtBackup:Clone()
			fresh.Parent = dest
			for _, d in ipairs(fresh:GetDescendants()) do
				if d:IsA("BasePart") then
					d.Transparency = 0
					d.LocalTransparencyModifier = 0
				end
			end
			ok = true
		end

		-- Also drain vault of any leftover shirts
		for _, child in ipairs(shirtVault:GetChildren()) do
			if not dest:FindFirstChild(child.Name) then
				child.Parent = dest
			else
				child:Destroy()
			end
		end
	end)
	removedShirtInst = nil
	removedShirtName = nil
	return ok
end

local function removeShirtFromBuild()
	local dest = getWorldPlayer()
	if not dest then
		return false
	end
	local shirt = findShirtOnBuild()
	if not shirt then
		-- Nothing to remove (already shirtless) — still success
		return true
	end
	if shirt.Parent == shirtVault then
		return true
	end
	pcall(function()
		-- Full clone backup first (survives if live instance is lost)
		if not removedShirtBackup then
			removedShirtBackup = shirt:Clone()
		end
		removedShirtName = shirt.Name
		removedShirtInst = shirt
		removedShirtParentName = dest.Name
		shirt.Parent = shirtVault
	end)
	return true
end

local function setNoShirtEnabled(on)
	Settings.NoShirt = on and true or false
	if Settings.NoShirt then
		removeShirtFromBuild()
	else
		restoreRemovedShirt()
	end
end

task.spawn(function()
	while ScriptAlive do
		task.wait(0.75)
		if not ScriptAlive then
			break
		end
		if Settings.NoShirt then
			local shirt = findShirtOnBuild()
			if shirt and shirt.Parent ~= shirtVault then
				removeShirtFromBuild()
			end
		end
	end
end)

-------------------------------------------------
-- Clothing tab
-------------------------------------------------
local ClothingTab = Window:AddTab({ Name = "Clothing", Icon = "shirt", Section = "Main" })
local MascotSec = leftBox(ClothingTab, "Mascots", "user")
local ClothSec = rightBox(ClothingTab, "Clothing Swapper", "shirt")

local mascotDropdown = MascotSec:AddDropdown("MascotSelect", {
	Text = "Select Mascot",
	Values = { "(none)" },
	Default = "(none)",
	Callback = function(v)
		Settings.SelectedMascot = type(v) == "table" and (v[1] or "(none)") or tostring(v)
	end,
})
MascotSec:AddButton({
	Text = "Refresh Mascots",
	Func = function()
		scanMascots()
		local names = { "(none)" }
		for _, m in ipairs(mascotCache) do
			names[#names + 1] = m.Name
		end
		pcall(function()
			mascotDropdown:SetValues(names)
		end)
		notify("Clothing", #mascotCache .. " mascots", 2)
	end,
})
MascotSec:AddButton({
	Text = "Apply Mascot",
	Func = function()
		for _, m in ipairs(mascotCache) do
			if m.Name == Settings.SelectedMascot then
				local ok, msg = applyMascotModel(m)
				if ok then
					pcall(markClothesApplied)
				end
				notify("Clothing", tostring(msg), 2)
				return
			end
		end
		notify("Clothing", "Select a mascot", 2)
	end,
})
MascotSec:AddToggle("NoShirt", {
	Text = "No Shirt",
	Default = false,
	Callback = function(v)
		setNoShirtEnabled(v)
	end,
})
MascotSec:AddButton({
	Text = "Restore Original",
	Func = function()
		local n = restoreMeshStates()
		restoreHairBeard()
		local dest = getWorldPlayer()
		if dest then
			for _, clothName in ipairs({ "Pants", "Shirt" }) do
				local cloth = dest:FindFirstChild(clothName)
				local handle = cloth and cloth:FindFirstChild("Handle")
				if handle then
					pcall(function()
						handle.Transparency = 0
					end)
				end
			end
		end
		-- If No Shirt is off, put shirt back if we had removed it
		if not Settings.NoShirt then
			pcall(restoreRemovedShirt)
		end
		Settings.SelectedMascot = ""
		mascotOpaqueActive = false
		notify("Clothing", "Restored " .. tostring(n), 2)
	end,
})

local shirtDD, pantsDD, jacketDD, kicksDD, accDD
local function refreshClothingUI()
	scanClothingCatalog()
	pcall(function()
		if shirtDD then
			shirtDD:SetValues(namesOf(catalog.Shirts))
		end
		if pantsDD then
			pantsDD:SetValues(namesOf(catalog.Pants))
		end
		if jacketDD then
			jacketDD:SetValues(namesOf(catalog.Jackets))
		end
		if kicksDD then
			kicksDD:SetValues(namesOf(catalog.Kicks))
		end
		if accDD then
			accDD:SetValues(namesOfMulti(catalog.Accessories))
		end
	end)
end

shirtDD = ClothSec:AddDropdown("SelectedShirt", {
	Text = "Shirt / Top",
	Values = { "(none)" },
	Default = "(none)",
	Callback = function(v)
		Settings.SelectedShirt = type(v) == "table" and (v[1] or "(none)") or tostring(v)
	end,
})
pantsDD = ClothSec:AddDropdown("SelectedPants", {
	Text = "Pants / Bottoms",
	Values = { "(none)" },
	Default = "(none)",
	Callback = function(v)
		Settings.SelectedPants = type(v) == "table" and (v[1] or "(none)") or tostring(v)
	end,
})
jacketDD = ClothSec:AddDropdown("SelectedJacket", {
	Text = "Jacket",
	Values = { "(none)" },
	Default = "(none)",
	Callback = function(v)
		Settings.SelectedJacket = type(v) == "table" and (v[1] or "(none)") or tostring(v)
	end,
})
kicksDD = ClothSec:AddDropdown("SelectedKicks", {
	Text = "Kicks",
	Values = { "(none)" },
	Default = "(none)",
	Callback = function(v)
		Settings.SelectedKicks = type(v) == "table" and (v[1] or "(none)") or tostring(v)
	end,
})
accDD = ClothSec:AddDropdown("SelectedAccessories", {
	Text = "Accessories (multi)",
	Values = { "(none)" },
	Default = {},
	Multi = true,
	Callback = function(Value)
		local list = {}
		if type(Value) == "table" then
			for k, v in pairs(Value) do
				if type(k) == "number" and type(v) == "string" and v ~= "(none)" then
					list[#list + 1] = v
				elseif type(k) == "string" and v == true then
					list[#list + 1] = k
				end
			end
		end
		Settings.SelectedAccessories = list
	end,
})
ClothSec:AddToggle("AutoApplyClothes", {
	Text = "Auto-apply on config load",
	Default = true,
	Callback = function(v)
		Settings.AutoApplyClothes = v
	end,
})
ClothSec:AddButton({
	Text = "Refresh Catalog",
	Func = function()
		refreshClothingUI()
		notify("Clothing", "Catalog refreshed", 1)
	end,
})
ClothSec:AddButton({
	Text = "Apply Shirt",
	Func = function()
		local m = findInCatalog(catalog.Shirts, Settings.SelectedShirt)
		notify("Clothing", m and select(2, applyClothingToSlot("Shirt", m)) or "Select shirt", 2)
	end,
})
ClothSec:AddButton({
	Text = "Apply Pants",
	Func = function()
		local m = findInCatalog(catalog.Pants, Settings.SelectedPants)
		notify("Clothing", m and select(2, applyClothingToSlot("Pants", m)) or "Select pants", 2)
	end,
})
ClothSec:AddButton({
	Text = "Apply Jacket",
	Func = function()
		local m = findInCatalog(catalog.Jackets, Settings.SelectedJacket)
		notify("Clothing", m and select(2, applyClothingToSlot("Jacket", m)) or "Select jacket", 2)
	end,
})
ClothSec:AddButton({
	Text = "Apply Kicks",
	Func = function()
		local m = findInCatalog(catalog.Kicks, Settings.SelectedKicks)
		notify("Clothing", m and select(2, applyKicksModel(m)) or "Select kicks", 2)
	end,
})
ClothSec:AddButton({
	Text = "Apply Accessories",
	Func = function()
		local n = 0
		for _, name in ipairs(Settings.SelectedAccessories or {}) do
			local m = findInCatalog(catalog.Accessories, name)
			if m and applyAccessoryVisual(m) then
				n += 1
			end
		end
		notify("Clothing", n .. " accessories", 2)
	end,
})
ClothSec:AddButton({
	Text = "Apply All Selected",
	Func = function()
		applySavedClothing(true)
		notify("Clothing", "Applied", 2)
	end,
})
ClothSec:AddButton({
	Text = "Restore All Clothing",
	Func = function()
		restoreAllClothing()
		notify("Clothing", "Restored", 2)
	end,
})

task.defer(function()
	scanMascots()
	local names = { "(none)" }
	for _, m in ipairs(mascotCache) do
		names[#names + 1] = m.Name
	end
	pcall(function()
		mascotDropdown:SetValues(names)
	end)
	refreshClothingUI()
end)

-------------------------------------------------
-- Name / Logo
-------------------------------------------------
local nameOriginals, spoofEnabled, lockedSpoofText = {}, false, nil
local function getSpoofName()
	if Settings.NameSpoofMode == "Custom" then
		local c = tostring(Settings.NameSpoofCustom or "")
		return c ~= "" and c or "/Lucid"
	end
	return "/Lucid"
end
local function findNameLabels()
	local found, seen = {}, {}
	local pg = LocalPlayer:FindFirstChild("PlayerGui")
	if not pg then
		return found
	end
	local function add(lbl)
		if lbl and not seen[lbl] and (lbl:IsA("TextLabel") or lbl:IsA("TextButton")) then
			seen[lbl] = true
			found[#found + 1] = lbl
		end
	end
	local nameTags = pg:FindFirstChild("NameTagsScreen")
	if nameTags then
		local pf = nameTags:FindFirstChild(LocalPlayer.Name) or nameTags:FindFirstChild("LocalPlayer")
		if pf then
			add(pf:FindFirstChild("Player_Name"))
		end
		for _, child in ipairs(nameTags:GetChildren()) do
			add(child:FindFirstChild("Player_Name"))
		end
	end
	local banner = pg:FindFirstChild("MyPlayerBanner")
	local holder = banner and banner:FindFirstChild("Holder")
	local pb = holder and holder:FindFirstChild("PlayerBanner")
	local widget = pb and pb:FindFirstChild("BANNER_Widget")
	local pName = widget and widget:FindFirstChild("Player_Name")
	if pName then
		add(pName:FindFirstChild("Player_Name") or pName)
	end
	return found
end
applyNameSpoof = function()
	if not Settings.NameSpoof then
		return
	end
	spoofEnabled = true
	lockedSpoofText = getSpoofName()
	for _, lbl in ipairs(findNameLabels()) do
		if not nameOriginals[lbl] then
			nameOriginals[lbl] = lbl.Text
		end
		pcall(function()
			lbl.Text = lockedSpoofText
		end)
		if not lbl:GetAttribute("LucidSpoofBound") then
			lbl:SetAttribute("LucidSpoofBound", true)
			track(lbl:GetPropertyChangedSignal("Text"):Connect(function()
				if spoofEnabled and lockedSpoofText and lbl.Text ~= lockedSpoofText then
					lbl.Text = lockedSpoofText
				end
			end))
		end
	end
end
setNameSpoofEnabled = function(on)
	Settings.NameSpoof = on and true or false
	spoofEnabled = Settings.NameSpoof
	if Settings.NameSpoof then
		applyNameSpoof()
	else
		lockedSpoofText = nil
		for lbl, original in pairs(nameOriginals) do
			if lbl and lbl.Parent then
				pcall(function()
					lbl.Text = original
				end)
			end
		end
	end
end
task.spawn(function()
	while ScriptAlive do
		task.wait(1.0)
		if Settings.NameSpoof then
			applyNameSpoof()
		end
	end
end)

local currentLogoBillboard = nil
local function getHead()
	local wp = getWorldPlayer()
	if wp and wp:FindFirstChild("Head") then
		return wp.Head
	end
	local char = LocalPlayer.Character
	return char and char:FindFirstChild("Head")
end
removeLogoBillboard = function()
	if currentLogoBillboard then
		pcall(function()
			currentLogoBillboard:Destroy()
		end)
		currentLogoBillboard = nil
	end
	local head = getHead()
	if head then
		for _, child in ipairs(head:GetChildren()) do
			if child:IsA("BillboardGui") and child:GetAttribute("LucidLogo") then
				child:Destroy()
			end
		end
	end
end
applyLogoSpoof = function(logoType)
	removeLogoBillboard()
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local gameUi = assets and assets:FindFirstChild("GameUi")
	local logo = gameUi and gameUi:FindFirstChild("Logo")
	local head = getHead()
	if not logo or not head then
		return
	end
	local clone = logo:Clone()
	clone:SetAttribute("LucidLogo", true)
	for _, name in ipairs({ "Content", "Developer", "Music", "GameMod" }) do
		local img = clone:FindFirstChild(name)
		if img and img:IsA("ImageLabel") then
			img.Visible = (name == logoType)
		end
	end
	clone.Parent = head
	currentLogoBillboard = clone
end
setLogoSpoofEnabled = function(on)
	Settings.LogoSpoof = on and true or false
	if Settings.LogoSpoof then
		applyLogoSpoof(Settings.LogoType)
	else
		removeLogoBillboard()
	end
end

-------------------------------------------------
-- Config (folder: lucidmb)
-------------------------------------------------
pcall(function()
	local ThemeManager = getgenv().LucidTheme
	local SaveManager = getgenv().LucidSave
	if not SaveManager then
		notify("Config", "SaveManager missing", 3)
		return
	end

	pcall(function()
		if SaveManager.SetLibrary then
			SaveManager:SetLibrary(Library)
		end
		if SaveManager.SetFolder then
			SaveManager:SetFolder("lucidmb")
		else
			SaveManager.Folder = "lucidmb"
		end
		if SaveManager.BuildFolderTree then
			SaveManager:BuildFolderTree()
		end
		if SaveManager.CheckFolderTree then
			SaveManager:CheckFolderTree()
		end
	end)

	local function normalizeConfigName(v)
		if type(v) == "table" then
			v = v[1] or v.Value or v.Name
		end
		v = tostring(v or "")
		v = v:gsub("^%s+", ""):gsub("%s+$", "")
		-- strip path / extension if list returned full paths
		v = v:gsub("\\", "/")
		local slash = v:match("([^/]+)$")
		if slash then
			v = slash
		end
		v = v:gsub("%.json$", "")
		if v == "" or v == "nil" or v == "autoload" then
			return nil
		end
		return v
	end

	local function applyAfterConfigLoad()
		pcall(function()
			if applyMBPLUS then
				applyMBPLUS()
			end
		end)
		pcall(function()
			if applyRepSpoof then
				applyRepSpoof()
			end
		end)
		pcall(function()
			if applyGreenFXAttrs then
				applyGreenFXAttrs()
			end
		end)
		pcall(function()
			if applyFloatingTogglePolicy then
				applyFloatingTogglePolicy()
			end
		end)
		pcall(function()
			if Settings.NoMeter and setNoMeterEnabled then
				setNoMeterEnabled(true)
			end
		end)
		pcall(function()
			if Settings.NoShirt and setNoShirtEnabled then
				setNoShirtEnabled(true)
			end
		end)
		pcall(function()
			if Settings.AutoApplyClothes and applySavedClothing then
				-- non-force: skip if LucidClothesApplied already matches this loadout
				applySavedClothing(false)
			end
		end)
		pcall(function()
			if Settings.NameSpoof and setNameSpoofEnabled then
				setNameSpoofEnabled(true)
			end
		end)
		pcall(function()
			if Settings.LogoSpoof and setLogoSpoofEnabled then
				setLogoSpoofEnabled(true)
			end
		end)
		pcall(function()
			if Settings.AG_Mobile and setMobileSupport then
				setMobileSupport(true)
			end
		end)
	end

	local function doLoadConfig(name)
		name = normalizeConfigName(name)
		if not name then
			return false, "No config selected"
		end
		-- SaveManager:Load returns (boolean, string?) — do NOT treat pcall alone as success
		local callOk, loadOk, loadErr = pcall(function()
			return SaveManager:Load(name)
		end)
		if not callOk then
			return false, tostring(loadOk)
		end
		-- When Load returns false, loadOk is false and loadErr is the message
		if loadOk == false or loadOk == nil then
			return false, tostring(loadErr or "Load failed")
		end
		-- Some forks return only true
		if loadOk ~= true and type(loadOk) == "string" then
			-- unusual: first return is error string
			return false, loadOk
		end
		task.defer(function()
			task.wait(0.4)
			applyAfterConfigLoad()
		end)
		return true, name
	end

	local function doSaveConfig(name)
		name = normalizeConfigName(name)
		if not name then
			return false, "Name empty"
		end
		local callOk, saveOk, saveErr = pcall(function()
			return SaveManager:Save(name)
		end)
		if not callOk then
			return false, tostring(saveOk)
		end
		if saveOk == false then
			return false, tostring(saveErr or "Save failed")
		end
		return true, name
	end

	local ConfigsTab = Window:AddTab({ Name = "Configs", Icon = "folder", Section = "System" })
	local LeftCfg = leftBox(ConfigsTab, "Save & Load", "save")
	local RightCfg = rightBox(ConfigsTab, "Autoload", "download")
	local selectedConfig = nil

	local function refreshList(dd)
		local ok, list = pcall(function()
			return SaveManager:RefreshConfigList()
		end)
		if not ok or type(list) ~= "table" then
			list = {}
		end
		-- normalize names for dropdown
		local clean = {}
		for _, n in ipairs(list) do
			local cn = normalizeConfigName(n)
			if cn then
				clean[#clean + 1] = cn
			end
		end
		if dd then
			pcall(function()
				dd:SetValues(clean)
			end)
		end
		return clean
	end

	local function refreshAutoLabel(label)
		pcall(function()
			local name, success = nil, false
			if SaveManager.GetAutoloadConfig then
				name, success = SaveManager:GetAutoloadConfig()
			end
			if success and name and name ~= "none" then
				label:SetText("Autoload: " .. tostring(name))
			else
				label:SetText("Autoload: none")
			end
		end)
	end

	local cfgNameInput = LeftCfg:AddInput("CfgName", {
		Text = "Config Name",
		Placeholder = "myconfig",
		Default = "",
	})
	local cfgList = LeftCfg:AddDropdown("CfgList", {
		Text = "Saved Configs",
		Values = {},
		AllowNull = true,
		Callback = function(v)
			selectedConfig = normalizeConfigName(v)
			if selectedConfig and cfgNameInput and cfgNameInput.SetValue then
				pcall(function()
					cfgNameInput:SetValue(selectedConfig)
				end)
			end
		end,
	})

	LeftCfg:AddButton({
		Text = "Save",
		Func = function()
			local name = normalizeConfigName(cfgNameInput and cfgNameInput.Value) or selectedConfig
			local ok, msg = doSaveConfig(name)
			if ok then
				selectedConfig = msg
				refreshList(cfgList)
				notify("Config", "Saved " .. tostring(msg), 2)
			else
				notify("Config", "Save failed: " .. tostring(msg), 3)
			end
		end,
	})
	LeftCfg:AddButton({
		Text = "Load",
		Func = function()
			local name = selectedConfig or normalizeConfigName(cfgList and cfgList.Value)
			local ok, msg = doLoadConfig(name)
			if ok then
				notify("Config", "Loaded " .. tostring(msg), 2)
			else
				notify("Config", "Load failed: " .. tostring(msg), 3)
			end
		end,
	})
	LeftCfg:AddButton({
		Text = "Delete",
		Func = function()
			local name = selectedConfig
			if not name then
				notify("Config", "Select a config", 2)
				return
			end
			local callOk, delOk, delErr = pcall(function()
				return SaveManager:Delete(name)
			end)
			if callOk and delOk then
				selectedConfig = nil
				refreshList(cfgList)
				notify("Config", "Deleted " .. name, 2)
			else
				notify("Config", "Delete failed: " .. tostring(delErr or delOk), 3)
			end
		end,
	})
	LeftCfg:AddButton({
		Text = "Refresh",
		Func = function()
			local list = refreshList(cfgList)
			notify("Config", tostring(#list) .. " configs", 1)
		end,
	})

	local autoLabel = RightCfg:AddLabel("Autoload: none")
	RightCfg:AddButton({
		Text = "Set Autoload",
		Func = function()
			local name = selectedConfig
			if not name then
				notify("Config", "Select a config first", 2)
				return
			end
			-- ensure file exists (save current if needed was user's job)
			local callOk, ok, err = pcall(function()
				return SaveManager:SaveAutoloadConfig(name)
			end)
			if callOk and ok then
				autoLabel:SetText("Autoload: " .. tostring(name))
				notify("Config", "Autoload set: " .. name, 2)
			else
				notify("Config", "Autoload failed: " .. tostring(err or ok), 3)
			end
		end,
	})
	RightCfg:AddButton({
		Text = "Clear Autoload",
		Func = function()
			pcall(function()
				SaveManager:DeleteAutoLoadConfig()
			end)
			autoLabel:SetText("Autoload: none")
			notify("Config", "Autoload cleared", 1)
		end,
	})
	RightCfg:AddButton({
		Text = "Load Autoload Now",
		Func = function()
			local name, success, ferr = nil, false, nil
			pcall(function()
				name, success, ferr = SaveManager:GetAutoloadConfig()
			end)
			if not success or not name or name == "none" then
				notify("Config", tostring(ferr or "No autoload set"), 2)
				return
			end
			local ok, msg = doLoadConfig(name)
			notify("Config", ok and ("Loaded " .. name) or ("Failed: " .. tostring(msg)), 3)
		end,
	})

	task.defer(function()
		refreshList(cfgList)
		refreshAutoLabel(autoLabel)
		-- Autoload on startup
		local autoName, autoOk = nil, false
		pcall(function()
			autoName, autoOk = SaveManager:GetAutoloadConfig()
		end)
		if autoOk and autoName and autoName ~= "none" then
			local ok, msg = doLoadConfig(autoName)
			if ok then
				notify("Config", "Autoloaded " .. tostring(autoName), 2)
			else
				notify("Config", "Autoload failed: " .. tostring(msg), 3)
			end
		end
		task.wait(0.5)
		applyAfterConfigLoad()
		refreshAutoLabel(autoLabel)
	end)

	if Window.AddSettingsTab then
		Window:AddSettingsTab({ Name = "Settings", Section = "System", ThemeManager = ThemeManager })
	end
end)


-------------------------------------------------
-- Development (owner only)
-------------------------------------------------
local DEV_USER_ID = 12288867186

local forceSprintActive = false

local function pressR2(down)
	pcall(function()
		if down then
			if type(keypress) == "function" then
				keypress(Enum.KeyCode.ButtonR2)
			end
		else
			if type(keyrelease) == "function" then
				keyrelease(Enum.KeyCode.ButtonR2)
			end
		end
	end)
	pcall(function()
		VirtualInputManager:SendKeyEvent(down and true or false, Enum.KeyCode.ButtonR2, false, game)
	end)
end

local function setForceSprint(on)
	Settings.ForceSprint = on and true or false
	if not Settings.ForceSprint then
		forceSprintActive = false
		pressR2(false)
	end
end

-- While Force Sprint is on and the player is holding R2, keep R2 pressed down
task.spawn(function()
	while ScriptAlive do
		task.wait(0.03)
		if not ScriptAlive then
			break
		end
		if Settings.ForceSprint then
			local held = false
			pcall(function()
				held = UserInputService:IsKeyDown(Enum.KeyCode.ButtonR2)
			end)
			if held then
				forceSprintActive = true
				pressR2(true)
			elseif forceSprintActive then
				forceSprintActive = false
				pressR2(false)
			end
		elseif forceSprintActive then
			forceSprintActive = false
			pressR2(false)
		end
	end
end)

if LocalPlayer.UserId == DEV_USER_ID then
	local DevTab = Window:AddTab({ Name = "Development", Icon = "code", Section = "Dev" })
	local SprintSec = leftBox(DevTab, "Movement", "zap")
	SprintSec:AddToggle("ForceSprint", {
		Text = "Force Sprint (hold R2)",
		Default = false,
		Callback = function(v)
			setForceSprint(v)
		end,
	})
end

-------------------------------------------------
-- Unload
-------------------------------------------------
local function fullUnload()
	ScriptAlive = false
	Settings.AG_Enabled = false
	Settings.ForceSprint = false
	forceSprintActive = false
	pcall(function()
		pressR2(false)
	end)
	Settings.NoMeter = false
	Settings.MBPLUS = false
	Settings.RepSpoof = false
	Settings.AG_Mobile = false
	applyMBPLUS()
	setFloatingToggleVisible(false)
	pcall(function()
		if lastHiddenMeter then
			forceMeterVisible(lastHiddenMeter)
		end
		for _, conn in pairs(noMeterBound) do
			pcall(function()
				conn:Disconnect()
			end)
		end
		for _, conn in pairs(fuelGaugeBound) do
			pcall(function()
				conn:Disconnect()
			end)
		end
	end)
	pcall(destroyMobileBtn)
	pcall(releaseShot)
	pcall(function()
		setR2Sink(false)
	end)
	mascotOpaqueActive = false
	pcall(removeLogoBillboard)
	pcall(restoreAllClothing)
	pcall(restoreRemovedShirt)
	pcall(function()
		for lbl, original in pairs(nameOriginals) do
			if lbl and lbl.Parent then
				lbl.Text = original
			end
		end
	end)
	for _, c in ipairs(Connections) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(Connections)
	notify("Lucid", "Unloaded", 2)
end

pcall(function()
	if Library.Unload then
		local old = Library.Unload
		Library.Unload = function(...)
			fullUnload()
			return old(...)
		end
	end
	if Library.OnUnload then
		Library:OnUnload(fullUnload)
	end
end)
getgenv().LucidUnload = fullUnload

task.spawn(function()
	while ScriptAlive do
		task.wait(1.0)
		if Settings.NoMeter then
			local visuals = Workspace:FindFirstChild("World")
			visuals = visuals and visuals:FindFirstChild("Visuals")
			if visuals then
				for _, child in ipairs(visuals:GetChildren()) do
					if child.Name == "Vertical" or child.Name == "Dunk2" or child.Name == "2k21" or child:GetAttribute("LucidNoMeter") then
						forceMeterHidden(child)
					end
				end
			end
		end
		-- only touch FloatingToggle when mobile is on (or to keep it hidden after load)
		if Settings.AG_Mobile then
			applyFloatingTogglePolicy()
		end
	end
end)

notify("Lucid", "Loaded", 3)
