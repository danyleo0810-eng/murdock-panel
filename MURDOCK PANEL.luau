-- // StarterPlayer > StarterPlayerScripts
-- // Murdock PANEL - Multi-ventana: Aimbot | Silent Aim | Visuals | Config
-- // - Soporte nativo para atributo RRRole (Criminal = Rojo, Policía = Azul, Aliado = Amarillo, Civil = Blanco)
-- // - Team Check seguro: en ESP cambia aliados a Amarillo; en Aimbot/Silent Aim los ignora
-- // - Filtros de exclusión: Ignorar Police / Civil / Criminal, Caídos (arrastrándose) y Tu Team
-- // - Hook de Silent Aim sobre Raycast / FindPartOnRay / Mouse.Hit / Mouse.UnitRay
-- // - Detección robusta de jugadores reales + Panel DisplayOrder = 1000

local Players = game:GetService("Players")
local Teams = game:GetService("Teams")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Stats = game:GetService("Stats")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local CONFIG_FILE_NAME = "MurdockPanel_Config.json"
_G.MurdockSilentTarget = nil

-- === Configuración principal (Aimbot) ===
local isAimbotEnabled = false
local wallbangEnabled = false
local maxAimbotDistance = 2000
local aimbotSmoothness = 20
local aimbotMouseButton = Enum.UserInputType.MouseButton2
local fovRadius = 200
local currentAimbotTarget = nil

-- === Filtros de exclusión (Aimbot y Silent Aim) ===
local ignorePolice = false
local ignoreCivil = false
local ignoreCriminal = false
local ignoreDowned = true -- Ignora jugadores caídos / arrastrándose

-- === Configuración Silent Aim (ventana independiente) ===
local isSilentAimEnabled = false
local silentWallbangEnabled = false
local silentMaxDistance = 2000
local silentFovRadius = 150
local silentLockMode = 1 -- 1: Right Click, 2: Left Click, 3: Always
local silentLockModes = { "Right Click", "Left Click", "Always" }
local silentTargetParts = { "Head", "Neck", "Chest", "Feet" }
local silentTargetIndex = 1
local currentSilentTarget = nil
local currentSilentAimPos = nil

-- === Configuración Visuals / ESP / Teams ===
local isEspActive = false
local teamCheckEnabled = true -- true = ESP marca aliados en Amarillo; Aimbot/Silent los ignora
local maxEspDistance = 2000
local customBackgroundImageId = "" -- Ejemplo: "rbxassetid://1234567890"

local targetBodyParts = { "Head", "Neck", "Chest", "Feet" }
local targetBodyIndex = 1

local fovColorIndex = 6
local silentColorIndex = 3
local rainbowHue = 0

local fovColorPresets = {
	Color3.fromRGB(0, 255, 90),
	Color3.fromRGB(0, 220, 255),
	Color3.fromRGB(255, 230, 0),
	Color3.fromRGB(255, 65, 65),
	Color3.fromRGB(185, 90, 255),
	Color3.fromRGB(245, 245, 245)
}
local fovColorNames = { "Green", "Cyan", "Yellow", "Red", "Purple", "White" }

-- Colores fijos por rol / equipo
local COLOR_POLICE = Color3.fromRGB(0, 140, 255)   -- Azul
local COLOR_CRIMINAL = Color3.fromRGB(255, 55, 55) -- Rojo
local COLOR_CIVIL = Color3.fromRGB(245, 245, 245)  -- Blanco
local COLOR_ALLY = Color3.fromRGB(255, 220, 0)     -- Amarillo para aliados / compañeros

local policeKeywords = {
	"police", "policia", "policía", "cop", "cops", "swat", "sheriff",
	"guard", "guards", "guardia", "military", "army", "soldier", "officer",
	"security", "warden", "fbi", "federal", "law", "azul", "blue"
}

local criminalKeywords = {
	"criminal", "criminals", "criminales", "robber", "robbers", "ladron",
	"ladrón", "bandit", "outlaw", "thief", "prisoner", "inmate", "mafia",
	"gang", "terrorist", "rojo", "red"
}

local civilKeywords = {
	"civil", "civils", "civilian", "civilians", "ciudadano", "citizen",
	"neutral", "visitor", "spectator", "lobby", "blanco", "white"
}

local allyKeywords = {
	"ally", "allies", "aliado", "aliados", "teammate", "friend", "friendly",
	"amarillo", "yellow"
}

local crosshairModes = {
	"Off",
	"Dot",
	"Small Cross",
	"Classic Cross",
	"Cross + Dot",
	"Gap Cross",
	"T-Shape",
	"Thin Box",
	"Corner Brackets",
	"Diagonal X",
	"Tiny Diamond",
	"Clean Reticle"
}
local crosshairIndex = 4

local toggleKeybind = Enum.KeyCode.RightControl
local isPanelExpanded = true
local activeTabName = "Aimbot" -- "Aimbot" | "Silent Aim" | "Visuals" | "Config"

-- Caché y referencias
local playerCache = {}
local espInstances = {}

local sharedRaycastParams = RaycastParams.new()
sharedRaycastParams.FilterType = Enum.RaycastFilterType.Exclude
sharedRaycastParams.IgnoreWater = true

local vehicleKeywords = {
	"car", "vehicle", "chassis", "seat", "drive", "truck", "van",
	"bus", "bike", "moto", "boat", "heli", "plane", "auto", "carro"
}

local entityFolders = {
	"Players", "Characters", "NPCs", "Enemies", "Bots", "Entities"
}

local function nameLooksLikeVehicle(str)
	if not str or str == "" then return false end
	local low = string.lower(str)
	for _, kw in ipairs(vehicleKeywords) do
		if string.find(low, kw, 1, true) then
			return true
		end
	end
	return false
end

local function containsAnyKeyword(str, list)
	if not str or str == "" then return false end
	local low = string.lower(tostring(str))
	for _, kw in ipairs(list) do
		if string.find(low, kw, 1, true) then
			return true
		end
	end
	return false
end

local function getFovColor(idx)
	return fovColorPresets[idx] or fovColorPresets[6]
end

-- === Detección de Equipos y Color Automático por Rol (incluye RRRole) ===

local function getRoleAttribute(inst)
	if not inst then return nil end
	local role = inst:GetAttribute("RRRole")
		or inst:GetAttribute("Role")
		or inst:GetAttribute("Team")
		or inst:GetAttribute("Faction")
		or inst:GetAttribute("Side")
	if role ~= nil and tostring(role) ~= "" then
		return tostring(role)
	end
	return nil
end

local function getNormalizedRole(player, char)
	local raw = getRoleAttribute(player) or getRoleAttribute(char)
	if not raw and player and player.Team then
		raw = player.Team.Name
	end
	if not raw or raw == "" then
		return nil
	end
	return string.lower(tostring(raw))
end

local function isExplicitAlly(player, char)
	local pRole = getRoleAttribute(player)
	local cRole = getRoleAttribute(char)
	if containsAnyKeyword(pRole, allyKeywords) or containsAnyKeyword(cRole, allyKeywords) then
		return true
	end
	if player and (player:GetAttribute("IsAlly") == true or player:GetAttribute("Ally") == true) then
		return true
	end
	if char and (char:GetAttribute("IsAlly") == true or char:GetAttribute("Ally") == true) then
		return true
	end
	return false
end

local function extractTeamFromInstance(inst)
	if not inst then return nil, nil, nil end

	local rr = getRoleAttribute(inst)
	if rr then
		return "Role:" .. rr, rr, nil
	end

	for _, childName in ipairs({ "RRRole", "Team", "Faction", "Role", "Side", "TeamName", "TeamColor" }) do
		local valObj = inst:FindFirstChild(childName)
		if valObj then
			if valObj:IsA("StringValue") and valObj.Value ~= "" then
				return "Val:" .. valObj.Value, valObj.Value, nil
			elseif valObj:IsA("ObjectValue") and valObj.Value then
				local targetObj = valObj.Value
				local col = (targetObj:IsA("Team") and targetObj.TeamColor and targetObj.TeamColor.Color) or nil
				return "Obj:" .. tostring(targetObj.Name), tostring(targetObj.Name), col
			elseif valObj:IsA("BrickColorValue") then
				return "Brick:" .. tostring(valObj.Value.Name), tostring(valObj.Value.Name), valObj.Value.Color
			elseif valObj:IsA("Color3Value") then
				return "Color3", "CustomColor", valObj.Value
			end
		end
	end

	return nil, nil, nil
end

local function getRawTeamInfo(player, char)
	if player then
		local pId, pLabel, pCol = extractTeamFromInstance(player)
		if pId then
			return pId, pLabel, pCol
		end
		if player.Team then
			local tCol = (player.Team.TeamColor and player.Team.TeamColor.Color) or nil
			return "Team:" .. tostring(player.Team.Name), tostring(player.Team.Name), tCol
		end
		if player.TeamColor then
			local bc = player.TeamColor
			local col = (bc and bc.Color) or nil
			if #Teams:GetTeams() > 0 then
				for _, tm in ipairs(Teams:GetTeams()) do
					if tm.TeamColor == bc then
						return "Team:" .. tostring(tm.Name), tostring(tm.Name), (tm.TeamColor and tm.TeamColor.Color) or col
					end
				end
			end
			if bc and tostring(bc.Name) ~= "White" and tostring(bc.Name) ~= "Medium stone grey" then
				return "TeamColor:" .. tostring(bc.Name), tostring(bc.Name), col
			end
		end
	end

	if char then
		local cId, cLabel, cCol = extractTeamFromInstance(char)
		if cId then
			return cId, cLabel, cCol
		end
	end

	return nil, nil, nil
end

local function isSameTeamAsLocal(entry)
	if not entry then return false end
	if isExplicitAlly(entry.player, entry.character) then
		return true
	end

	if LocalPlayer.Team and entry.player and entry.player.Team and LocalPlayer.Team == entry.player.Team then
		return true
	end

	local myRole = getNormalizedRole(LocalPlayer, LocalPlayer.Character)
	local targetRole = getNormalizedRole(entry.player, entry.character)
	if myRole and targetRole and myRole == targetRole then
		-- Evita falsos positivos en modos FFA / todos "criminal" si el juego no separa squads
		if myRole ~= "criminal" then
			return true
		end
	end

	return false
end

-- Clasificación normalizada del rol: "police" | "criminal" | "civil" | "ally" | "unknown"
local function getRoleCategory(entry)
	if not entry then return "unknown" end
	if isExplicitAlly(entry.player, entry.character) then
		return "ally"
	end

	local _, teamLabel = getRawTeamInfo(entry.player, entry.character)
	if containsAnyKeyword(teamLabel, allyKeywords) then
		return "ally"
	end
	if containsAnyKeyword(teamLabel, policeKeywords) then
		return "police"
	end
	if containsAnyKeyword(teamLabel, criminalKeywords) then
		return "criminal"
	end
	if containsAnyKeyword(teamLabel, civilKeywords) then
		return "civil"
	end

	return "unknown"
end

local function getAutomaticEspColor(entry, applyTeamHighlight)
	if not entry then return COLOR_CIVIL end

	if applyTeamHighlight and isSameTeamAsLocal(entry) then
		return COLOR_ALLY
	end

	local cat = getRoleCategory(entry)
	if cat == "ally" then return COLOR_ALLY end
	if cat == "police" then return COLOR_POLICE end
	if cat == "criminal" then return COLOR_CRIMINAL end
	if cat == "civil" then return COLOR_CIVIL end

	local _, _, teamColorVal = getRawTeamInfo(entry.player, entry.character)
	if teamColorVal then
		return teamColorVal
	end

	return COLOR_CIVIL
end

-- === Detección de jugadores caídos / arrastrándose ===
local downedAttrNames = {
	"Downed", "IsDowned", "Knocked", "IsKnocked", "Crawling", "IsCrawling",
	"Ragdoll", "IsRagdolled", "Unconscious", "DBNO", "Reviving", "Incapacitated"
}

local function isEntryDowned(entry)
	if not entry or not entry.character then return false end
	local char = entry.character
	local player = entry.player

	for _, attrName in ipairs(downedAttrNames) do
		if char:GetAttribute(attrName) == true then
			return true
		end
		if player and player:GetAttribute(attrName) == true then
			return true
		end
		local valObj = char:FindFirstChild(attrName) or (player and player:FindFirstChild(attrName))
		if valObj and valObj:IsA("BoolValue") and valObj.Value == true then
			return true
		end
	end

	local hum = entry.humanoid
	if hum then
		if hum.PlatformStand then
			return true
		end
		local state = hum:GetState()
		if state == Enum.HumanoidStateType.Physics
			or state == Enum.HumanoidStateType.Ragdoll
			or state == Enum.HumanoidStateType.FallingDown
			or state == Enum.HumanoidStateType.Dead then
			return true
		end
	end

	local head = entry.head
	local root = entry.rootPart
	if head and root and head ~= root then
		local verticalDiff = head.Position.Y - root.Position.Y
		if verticalDiff < 0.45 and math.abs(root.CFrame.UpVector.Y) < 0.55 then
			return true
		end
	end

	return false
end

-- === Filtro central para evitar que el Aimbot / Silent Aim apunte a ciertos roles/estados ===
local function shouldIgnoreForAim(entry, filterTeammates)
	if not entry or not entry.character then return true end

	if entry.character:FindFirstChildOfClass("ForceField") then
		return true
	end

	if filterTeammates and isSameTeamAsLocal(entry) then
		return true
	end

	if ignoreDowned and isEntryDowned(entry) then
		return true
	end

	local roleCat = getRoleCategory(entry)
	if roleCat == "police" and ignorePolice then
		return true
	end
	if roleCat == "civil" and ignoreCivil then
		return true
	end
	if roleCat == "criminal" and ignoreCriminal then
		return true
	end

	return false
end

-- === Utilidades para detectar jugadores reales ===

local function isEntryAlive(entry)
	if not entry or not entry.character or not entry.character.Parent then
		return false
	end

	local attrHp = entry.character:GetAttribute("Health") or entry.character:GetAttribute("HP")
	if type(attrHp) == "number" then
		return attrHp > 0
	end

	if entry.humanoid then
		if entry.humanoid.MaxHealth > 0 then
			return entry.humanoid.Health > 0
		end
		return true
	end

	return true
end

local function findCharacterForPlayer(player)
	if not player then return nil end

	if player.Character and player.Character.Parent then
		return player.Character
	end

	local direct = Workspace:FindFirstChild(player.Name)
	if direct and direct:IsA("Model") then
		return direct
	end

	for _, folderName in ipairs(entityFolders) do
		local folder = Workspace:FindFirstChild(folderName)
		if folder then
			local m = folder:FindFirstChild(player.Name)
			if m and m:IsA("Model") then
				return m
			end
		end
	end

	return nil
end

local function buildEntryFromCharacter(char, displayName, idKey, sourcePlayer)
	if not char or not char.Parent then return nil end
	if LocalPlayer.Character and char == LocalPlayer.Character then return nil end
	if char.Name == LocalPlayer.Name then return nil end

	local humanoid = char:FindFirstChildOfClass("Humanoid")
	local rootPart =
		char:FindFirstChild("HumanoidRootPart")
		or char:FindFirstChild("UpperTorso")
		or char:FindFirstChild("Torso")
		or char:FindFirstChild("LowerTorso")
		or char.PrimaryPart
		or char:FindFirstChildWhichIsA("BasePart")

	if not rootPart then
		return nil
	end

	local head = char:FindFirstChild("Head") or rootPart

	return {
		key = idKey,
		player = sourcePlayer or Players:GetPlayerFromCharacter(char),
		name = displayName or char.Name,
		character = char,
		humanoid = humanoid,
		rootPart = rootPart,
		head = head,
		upperTorso = char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso") or rootPart,
		leftFoot = char:FindFirstChild("LeftFoot") or char:FindFirstChild("Left Leg"),
		rightFoot = char:FindFirstChild("RightFoot") or char:FindFirstChild("Right Leg")
	}
end

local function ensurePlayerCache(player)
	if not player or player == LocalPlayer or not player.Parent then
		if player then playerCache[player.UserId] = nil end
		return nil
	end

	local char = findCharacterForPlayer(player)
	local entry = buildEntryFromCharacter(char, player.Name, player.UserId, player)
	playerCache[player.UserId] = entry
	return entry
end

local function getAllTargetEntries(filterTeammates)
	local list = {}
	local seenChars = {}

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LocalPlayer then
			local d = ensurePlayerCache(player)
			if d and d.character and not seenChars[d.character] then
				if not shouldIgnoreForAim(d, filterTeammates) then
					seenChars[d.character] = true
					table.insert(list, d)
				end
			end
		end
	end

	for _, folderName in ipairs(entityFolders) do
		local folder = Workspace:FindFirstChild(folderName)
		if folder then
			for _, child in ipairs(folder:GetChildren()) do
				if child:IsA("Model") and not seenChars[child] then
					local d = buildEntryFromCharacter(child, child.Name, child, nil)
					if d and not shouldIgnoreForAim(d, filterTeammates) then
						seenChars[child] = true
						table.insert(list, d)
					end
				end
			end
		end
	end

	return list
end

local function getAimPositionForPart(cacheEntry, partName)
	if not cacheEntry then return nil end
	local head = cacheEntry.head
	local torso = cacheEntry.upperTorso
	local root = cacheEntry.rootPart

	if partName == "Head" then
		return (head and head.Position) or (root and root.Position)
	elseif partName == "Neck" then
		if head and torso then
			return head.Position:Lerp(torso.Position, 0.45)
		elseif head then
			return head.Position - Vector3.new(0, 0.65, 0)
		end
	elseif partName == "Chest" then
		if torso then
			return torso.Position
		elseif root then
			return root.Position + Vector3.new(0, 0.4, 0)
		end
	elseif partName == "Feet" then
		local lf = cacheEntry.leftFoot
		local rf = cacheEntry.rightFoot
		if lf and rf then
			return (lf.Position + rf.Position) * 0.5
		elseif lf then
			return lf.Position
		elseif rf then
			return rf.Position
		elseif root then
			return root.Position - Vector3.new(0, 2.6, 0)
		end
	end

	return root and root.Position or nil
end

local function getAimPosition(cacheEntry)
	return getAimPositionForPart(cacheEntry, targetBodyParts[targetBodyIndex])
end

local function getSilentAimPosition(cacheEntry)
	return getAimPositionForPart(cacheEntry, silentTargetParts[silentTargetIndex])
end

local function findVehicleModelForEntry(cacheEntry)
	local char = cacheEntry and cacheEntry.character
	local hum = cacheEntry and cacheEntry.humanoid
	local root = cacheEntry and cacheEntry.rootPart
	if not char or not root then return nil end

	local seat = hum and hum.SeatPart
	if seat and seat:IsA("BasePart") then
		local model = seat:FindFirstAncestorOfClass("Model")
		if model and model ~= char then
			return model
		end
		return seat.Parent
	end

	local anc = char.Parent
	while anc and anc ~= Workspace do
		if anc:IsA("Model") then
			if anc:FindFirstChildOfClass("VehicleSeat") or nameLooksLikeVehicle(anc.Name) then
				return anc
			end
		elseif anc:IsA("Folder") and nameLooksLikeVehicle(anc.Name) then
			return anc
		end
		anc = anc.Parent
	end

	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = { char }

	local nearbyParts = Workspace:GetPartBoundsInRadius(root.Position, 6.5, overlapParams)
	for _, part in ipairs(nearbyParts) do
		if part:IsA("VehicleSeat") or part:IsA("Seat") then
			local m = part:FindFirstAncestorOfClass("Model")
			return (m and m ~= char) and m or part.Parent
		end
		local m = part:FindFirstAncestorOfClass("Model")
		if m and m ~= char and nameLooksLikeVehicle(m.Name) then
			return m
		end
	end

	return nil
end

local function isEntryInVehicle(cacheEntry)
	local hum = cacheEntry and cacheEntry.humanoid
	if hum and (hum.SeatPart ~= nil or hum.Sit) then
		return true
	end
	return findVehicleModelForEntry(cacheEntry) ~= nil
end

local function hasLineOfSight(originPos, targetPos, ignoreA, ignoreB, extraIgnore, bypassWall)
	if bypassWall then
		return true
	end

	local filter = {}
	if ignoreA then table.insert(filter, ignoreA) end
	if ignoreB then table.insert(filter, ignoreB) end
	if extraIgnore then table.insert(filter, extraIgnore) end
	sharedRaycastParams.FilterDescendantsInstances = filter

	local currentOrigin = originPos

	for _ = 1, 5 do
		local remaining = targetPos - currentOrigin
		if remaining.Magnitude <= 0.05 then
			return true
		end
		local result = Workspace:Raycast(currentOrigin, remaining, sharedRaycastParams)
		if not result then
			return true
		end
		if ignoreB and result.Instance:IsDescendantOf(ignoreB) then
			return true
		end
		if extraIgnore and result.Instance:IsDescendantOf(extraIgnore) then
			return true
		end
		if result.Instance:IsA("BasePart") and (not result.Instance.CanCollide or result.Instance.Transparency >= 0.95) then
			table.insert(filter, result.Instance)
			sharedRaycastParams.FilterDescendantsInstances = filter
			currentOrigin = result.Position + remaining.Unit * 0.05
		else
			return false
		end
	end

	return false
end

-- === ESP Functions ===

local function cleanUpEsp(player)
	local list = espInstances[player.UserId]
	if list then
		if list.highlight and list.highlight.Parent then
			list.highlight:Destroy()
		end
		if list.billboard and list.billboard.Parent then
			list.billboard:Destroy()
		end
		espInstances[player.UserId] = nil
	end
end

local function createEspElements(player, data)
	if player == LocalPlayer then return end
	if not data then
		data = ensurePlayerCache(player)
	end
	if not data or not data.character or not data.rootPart then return end

	local existing = espInstances[player.UserId]
	if existing then
		if existing.highlight and existing.highlight.Parent and existing.billboard and existing.billboard.Parent then
			return
		end
		cleanUpEsp(player)
	end

	local baseColor = getAutomaticEspColor(data, teamCheckEnabled)

	local highlight = Instance.new("Highlight")
	highlight.Name = "ESP_Highlight"
	highlight.FillColor = baseColor
	highlight.OutlineColor = baseColor
	highlight.FillTransparency = 0.65
	highlight.OutlineTransparency = 0
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Enabled = false
	highlight.Parent = data.character

	local billboardGui = Instance.new("BillboardGui")
	billboardGui.Name = "ESP_Billboard"
	billboardGui.Size = UDim2.new(4, 0, 2, 0)
	billboardGui.StudsOffset = Vector3.new(0, 3.5, 0)
	billboardGui.AlwaysOnTop = true
	billboardGui.Enabled = false
	billboardGui.Parent = data.rootPart

	local containerFrame = Instance.new("Frame")
	containerFrame.Name = "Container"
	containerFrame.Size = UDim2.new(1, 0, 1, 0)
	containerFrame.BackgroundTransparency = 1
	containerFrame.Parent = billboardGui

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "NameLabel"
	nameLabel.Size = UDim2.new(0.8, 0, 0.42, 0)
	nameLabel.Position = UDim2.new(0.1, 0, 0.18, 0)
	nameLabel.Text = player.Name
	nameLabel.TextColor3 = baseColor
	nameLabel.TextScaled = true
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.SourceSansBold
	nameLabel.Parent = containerFrame

	local healthBar = Instance.new("Frame")
	healthBar.Name = "HealthBar"
	healthBar.Size = UDim2.new(0.6, 0, 0.18, 0)
	healthBar.Position = UDim2.new(0.2, 0, 0.65, 0)
	healthBar.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
	healthBar.BorderSizePixel = 1
	healthBar.BorderColor3 = Color3.new(1, 1, 1)
	healthBar.Parent = containerFrame

	local healthFill = Instance.new("Frame")
	healthFill.Name = "HealthFill"
	healthFill.Size = UDim2.new(1, 0, 1, 0)
	healthFill.BackgroundColor3 = baseColor
	healthFill.BorderSizePixel = 0
	healthFill.Parent = healthBar

	espInstances[player.UserId] = {
		highlight = highlight,
		billboard = billboardGui,
		nameLabel = nameLabel,
		healthFill = healthFill
	}
end

local function updateEspElements(player, myRoot)
	local data = ensurePlayerCache(player)
	if not data then
		cleanUpEsp(player)
		return
	end

	createEspElements(player, data)
	local esp = espInstances[player.UserId]
	if not esp then return end

	local targetRoot = data.rootPart
	if not isEspActive or not isEntryAlive(data) or not targetRoot then
		esp.highlight.Enabled = false
		esp.billboard.Enabled = false
		return
	end

	local dist = (myRoot.Position - targetRoot.Position).Magnitude
	if dist > maxEspDistance then
		esp.highlight.Enabled = false
		esp.billboard.Enabled = false
		return
	end

	esp.highlight.Enabled = true
	esp.billboard.Enabled = true

	-- Team Check en ESP: NO oculta aliados, los cambia a Amarillo
	local color = getAutomaticEspColor(data, teamCheckEnabled)

	local scaleFactor = math.clamp(450 / math.max(dist, 1), 0.55, 1.9)
	esp.billboard.Size = UDim2.new(4 * scaleFactor, 0, 2 * scaleFactor, 0)

	esp.highlight.FillColor = color
	esp.highlight.OutlineColor = color
	esp.nameLabel.TextColor3 = color

	local hpRatio = 1
	local attrHp = data.character:GetAttribute("Health") or data.character:GetAttribute("HP")
	local attrMaxHp = data.character:GetAttribute("MaxHealth") or data.character:GetAttribute("MaxHP")
	if type(attrHp) == "number" then
		local maxVal = (type(attrMaxHp) == "number" and attrMaxHp > 0) and attrMaxHp or math.max(attrHp, 100)
		hpRatio = math.clamp(attrHp / maxVal, 0, 1)
	elseif data.humanoid and data.humanoid.MaxHealth > 0 then
		hpRatio = math.clamp(data.humanoid.Health / data.humanoid.MaxHealth, 0, 1)
	end

	esp.healthFill.Size = UDim2.new(hpRatio, 0, 1, 0)
	esp.healthFill.BackgroundColor3 = color
end

-- Conexiones de jugadores
local function hookPlayer(player)
	if player == LocalPlayer then return end
	if findCharacterForPlayer(player) then
		local d = ensurePlayerCache(player)
		if isEspActive and d then
			createEspElements(player, d)
		end
	end

	player.CharacterAdded:Connect(function(char)
		cleanUpEsp(player)
		char:WaitForChild("HumanoidRootPart", 5)
		char:WaitForChild("Head", 5)
		task.wait(0.05)
		local d = ensurePlayerCache(player)
		if isEspActive and d then
			createEspElements(player, d)
		end
	end)

	player.CharacterRemoving:Connect(function()
		cleanUpEsp(player)
		playerCache[player.UserId] = nil
	end)
end

for _, p in ipairs(Players:GetPlayers()) do
	hookPlayer(p)
end

Players.PlayerAdded:Connect(hookPlayer)
Players.PlayerRemoving:Connect(function(player)
	cleanUpEsp(player)
	playerCache[player.UserId] = nil
end)

-- === Aimbot & Silent Aim Logic ===

local function isEntryValidForTarget(entry, myRoot, myHead, myChar, maxDist, bypassWall, partFn, filterTeammates)
	if not entry or not entry.character or not entry.character.Parent then return false end
	if LocalPlayer.Character and entry.character == LocalPlayer.Character then return false end
	if not myRoot or not myHead then return false end

	local refreshed = buildEntryFromCharacter(entry.character, entry.name, entry.key, entry.player)
	if not refreshed then return false end
	entry.player = refreshed.player
	entry.humanoid = refreshed.humanoid
	entry.rootPart = refreshed.rootPart
	entry.head = refreshed.head
	entry.upperTorso = refreshed.upperTorso
	entry.leftFoot = refreshed.leftFoot
	entry.rightFoot = refreshed.rightFoot

	if not isEntryAlive(entry) or not entry.rootPart then return false end
	if shouldIgnoreForAim(entry, filterTeammates) then return false end

	local targetPos = partFn(entry)
	if not targetPos then return false end

	local worldDist = (myRoot.Position - entry.rootPart.Position).Magnitude
	if worldDist > maxDist then return false end

	if bypassWall or isEntryInVehicle(entry) then
		return true
	end

	local vehModel = findVehicleModelForEntry(entry)
	return hasLineOfSight(myHead.Position, targetPos, myChar, entry.character, vehModel, bypassWall)
end

local function getClosestEnemyInRadius(myRoot, myHead, myChar, radius, maxDist, bypassWall, partFn, filterTeammates)
	if not myRoot or not myHead then return nil, nil end

	local cam = Workspace.CurrentCamera
	if not cam then return nil, nil end

	local viewport = cam.ViewportSize
	local centerPoint = Vector2.new(viewport.X * 0.5, viewport.Y * 0.5)
	local closestEntry = nil
	local closestPos = nil
	local minScreenDist = radius + 1

	for _, entry in ipairs(getAllTargetEntries(filterTeammates)) do
		if not isEntryAlive(entry) or not entry.rootPart then continue end
		if shouldIgnoreForAim(entry, filterTeammates) then continue end

		local worldDist = (myRoot.Position - entry.rootPart.Position).Magnitude
		if worldDist > maxDist then continue end

		local targetPos = partFn(entry)
		if not targetPos then continue end

		local screenPoint, onScreen = cam:WorldToScreenPoint(targetPos)
		if not onScreen then continue end

		local screenDist = (Vector2.new(screenPoint.X, screenPoint.Y) - centerPoint).Magnitude
		if screenDist > radius or screenDist >= minScreenDist then continue end

		local vehModel = findVehicleModelForEntry(entry)
		if bypassWall or isEntryInVehicle(entry) or hasLineOfSight(myHead.Position, targetPos, myChar, entry.character, vehModel, bypassWall) then
			minScreenDist = screenDist
			closestEntry = entry
			closestPos = targetPos
		end
	end

	return closestEntry, closestPos
end

local function aimAtEntry(entry)
	local cam = Workspace.CurrentCamera
	if not cam or not entry then return end

	local aimPos = getAimPosition(entry)
	if not aimPos then return end

	local camPos = cam.CFrame.Position
	if (aimPos - camPos).Magnitude < 0.05 then return end

	local smoothFactor = math.clamp(1 - ((aimbotSmoothness - 1) / 99) * 0.92, 0.04, 0.96)
	local lookAtCFrame = CFrame.lookAt(camPos, aimPos)
	cam.CFrame = cam.CFrame:Lerp(lookAtCFrame, smoothFactor)
end

local function isSilentLockActive()
	if not isSilentAimEnabled then return false end
	if silentLockMode == 1 then
		return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
	elseif silentLockMode == 2 then
		return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
	else
		return true
	end
end

local function updateSilentGlobalState(entry, aimPos)
	if entry and aimPos then
		_G.MurdockSilentTarget = {
			entry = entry,
			player = entry.player,
			character = entry.character,
			part = silentTargetParts[silentTargetIndex],
			position = aimPos
		}
	else
		_G.MurdockSilentTarget = nil
	end
end

-- === Hook de Silent Aim sobre Raycast / FindPartOnRay / Mouse ===
local function getActiveSilentAimVector(originPos)
	if not isSilentLockActive() then return nil, nil end
	local target = _G.MurdockSilentTarget
	if not target or not target.position or not target.character or not target.character.Parent then
		return nil, nil
	end
	local delta = target.position - originPos
	if delta.Magnitude < 0.01 then
		return target.position, Vector3.zero
	end
	return target.position, delta.Unit
end

local function getSilentHitPart(target)
	if not target then return nil end
	local partName = target.part
	if target.character then
		if partName == "Head" then
			return target.character:FindFirstChild("Head") or target.character.PrimaryPart
		elseif partName == "Chest" or partName == "Neck" then
			return target.character:FindFirstChild("UpperTorso") or target.character:FindFirstChild("Torso") or target.character.PrimaryPart
		elseif partName == "Feet" then
			return target.character:FindFirstChild("LeftFoot") or target.character:FindFirstChild("Left Leg") or target.character.PrimaryPart
		end
	end
	return target.entry and target.entry.rootPart or nil
end

local function installSilentHooks()
	if _G.MurdockSilentHooksInstalled then return end
	_G.MurdockSilentHooksInstalled = true

	local origRaycast = Workspace.Raycast
	pcall(function()
		Workspace.Raycast = function(self, origin, direction, raycastParams)
			local aimPos, aimDir = getActiveSilentAimVector(origin)
			if aimPos and aimDir then
				local mag = (typeof(direction) == "Vector3" and direction.Magnitude > 0) and direction.Magnitude or (aimPos - origin).Magnitude
				local redirectedDir = aimDir * math.max(mag, (aimPos - origin).Magnitude + 2)
				local res = origRaycast(self, origin, redirectedDir, raycastParams)
				if res then
					return res
				end
				local hitPart = getSilentHitPart(_G.MurdockSilentTarget)
				if hitPart then
					return RaycastResult.new(hitPart, aimPos, -aimDir, Enum.Material.Plastic)
				end
			end
			return origRaycast(self, origin, direction, raycastParams)
		end
	end)

	local origFindPartOnRay = Workspace.FindPartOnRay
	pcall(function()
		Workspace.FindPartOnRay = function(self, ray, ignoreDescendantsInstance, terrainCellsAreCubes, ignoreWater)
			if typeof(ray) == "Ray" then
				local aimPos, aimDir = getActiveSilentAimVector(ray.Origin)
				if aimPos and aimDir then
					local hitPart = getSilentHitPart(_G.MurdockSilentTarget)
					if hitPart then
						return hitPart, aimPos, -aimDir, Enum.Material.Plastic
					end
					local dist = math.max(ray.Direction.Magnitude, (aimPos - ray.Origin).Magnitude + 2)
					return origFindPartOnRay(self, Ray.new(ray.Origin, aimDir * dist), ignoreDescendantsInstance, terrainCellsAreCubes, ignoreWater)
				end
			end
			return origFindPartOnRay(self, ray, ignoreDescendantsInstance, terrainCellsAreCubes, ignoreWater)
		end
	end)

	local origFindPartOnRayWithIgnoreList = Workspace.FindPartOnRayWithIgnoreList
	pcall(function()
		Workspace.FindPartOnRayWithIgnoreList = function(self, ray, ignoreDescendantsTable, terrainCellsAreCubes, ignoreWater)
			if typeof(ray) == "Ray" then
				local aimPos, aimDir = getActiveSilentAimVector(ray.Origin)
				if aimPos and aimDir then
					local hitPart = getSilentHitPart(_G.MurdockSilentTarget)
					if hitPart then
						return hitPart, aimPos, -aimDir, Enum.Material.Plastic
					end
					local dist = math.max(ray.Direction.Magnitude, (aimPos - ray.Origin).Magnitude + 2)
					return origFindPartOnRayWithIgnoreList(self, Ray.new(ray.Origin, aimDir * dist), ignoreDescendantsTable, terrainCellsAreCubes, ignoreWater)
				end
			end
			return origFindPartOnRayWithIgnoreList(self, ray, ignoreDescendantsTable, terrainCellsAreCubes, ignoreWater)
		end
	end)

	local origFindPartOnRayWithWhitelist = Workspace.FindPartOnRayWithWhitelist
	pcall(function()
		Workspace.FindPartOnRayWithWhitelist = function(self, ray, whitelistDescendantsTable, ignoreWater)
			if typeof(ray) == "Ray" then
				local aimPos, aimDir = getActiveSilentAimVector(ray.Origin)
				if aimPos and aimDir then
					local hitPart = getSilentHitPart(_G.MurdockSilentTarget)
					if hitPart then
						return hitPart, aimPos, -aimDir, Enum.Material.Plastic
					end
					local dist = math.max(ray.Direction.Magnitude, (aimPos - ray.Origin).Magnitude + 2)
					return origFindPartOnRayWithWhitelist(self, Ray.new(ray.Origin, aimDir * dist), whitelistDescendantsTable, ignoreWater)
				end
			end
			return origFindPartOnRayWithWhitelist(self, ray, whitelistDescendantsTable, ignoreWater)
		end
	end)

	pcall(function()
		local mouse = LocalPlayer:GetMouse()
		if mouse then
			local mt = getmetatable(mouse)
			if mt and mt.__index then
				local oldIndex = mt.__index
				mt.__index = function(t, k)
					if k == "Hit" and isSilentLockActive() and _G.MurdockSilentTarget and _G.MurdockSilentTarget.position then
						return CFrame.new(_G.MurdockSilentTarget.position)
					elseif k == "UnitRay" and isSilentLockActive() and _G.MurdockSilentTarget and _G.MurdockSilentTarget.position then
						local cam = Workspace.CurrentCamera
						if cam then
							local origin = cam.CFrame.Position
							local dir = (_G.MurdockSilentTarget.position - origin)
							if dir.Magnitude > 0.01 then
								return Ray.new(origin, dir.Unit)
							end
						end
					end
					return oldIndex(t, k)
				end
			end
		end
	end)
end

installSilentHooks()

-- === Constructor limpio de Crosshair ===

local function createCrosshairArt(parent, boxPx, initialColor)
	local root = Instance.new("Frame")
	root.Size = UDim2.new(0, boxPx, 0, boxPx)
	root.Position = UDim2.new(0.5, 0, 0.5, 0)
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Parent = parent

	local thick = math.max(1, math.floor(boxPx * 0.065 + 0.5))
	local halfT = math.floor(thick / 2)

	local dotPx = math.max(2, math.floor(boxPx * 0.11))
	local dot = Instance.new("Frame")
	dot.Size = UDim2.new(0, dotPx, 0, dotPx)
	dot.Position = UDim2.new(0.5, 0, 0.5, 0)
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.BackgroundColor3 = initialColor
	dot.BorderSizePixel = 0
	dot.Parent = root

	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = dot

	local armLen = math.max(3, math.floor(boxPx * 0.22))
	local gap = math.max(2, math.floor(boxPx * 0.11))

	local topLine = Instance.new("Frame")
	topLine.Size = UDim2.new(0, thick, 0, armLen)
	topLine.Position = UDim2.new(0.5, -halfT, 0.5, -(gap + armLen))
	topLine.BackgroundColor3 = initialColor
	topLine.BorderSizePixel = 0
	topLine.Parent = root

	local bottomLine = Instance.new("Frame")
	bottomLine.Size = UDim2.new(0, thick, 0, armLen)
	bottomLine.Position = UDim2.new(0.5, -halfT, 0.5, gap)
	bottomLine.BackgroundColor3 = initialColor
	bottomLine.BorderSizePixel = 0
	bottomLine.Parent = root

	local leftLine = Instance.new("Frame")
	leftLine.Size = UDim2.new(0, armLen, 0, thick)
	leftLine.Position = UDim2.new(0.5, -(gap + armLen), 0.5, -halfT)
	leftLine.BackgroundColor3 = initialColor
	leftLine.BorderSizePixel = 0
	leftLine.Parent = root

	local rightLine = Instance.new("Frame")
	rightLine.Size = UDim2.new(0, armLen, 0, thick)
	rightLine.Position = UDim2.new(0.5, gap, 0.5, -halfT)
	rightLine.BackgroundColor3 = initialColor
	rightLine.BorderSizePixel = 0
	rightLine.Parent = root

	local boxSpan = math.max(10, math.floor(boxPx * 0.56))
	local boxBorder = Instance.new("Frame")
	boxBorder.Size = UDim2.new(0, boxSpan, 0, boxSpan)
	boxBorder.Position = UDim2.new(0.5, 0, 0.5, 0)
	boxBorder.AnchorPoint = Vector2.new(0.5, 0.5)
	boxBorder.BackgroundTransparency = 1
	boxBorder.Parent = root

	local boxStroke = Instance.new("UIStroke")
	boxStroke.Color = initialColor
	boxStroke.Thickness = thick
	boxStroke.Transparency = 0.15
	boxStroke.Parent = boxBorder

	local bLen = math.max(3, math.floor(boxSpan * 0.28))
	local bHalf = math.floor(boxSpan / 2)
	local bracketParts = {}
	local corners = {
		{ x = -bHalf, y = -bHalf, ax = 0, ay = 0 },
		{ x = bHalf,  y = -bHalf, ax = 1, ay = 0 },
		{ x = -bHalf, y = bHalf,  ax = 0, ay = 1 },
		{ x = bHalf,  y = bHalf,  ax = 1, ay = 1 }
	}
	for _, c in ipairs(corners) do
		local hSeg = Instance.new("Frame")
		hSeg.Size = UDim2.new(0, bLen, 0, thick)
		hSeg.Position = UDim2.new(0.5, c.x, 0.5, c.y)
		hSeg.AnchorPoint = Vector2.new(c.ax, c.ay)
		hSeg.BackgroundColor3 = initialColor
		hSeg.BorderSizePixel = 0
		hSeg.Parent = root

		local vSeg = Instance.new("Frame")
		vSeg.Size = UDim2.new(0, thick, 0, bLen)
		vSeg.Position = UDim2.new(0.5, c.x, 0.5, c.y)
		vSeg.AnchorPoint = Vector2.new(c.ax, c.ay)
		vSeg.BackgroundColor3 = initialColor
		vSeg.BorderSizePixel = 0
		vSeg.Parent = root

		table.insert(bracketParts, hSeg)
		table.insert(bracketParts, vSeg)
	end

	local diagLen = math.max(5, math.floor(boxPx * 0.2))
	local diagOff = math.max(5, math.floor(boxPx * 0.2))
	local diagBars = {}
	local diagCfg = {
		{ dx = -diagOff, dy = -diagOff, rot = 45 },
		{ dx = diagOff,  dy = -diagOff, rot = -45 },
		{ dx = -diagOff, dy = diagOff,  rot = -45 },
		{ dx = diagOff,  dy = diagOff,  rot = 45 }
	}
	for _, cfg in ipairs(diagCfg) do
		local bar = Instance.new("Frame")
		bar.Size = UDim2.new(0, thick, 0, diagLen)
		bar.Position = UDim2.new(0.5, cfg.dx, 0.5, cfg.dy)
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Rotation = cfg.rot
		bar.BackgroundColor3 = initialColor
		bar.BorderSizePixel = 0
		bar.Parent = root
		table.insert(diagBars, bar)
	end

	local diaPx = math.max(7, math.floor(boxPx * 0.28))
	local diamond = Instance.new("Frame")
	diamond.Size = UDim2.new(0, diaPx, 0, diaPx)
	diamond.Position = UDim2.new(0.5, 0, 0.5, 0)
	diamond.AnchorPoint = Vector2.new(0.5, 0.5)
	diamond.Rotation = 45
	diamond.BackgroundTransparency = 1
	diamond.Parent = root

	local diaStroke = Instance.new("UIStroke")
	diaStroke.Color = initialColor
	diaStroke.Thickness = thick
	diaStroke.Transparency = 0.1
	diaStroke.Parent = diamond

	local function setModeAndColor(mode, col)
		dot.BackgroundColor3 = col
		topLine.BackgroundColor3 = col
		bottomLine.BackgroundColor3 = col
		leftLine.BackgroundColor3 = col
		rightLine.BackgroundColor3 = col
		boxStroke.Color = col
		diaStroke.Color = col
		for _, bp in ipairs(bracketParts) do
			bp.BackgroundColor3 = col
		end
		for _, db in ipairs(diagBars) do
			db.BackgroundColor3 = col
		end

		if mode == "Small Cross" then
			local shortArm = math.max(2, math.floor(armLen * 0.65))
			topLine.Size = UDim2.new(0, thick, 0, shortArm)
			bottomLine.Size = UDim2.new(0, thick, 0, shortArm)
			leftLine.Size = UDim2.new(0, shortArm, 0, thick)
			rightLine.Size = UDim2.new(0, shortArm, 0, thick)
			topLine.Position = UDim2.new(0.5, -halfT, 0.5, -(gap + shortArm))
			bottomLine.Position = UDim2.new(0.5, -halfT, 0.5, gap)
			leftLine.Position = UDim2.new(0.5, -(gap + shortArm), 0.5, -halfT)
			rightLine.Position = UDim2.new(0.5, gap, 0.5, -halfT)
		elseif mode == "Gap Cross" then
			local wideGap = gap + math.max(2, math.floor(boxPx * 0.08))
			topLine.Size = UDim2.new(0, thick, 0, armLen)
			bottomLine.Size = UDim2.new(0, thick, 0, armLen)
			leftLine.Size = UDim2.new(0, armLen, 0, thick)
			rightLine.Size = UDim2.new(0, armLen, 0, thick)
			topLine.Position = UDim2.new(0.5, -halfT, 0.5, -(wideGap + armLen))
			bottomLine.Position = UDim2.new(0.5, -halfT, 0.5, wideGap)
			leftLine.Position = UDim2.new(0.5, -(wideGap + armLen), 0.5, -halfT)
			rightLine.Position = UDim2.new(0.5, wideGap, 0.5, -halfT)
		else
			topLine.Size = UDim2.new(0, thick, 0, armLen)
			bottomLine.Size = UDim2.new(0, thick, 0, armLen)
			leftLine.Size = UDim2.new(0, armLen, 0, thick)
			rightLine.Size = UDim2.new(0, armLen, 0, thick)
			topLine.Position = UDim2.new(0.5, -halfT, 0.5, -(gap + armLen))
			bottomLine.Position = UDim2.new(0.5, -halfT, 0.5, gap)
			leftLine.Position = UDim2.new(0.5, -(gap + armLen), 0.5, -halfT)
			rightLine.Position = UDim2.new(0.5, gap, 0.5, -halfT)
		end

		dot.Visible = (mode == "Dot" or mode == "Cross + Dot" or mode == "Clean Reticle")
		topLine.Visible = (mode == "Small Cross" or mode == "Classic Cross" or mode == "Cross + Dot" or mode == "Gap Cross" or mode == "Clean Reticle")
		bottomLine.Visible = (mode == "Small Cross" or mode == "Classic Cross" or mode == "Cross + Dot" or mode == "Gap Cross" or mode == "T-Shape" or mode == "Clean Reticle")
		leftLine.Visible = (mode == "Small Cross" or mode == "Classic Cross" or mode == "Cross + Dot" or mode == "Gap Cross" or mode == "T-Shape" or mode == "Clean Reticle")
		rightLine.Visible = (mode == "Small Cross" or mode == "Classic Cross" or mode == "Cross + Dot" or mode == "Gap Cross" or mode == "T-Shape" or mode == "Clean Reticle")
		boxBorder.Visible = (mode == "Thin Box")
		for _, bp in ipairs(bracketParts) do
			bp.Visible = (mode == "Corner Brackets")
		end
		for _, db in ipairs(diagBars) do
			db.Visible = (mode == "Diagonal X")
		end
		diamond.Visible = (mode == "Tiny Diamond" or mode == "Clean Reticle")
	end

	return {
		root = root,
		setModeAndColor = setModeAndColor
	}
end

-- === UI Slider Builder ===

local function createSlider(parent, order, titlePrefix, minVal, maxVal, stepVal, initialVal, suffix, onChanged)
	local container = Instance.new("Frame")
	container.Size = UDim2.new(0.94, 0, 0, 42)
	container.BackgroundColor3 = Color3.fromRGB(32, 32, 38)
	container.BackgroundTransparency = 0.12
	container.BorderSizePixel = 0
	container.Active = true
	container.ZIndex = 112
	container.LayoutOrder = order
	container.Parent = parent

	local cCorner = Instance.new("UICorner")
	cCorner.CornerRadius = UDim.new(0, 6)
	cCorner.Parent = container

	local headerRow = Instance.new("TextLabel")
	headerRow.Size = UDim2.new(1, -14, 0, 17)
	headerRow.Position = UDim2.new(0, 7, 0, 2)
	headerRow.Text = string.format("%s: %s%s", titlePrefix, tostring(initialVal), suffix or "")
	headerRow.TextColor3 = Color3.fromRGB(240, 240, 245)
	headerRow.BackgroundTransparency = 1
	headerRow.Font = Enum.Font.SourceSansBold
	headerRow.TextSize = 14
	headerRow.TextXAlignment = Enum.TextXAlignment.Left
	headerRow.ZIndex = 113
	headerRow.Parent = container

	local track = Instance.new("TextButton")
	track.Size = UDim2.new(1, -16, 0, 11)
	track.Position = UDim2.new(0, 8, 0, 24)
	track.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
	track.BorderSizePixel = 0
	track.Text = ""
	track.Active = true
	track.AutoButtonColor = false
	track.ZIndex = 114
	track.Parent = container

	local tCorner = Instance.new("UICorner")
	tCorner.CornerRadius = UDim.new(1, 0)
	tCorner.Parent = track

	local ratio = math.clamp((initialVal - minVal) / math.max(maxVal - minVal, 1), 0, 1)

	local fill = Instance.new("Frame")
	fill.Size = UDim2.new(ratio, 0, 1, 0)
	fill.BackgroundColor3 = Color3.fromRGB(0, 185, 110)
	fill.BorderSizePixel = 0
	fill.ZIndex = 115
	fill.Parent = track

	local fCorner = Instance.new("UICorner")
	fCorner.CornerRadius = UDim.new(1, 0)
	fCorner.Parent = fill

	local knob = Instance.new("Frame")
	knob.Size = UDim2.new(0, 14, 0, 14)
	knob.Position = UDim2.new(ratio, 0, 0.5, 0)
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.BackgroundColor3 = Color3.fromRGB(250, 250, 250)
	knob.BorderSizePixel = 0
	knob.ZIndex = 116
	knob.Parent = track

	local kCorner = Instance.new("UICorner")
	kCorner.CornerRadius = UDim.new(1, 0)
	kCorner.Parent = knob

	local dragging = false

	local function applyValue(val)
		local stepped = math.floor((val / stepVal) + 0.5) * stepVal
		local clamped = math.clamp(stepped, minVal, maxVal)
		local r = (clamped - minVal) / math.max(maxVal - minVal, 1)
		fill.Size = UDim2.new(r, 0, 1, 0)
		knob.Position = UDim2.new(r, 0, 0.5, 0)
		headerRow.Text = string.format("%s: %s%s", titlePrefix, tostring(clamped), suffix or "")
		onChanged(clamped)
	end

	local function updateFromX(inputX)
		local absPos = track.AbsolutePosition.X
		local absSize = math.max(track.AbsoluteSize.X, 1)
		local r = math.clamp((inputX - absPos) / absSize, 0, 1)
		applyValue(minVal + r * (maxVal - minVal))
	end

	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = true
			updateFromX(input.Position.X)
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
			updateFromX(input.Position.X)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = false
		end
	end)

	return {
		setValue = applyValue
	}
end

-- === GUI Multi-Ventana ===

local function createMenu()
	local gui = Instance.new("ScreenGui")
	gui.Name = "MurdockPanel_GUI"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1000
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = PlayerGui

	local screenCrosshairHolder = Instance.new("Frame")
	screenCrosshairHolder.Name = "ScreenCrosshairHolder"
	screenCrosshairHolder.Size = UDim2.new(0, 48, 0, 48)
	screenCrosshairHolder.Position = UDim2.new(0.5, 0, 0.5, 0)
	screenCrosshairHolder.AnchorPoint = Vector2.new(0.5, 0.5)
	screenCrosshairHolder.BackgroundTransparency = 1
	screenCrosshairHolder.Visible = false
	screenCrosshairHolder.ZIndex = 101
	screenCrosshairHolder.Parent = gui

	local screenCrosshair = createCrosshairArt(screenCrosshairHolder, 48, getFovColor(fovColorIndex))

	local fovCircle = Instance.new("Frame")
	fovCircle.Name = "FOVCircle"
	fovCircle.Size = UDim2.new(0, fovRadius * 2, 0, fovRadius * 2)
	fovCircle.Position = UDim2.new(0.5, 0, 0.5, 0)
	fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
	fovCircle.BackgroundTransparency = 1
	fovCircle.BorderSizePixel = 0
	fovCircle.ZIndex = 100
	fovCircle.Visible = false
	fovCircle.Parent = gui

	local fovStroke = Instance.new("UIStroke")
	fovStroke.Color = getFovColor(fovColorIndex)
	fovStroke.Thickness = 2
	fovStroke.Transparency = 0.35
	fovStroke.Parent = fovCircle

	local fovCorner = Instance.new("UICorner")
	fovCorner.CornerRadius = UDim.new(1, 0)
	fovCorner.Parent = fovCircle

	local silentFovCircle = Instance.new("Frame")
	silentFovCircle.Name = "SilentFOVCircle"
	silentFovCircle.Size = UDim2.new(0, silentFovRadius * 2, 0, silentFovRadius * 2)
	silentFovCircle.Position = UDim2.new(0.5, 0, 0.5, 0)
	silentFovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
	silentFovCircle.BackgroundTransparency = 1
	silentFovCircle.BorderSizePixel = 0
	silentFovCircle.ZIndex = 99
	silentFovCircle.Visible = false
	silentFovCircle.Parent = gui

	local silentFovStroke = Instance.new("UIStroke")
	silentFovStroke.Color = getFovColor(silentColorIndex)
	silentFovStroke.Thickness = 2
	silentFovStroke.Transparency = 0.3
	silentFovStroke.Parent = silentFovCircle

	local silentFovCorner = Instance.new("UICorner")
	silentFovCorner.CornerRadius = UDim.new(1, 0)
	silentFovCorner.Parent = silentFovCircle

	local silentTargetRing = Instance.new("Frame")
	silentTargetRing.Name = "SilentTargetRing"
	silentTargetRing.Size = UDim2.new(0, 18, 0, 18)
	silentTargetRing.AnchorPoint = Vector2.new(0.5, 0.5)
	silentTargetRing.BackgroundTransparency = 1
	silentTargetRing.Visible = false
	silentTargetRing.ZIndex = 102
	silentTargetRing.Parent = gui

	local ringStroke = Instance.new("UIStroke")
	ringStroke.Color = getFovColor(silentColorIndex)
	ringStroke.Thickness = 2
	ringStroke.Parent = silentTargetRing

	local ringCorner = Instance.new("UICorner")
	ringCorner.CornerRadius = UDim.new(1, 0)
	ringCorner.Parent = silentTargetRing

	local topBarButton = Instance.new("TextButton")
	topBarButton.Name = "TopBarButton"
	topBarButton.Size = UDim2.new(0, 410, 0, 34)
	topBarButton.Position = UDim2.new(0.5, 0, 0, 8)
	topBarButton.AnchorPoint = Vector2.new(0.5, 0)
	topBarButton.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
	topBarButton.BorderSizePixel = 0
	topBarButton.Text = ""
	topBarButton.Active = true
	topBarButton.AutoButtonColor = true
	topBarButton.ZIndex = 130
	topBarButton.Parent = gui

	local topBarCorner = Instance.new("UICorner")
	topBarCorner.CornerRadius = UDim.new(0, 8)
	topBarCorner.Parent = topBarButton

	local topBarStroke = Instance.new("UIStroke")
	topBarStroke.Color = Color3.fromRGB(0, 185, 110)
	topBarStroke.Thickness = 1.5
	topBarStroke.Parent = topBarButton

	local topBarTitle = Instance.new("TextLabel")
	topBarTitle.Size = UDim2.new(0.5, 0, 1, 0)
	topBarTitle.Position = UDim2.new(0, 10, 0, 0)
	topBarTitle.Text = "Murdock PANEL  [-]"
	topBarTitle.TextColor3 = Color3.fromRGB(240, 240, 245)
	topBarTitle.BackgroundTransparency = 1
	topBarTitle.Font = Enum.Font.SourceSansBold
	topBarTitle.TextSize = 15
	topBarTitle.TextXAlignment = Enum.TextXAlignment.Left
	topBarTitle.ZIndex = 131
	topBarTitle.Parent = topBarButton

	local perfLabel = Instance.new("TextLabel")
	perfLabel.Name = "PerfLabel"
	perfLabel.Size = UDim2.new(0.46, 0, 1, 0)
	perfLabel.Position = UDim2.new(0.52, 0, 0, 0)
	perfLabel.Text = "FPS: 60 | Ping: 0 ms"
	perfLabel.TextColor3 = Color3.fromRGB(0, 220, 140)
	perfLabel.BackgroundTransparency = 1
	perfLabel.Font = Enum.Font.SourceSansBold
	perfLabel.TextSize = 14
	perfLabel.TextXAlignment = Enum.TextXAlignment.Right
	perfLabel.ZIndex = 131
	perfLabel.Parent = topBarButton

	local panelContainer = Instance.new("Frame")
	panelContainer.Name = "PanelContainer"
	panelContainer.Size = UDim2.new(0, 410, 0, 470)
	panelContainer.Position = UDim2.new(0.5, 0, 0, 46)
	panelContainer.AnchorPoint = Vector2.new(0.5, 0)
	panelContainer.BackgroundColor3 = Color3.fromRGB(22, 22, 26)
	panelContainer.BackgroundTransparency = (customBackgroundImageId ~= "") and 1 or 0.1
	panelContainer.BorderSizePixel = 0
	panelContainer.Active = true
	panelContainer.Visible = isPanelExpanded
	panelContainer.ZIndex = 110
	panelContainer.Parent = gui

	local panelCorner = Instance.new("UICorner")
	panelCorner.CornerRadius = UDim.new(0, 8)
	panelCorner.Parent = panelContainer

	local panelStroke = Instance.new("UIStroke")
	panelStroke.Color = Color3.fromRGB(60, 60, 72)
	panelStroke.Thickness = 1
	panelStroke.Parent = panelContainer

	local bgImage = Instance.new("ImageLabel")
	bgImage.Name = "PanelBackgroundImage"
	bgImage.Size = UDim2.new(1, 0, 1, 0)
	bgImage.BackgroundTransparency = 1
	bgImage.Image = customBackgroundImageId
	bgImage.ImageColor3 = Color3.new(1, 1, 1)
	bgImage.ScaleType = Enum.ScaleType.Crop
	bgImage.Visible = (customBackgroundImageId ~= "")
	bgImage.ZIndex = 109
	bgImage.Parent = panelContainer

	local bgCorner = Instance.new("UICorner")
	bgCorner.CornerRadius = UDim.new(0, 8)
	bgCorner.Parent = bgImage

	local tabBar = Instance.new("Frame")
	tabBar.Name = "TabBar"
	tabBar.Size = UDim2.new(1, -12, 0, 32)
	tabBar.Position = UDim2.new(0, 6, 0, 6)
	tabBar.BackgroundTransparency = 1
	tabBar.ZIndex = 115
	tabBar.Parent = panelContainer

	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.Padding = UDim.new(0, 5)
	tabLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	tabLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	tabLayout.Parent = tabBar

	local tabNames = { "Aimbot", "Silent Aim", "Visuals", "Config" }
	local tabButtons = {}
	local tabPages = {}

	local function createTabPage(name)
		local page = Instance.new("ScrollingFrame")
		page.Name = name .. "_Page"
		page.Size = UDim2.new(1, -8, 1, -48)
		page.Position = UDim2.new(0, 4, 0, 42)
		page.BackgroundTransparency = 1
		page.BorderSizePixel = 0
		page.ScrollBarThickness = 4
		page.CanvasSize = UDim2.new(0, 0, 0, 0)
		page.AutomaticCanvasSize = Enum.AutomaticSize.Y
		page.Visible = (name == activeTabName)
		page.ZIndex = 111
		page.Parent = panelContainer

		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 6)
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = page

		local spacer = Instance.new("Frame")
		spacer.Size = UDim2.new(1, 0, 0, 8)
		spacer.BackgroundTransparency = 1
		spacer.LayoutOrder = 99
		spacer.Parent = page

		tabPages[name] = page
		return page
	end

	local aimbotPage = createTabPage("Aimbot")
	local silentPage = createTabPage("Silent Aim")
	local visualsPage = createTabPage("Visuals")
	local configPage = createTabPage("Config")

	local function switchTab(name)
		activeTabName = name
		for tName, page in pairs(tabPages) do
			page.Visible = (tName == name)
		end
		for tName, btn in pairs(tabButtons) do
			if tName == name then
				btn.BackgroundColor3 = Color3.fromRGB(0, 165, 95)
				btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			else
				btn.BackgroundColor3 = Color3.fromRGB(36, 38, 46)
				btn.TextColor3 = Color3.fromRGB(195, 200, 212)
			end
		end
	end

	for _, tName in ipairs(tabNames) do
		local tBtn = Instance.new("TextButton")
		tBtn.Size = UDim2.new(0.24, -1, 1, 0)
		tBtn.Text = tName
		tBtn.Font = Enum.Font.SourceSansBold
		tBtn.TextSize = 13
		tBtn.BorderSizePixel = 0
		tBtn.ZIndex = 116
		tBtn.Parent = tabBar

		local tCorner = Instance.new("UICorner")
		tCorner.CornerRadius = UDim.new(0, 6)
		tCorner.Parent = tBtn

		tBtn.MouseButton1Click:Connect(function()
			switchTab(tName)
		end)
		tabButtons[tName] = tBtn
	end

	local function makeButton(parent, order, text, bgColor)
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.new(0.94, 0, 0, 32)
		btn.Text = text
		btn.BackgroundColor3 = bgColor or Color3.fromRGB(42, 42, 48)
		btn.BackgroundTransparency = 0.12
		btn.TextColor3 = Color3.fromRGB(240, 240, 245)
		btn.Font = Enum.Font.SourceSansBold
		btn.TextSize = 14
		btn.BorderSizePixel = 0
		btn.Active = true
		btn.ZIndex = 112
		btn.LayoutOrder = order
		btn.Parent = parent

		local bCorner = Instance.new("UICorner")
		bCorner.CornerRadius = UDim.new(0, 6)
		bCorner.Parent = btn
		return btn
	end

	-- ============================================
	-- VENTANA 1: AIMBOT + FILTROS DE EXCLUSIÓN
	-- ============================================
	local aimbotButton = makeButton(aimbotPage, 1, "AIMBOT: OFF")
	local wallbangButton = makeButton(aimbotPage, 2, "Wallbang: OFF", Color3.fromRGB(44, 48, 62))
	local targetPartButton = makeButton(aimbotPage, 3, "Aim Target: " .. targetBodyParts[targetBodyIndex], Color3.fromRGB(44, 48, 62))
	local aimDistSlider = createSlider(aimbotPage, 4, "Aimbot Max Dist", 50, 5000, 50, maxAimbotDistance, " studs", function(val)
		maxAimbotDistance = val
	end)
	local aimSmoothSlider = createSlider(aimbotPage, 5, "Aimbot Smooth", 1, 100, 1, aimbotSmoothness, "%", function(val)
		aimbotSmoothness = val
	end)
	local lockMouseButton = makeButton(aimbotPage, 6, "Lock: Right Click", Color3.fromRGB(48, 48, 60))
	local aimFovSlider = createSlider(aimbotPage, 7, "Aimbot FOV Radius", 0, 500, 5, fovRadius, " px", function(val)
		fovRadius = val
		fovCircle.Size = UDim2.new(0, fovRadius * 2, 0, fovRadius * 2)
	end)

	local filterHeader = Instance.new("TextLabel")
	filterHeader.Size = UDim2.new(0.94, 0, 0, 20)
	filterHeader.BackgroundTransparency = 1
	filterHeader.Text = "No pegar Aimbot / Silent a:"
	filterHeader.TextColor3 = Color3.fromRGB(185, 195, 215)
	filterHeader.Font = Enum.Font.SourceSansBold
	filterHeader.TextSize = 13
	filterHeader.TextXAlignment = Enum.TextXAlignment.Left
	filterHeader.LayoutOrder = 8
	filterHeader.ZIndex = 112
	filterHeader.Parent = aimbotPage

	local roleFilterRow = Instance.new("Frame")
	roleFilterRow.Size = UDim2.new(0.94, 0, 0, 32)
	roleFilterRow.BackgroundTransparency = 1
	roleFilterRow.LayoutOrder = 9
	roleFilterRow.ZIndex = 112
	roleFilterRow.Parent = aimbotPage

	local rfLayout = Instance.new("UIListLayout")
	rfLayout.FillDirection = Enum.FillDirection.Horizontal
	rfLayout.Padding = UDim.new(0, 5)
	rfLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	rfLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	rfLayout.Parent = roleFilterRow

	local function makeRoleChip(text)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(0.325, 0, 1, 0)
		b.BackgroundColor3 = Color3.fromRGB(40, 42, 50)
		b.TextColor3 = Color3.fromRGB(235, 238, 245)
		b.Font = Enum.Font.SourceSansBold
		b.TextSize = 13
		b.Text = text
		b.BorderSizePixel = 0
		b.ZIndex = 113
		b.Parent = roleFilterRow
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 6)
		c.Parent = b
		return b
	end

	local ignorePoliceBtn = makeRoleChip("Police: OFF")
	local ignoreCivilBtn = makeRoleChip("Civil: OFF")
	local ignoreCriminalBtn = makeRoleChip("Criminal: OFF")

	local ignoreDownedBtn = makeButton(aimbotPage, 10, "Ignorar Caídos: ON", Color3.fromRGB(165, 80, 30))

	-- ============================================
	-- VENTANA 2: SILENT AIM
	-- ============================================
	local silentButton = makeButton(silentPage, 1, "SILENT AIM: OFF")
	local silentWallbangButton = makeButton(silentPage, 2, "Silent Wallbang: OFF", Color3.fromRGB(44, 48, 62))
	local silentTargetPartButton = makeButton(silentPage, 3, "Silent Target: " .. silentTargetParts[silentTargetIndex], Color3.fromRGB(44, 48, 62))
	local silentDistSlider = createSlider(silentPage, 4, "Silent Max Dist", 50, 5000, 50, silentMaxDistance, " studs", function(val)
		silentMaxDistance = val
	end)
	local silentFovSlider = createSlider(silentPage, 5, "Silent FOV Radius", 0, 500, 5, silentFovRadius, " px", function(val)
		silentFovRadius = val
		silentFovCircle.Size = UDim2.new(0, silentFovRadius * 2, 0, silentFovRadius * 2)
	end)
	local silentLockButton = makeButton(silentPage, 6, "Silent Lock: " .. silentLockModes[silentLockMode], Color3.fromRGB(48, 48, 60))
	local silentColorButton = makeButton(silentPage, 7, "Silent Ring Color: " .. fovColorNames[silentColorIndex], Color3.fromRGB(44, 48, 62))

	-- ============================================
	-- VENTANA 3: VISUALS (ESP automático por RRRole + Team Check + FOV/Crosshair)
	-- ============================================
	local espButton = makeButton(visualsPage, 1, "ESP: OFF")
	local teamCheckButton = makeButton(visualsPage, 2, "Team Check: ON", Color3.fromRGB(0, 135, 165))
	local espDistSlider = createSlider(visualsPage, 3, "ESP Max Dist", 50, 5000, 50, maxEspDistance, " studs", function(val)
		maxEspDistance = val
	end)
	local fovColorButton = makeButton(visualsPage, 4, "FOV/CH Color: " .. fovColorNames[fovColorIndex], Color3.fromRGB(44, 48, 62))
	local crosshairButton = makeButton(visualsPage, 5, "Crosshair: " .. crosshairModes[crosshairIndex], Color3.fromRGB(44, 48, 62))

	local teamLegendLabel = Instance.new("TextLabel")
	teamLegendLabel.Size = UDim2.new(0.94, 0, 0, 54)
	teamLegendLabel.BackgroundColor3 = Color3.fromRGB(28, 29, 36)
	teamLegendLabel.TextColor3 = Color3.fromRGB(210, 215, 225)
	teamLegendLabel.Font = Enum.Font.SourceSans
	teamLegendLabel.TextSize = 12
	teamLegendLabel.TextXAlignment = Enum.TextXAlignment.Left
	teamLegendLabel.TextYAlignment = Enum.TextYAlignment.Top
	teamLegendLabel.TextWrapped = true
	teamLegendLabel.Text =
		"ESP Automático (RRRole):\n" ..
		"• Policía: Azul  |  Aliado / Team Check: Amarillo\n" ..
		"• Criminal: Rojo  |  Civil / Neutral: Blanco"
	teamLegendLabel.LayoutOrder = 6
	teamLegendLabel.ZIndex = 112
	teamLegendLabel.Parent = visualsPage

	local legendCorner = Instance.new("UICorner")
	legendCorner.CornerRadius = UDim.new(0, 6)
	legendCorner.Parent = teamLegendLabel

	-- ============================================
	-- VENTANA 4: CONFIG (Guardar / Cargar JSON)
	-- ============================================
	local saveConfigBtn = makeButton(configPage, 1, "Guardar Configuración", Color3.fromRGB(0, 145, 85))
	local loadConfigBtn = makeButton(configPage, 2, "Cargar Configuración", Color3.fromRGB(48, 95, 165))

	local configDataBox = Instance.new("TextBox")
	configDataBox.Size = UDim2.new(0.94, 0, 0, 120)
	configDataBox.BackgroundColor3 = Color3.fromRGB(16, 17, 22)
	configDataBox.TextColor3 = Color3.fromRGB(220, 225, 235)
	configDataBox.PlaceholderColor3 = Color3.fromRGB(130, 135, 150)
	configDataBox.PlaceholderText = "Aquí aparecerá el JSON guardado o pega uno para cargarlo..."
	configDataBox.Text = ""
	configDataBox.ClearTextOnFocus = false
	configDataBox.MultiLine = true
	configDataBox.TextWrapped = true
	configDataBox.TextXAlignment = Enum.TextXAlignment.Left
	configDataBox.TextYAlignment = Enum.TextYAlignment.Top
	configDataBox.Font = Enum.Font.Code
	configDataBox.TextSize = 12
	configDataBox.BorderSizePixel = 0
	configDataBox.LayoutOrder = 3
	configDataBox.ZIndex = 112
	configDataBox.Parent = configPage

	local cfgBoxCorner = Instance.new("UICorner")
	cfgBoxCorner.CornerRadius = UDim.new(0, 6)
	cfgBoxCorner.Parent = configDataBox

	-- === Funciones de estado y sincronización ===
	local function syncFilterButtons()
		ignorePoliceBtn.Text = ignorePolice and "Police: IGN" or "Police: ON"
		ignorePoliceBtn.BackgroundColor3 = ignorePolice and Color3.fromRGB(190, 60, 60) or Color3.fromRGB(40, 42, 50)

		ignoreCivilBtn.Text = ignoreCivil and "Civil: IGN" or "Civil: ON"
		ignoreCivilBtn.BackgroundColor3 = ignoreCivil and Color3.fromRGB(190, 60, 60) or Color3.fromRGB(40, 42, 50)

		ignoreCriminalBtn.Text = ignoreCriminal and "Criminal: IGN" or "Criminal: ON"
		ignoreCriminalBtn.BackgroundColor3 = ignoreCriminal and Color3.fromRGB(190, 60, 60) or Color3.fromRGB(40, 42, 50)

		ignoreDownedBtn.Text = ignoreDowned and "Ignorar Caídos: ON" or "Ignorar Caídos: OFF"
		ignoreDownedBtn.BackgroundColor3 = ignoreDowned and Color3.fromRGB(165, 80, 30) or Color3.fromRGB(44, 48, 62)
	end

	local function applyEspState(active)
		isEspActive = active
		if isEspActive then
			espButton.Text = "ESP: ON"
			espButton.BackgroundColor3 = Color3.fromRGB(0, 155, 80)
			for _, player in ipairs(Players:GetPlayers()) do
				if player ~= LocalPlayer then
					local d = ensurePlayerCache(player)
					if d then createEspElements(player, d) end
				end
			end
		else
			espButton.Text = "ESP: OFF"
			espButton.BackgroundColor3 = Color3.fromRGB(42, 42, 48)
			for _, player in ipairs(Players:GetPlayers()) do
				cleanUpEsp(player)
			end
		end
	end

	local function applyTeamCheckState(active)
		teamCheckEnabled = active
		currentAimbotTarget = nil
		currentSilentTarget = nil
		updateSilentGlobalState(nil, nil)
		teamCheckButton.Text = active and "Team Check: ON" or "Team Check: OFF"
		teamCheckButton.BackgroundColor3 = active and Color3.fromRGB(0, 135, 165) or Color3.fromRGB(44, 48, 62)
	end

	local function applyAimbotState(active)
		isAimbotEnabled = active
		if isAimbotEnabled then
			aimbotButton.Text = "AIMBOT: ON"
			aimbotButton.BackgroundColor3 = Color3.fromRGB(0, 155, 80)
			fovCircle.Visible = true
		else
			aimbotButton.Text = "AIMBOT: OFF"
			aimbotButton.BackgroundColor3 = Color3.fromRGB(42, 42, 48)
			fovCircle.Visible = false
			currentAimbotTarget = nil
		end
	end

	local function applySilentState(active)
		isSilentAimEnabled = active
		if isSilentAimEnabled then
			silentButton.Text = "SILENT AIM: ON"
			silentButton.BackgroundColor3 = Color3.fromRGB(0, 155, 80)
			silentFovCircle.Visible = true
		else
			silentButton.Text = "SILENT AIM: OFF"
			silentButton.BackgroundColor3 = Color3.fromRGB(42, 42, 48)
			silentFovCircle.Visible = false
			silentTargetRing.Visible = false
			currentSilentTarget = nil
			currentSilentAimPos = nil
			updateSilentGlobalState(nil, nil)
		end
	end

	local function applyWallbangState(active)
		wallbangEnabled = active
		currentAimbotTarget = nil
		wallbangButton.Text = active and "Wallbang: ON" or "Wallbang: OFF"
		wallbangButton.BackgroundColor3 = active and Color3.fromRGB(165, 80, 30) or Color3.fromRGB(44, 48, 62)
	end

	local function applySilentWallbangState(active)
		silentWallbangEnabled = active
		currentSilentTarget = nil
		updateSilentGlobalState(nil, nil)
		silentWallbangButton.Text = active and "Silent Wallbang: ON" or "Silent Wallbang: OFF"
		silentWallbangButton.BackgroundColor3 = active and Color3.fromRGB(165, 80, 30) or Color3.fromRGB(44, 48, 62)
	end

	local function syncVisualColors()
		local fCol = getFovColor(fovColorIndex)
		local sCol = getFovColor(silentColorIndex)
		fovStroke.Color = fCol
		silentFovStroke.Color = sCol
		ringStroke.Color = sCol
		local mode = crosshairModes[crosshairIndex] or "Off"
		screenCrosshairHolder.Visible = (mode ~= "Off")
		screenCrosshair.setModeAndColor(mode, fCol)
		fovColorButton.Text = "FOV/CH Color: " .. fovColorNames[fovColorIndex]
		silentColorButton.Text = "Silent Ring Color: " .. fovColorNames[silentColorIndex]
		crosshairButton.Text = "Crosshair: " .. mode
	end

	local function saveConfiguration()
		local data = {
			isEspActive = isEspActive,
			teamCheckEnabled = teamCheckEnabled,
			maxEspDistance = maxEspDistance,
			isAimbotEnabled = isAimbotEnabled,
			wallbangEnabled = wallbangEnabled,
			targetBodyIndex = targetBodyIndex,
			maxAimbotDistance = maxAimbotDistance,
			aimbotSmoothness = aimbotSmoothness,
			useLeftClick = (aimbotMouseButton == Enum.UserInputType.MouseButton1),
			fovRadius = fovRadius,
			fovColorIndex = fovColorIndex,
			crosshairIndex = crosshairIndex,
			ignorePolice = ignorePolice,
			ignoreCivil = ignoreCivil,
			ignoreCriminal = ignoreCriminal,
			ignoreDowned = ignoreDowned,
			isSilentAimEnabled = isSilentAimEnabled,
			silentWallbangEnabled = silentWallbangEnabled,
			silentMaxDistance = silentMaxDistance,
			silentFovRadius = silentFovRadius,
			silentLockMode = silentLockMode,
			silentTargetIndex = silentTargetIndex,
			silentColorIndex = silentColorIndex
		}
		local encoded = HttpService:JSONEncode(data)
		configDataBox.Text = encoded
		_G.MurdockPanelSavedConfig = encoded

		local savedToFile = false
		if type(writefile) == "function" then
			savedToFile = pcall(function()
				writefile(CONFIG_FILE_NAME, encoded)
			end)
		end

		saveConfigBtn.Text = savedToFile and "Guardado (Archivo)" or "Guardado (JSON)"
		task.delay(1.6, function()
			if saveConfigBtn and saveConfigBtn.Parent then
				saveConfigBtn.Text = "Guardar Configuración"
			end
		end)
	end

	local function loadConfiguration()
		local rawJson = nil
		local boxText = string.gsub(configDataBox.Text or "", "^%s*(.-)%s*$", "%1")
		if boxText ~= "" and string.sub(boxText, 1, 1) == "{" then
			rawJson = boxText
		end
		if not rawJson and type(isfile) == "function" and type(readfile) == "function" then
			pcall(function()
				if isfile(CONFIG_FILE_NAME) then
					rawJson = readfile(CONFIG_FILE_NAME)
				end
			end)
		end
		if (not rawJson or rawJson == "") and type(_G.MurdockPanelSavedConfig) == "string" then
			rawJson = _G.MurdockPanelSavedConfig
		end

		if not rawJson or rawJson == "" then
			loadConfigBtn.Text = "Sin Config"
			task.delay(1.5, function()
				if loadConfigBtn and loadConfigBtn.Parent then
					loadConfigBtn.Text = "Cargar Configuración"
				end
			end)
			return
		end

		local ok, d = pcall(function() return HttpService:JSONDecode(rawJson) end)
		if ok and type(d) == "table" then
			if type(d.maxEspDistance) == "number" then espDistSlider.setValue(d.maxEspDistance) end
			if type(d.teamCheckEnabled) == "boolean" then applyTeamCheckState(d.teamCheckEnabled) end
			if type(d.isEspActive) == "boolean" then applyEspState(d.isEspActive) end

			if type(d.targetBodyIndex) == "number" then targetBodyIndex = math.clamp(math.floor(d.targetBodyIndex), 1, #targetBodyParts) targetPartButton.Text = "Aim Target: " .. targetBodyParts[targetBodyIndex] end
			if type(d.maxAimbotDistance) == "number" then aimDistSlider.setValue(d.maxAimbotDistance) end
			if type(d.aimbotSmoothness) == "number" then aimSmoothSlider.setValue(d.aimbotSmoothness) end
			if type(d.useLeftClick) == "boolean" then
				aimbotMouseButton = d.useLeftClick and Enum.UserInputType.MouseButton1 or Enum.UserInputType.MouseButton2
				lockMouseButton.Text = d.useLeftClick and "Lock: Left Click" or "Lock: Right Click"
			end
			if type(d.fovRadius) == "number" then aimFovSlider.setValue(d.fovRadius) end
			if type(d.wallbangEnabled) == "boolean" then applyWallbangState(d.wallbangEnabled) end
			if type(d.isAimbotEnabled) == "boolean" then applyAimbotState(d.isAimbotEnabled) end

			if type(d.ignorePolice) == "boolean" then ignorePolice = d.ignorePolice end
			if type(d.ignoreCivil) == "boolean" then ignoreCivil = d.ignoreCivil end
			if type(d.ignoreCriminal) == "boolean" then ignoreCriminal = d.ignoreCriminal end
			if type(d.ignoreDowned) == "boolean" then ignoreDowned = d.ignoreDowned end
			syncFilterButtons()

			if type(d.silentTargetIndex) == "number" then silentTargetIndex = math.clamp(math.floor(d.silentTargetIndex), 1, #silentTargetParts) silentTargetPartButton.Text = "Silent Target: " .. silentTargetParts[silentTargetIndex] end
			if type(d.silentMaxDistance) == "number" then silentDistSlider.setValue(d.silentMaxDistance) end
			if type(d.silentFovRadius) == "number" then silentFovSlider.setValue(d.silentFovRadius) end
			if type(d.silentLockMode) == "number" then silentLockMode = math.clamp(math.floor(d.silentLockMode), 1, #silentLockModes) silentLockButton.Text = "Silent Lock: " .. silentLockModes[silentLockMode] end
			if type(d.silentColorIndex) == "number" then silentColorIndex = math.clamp(math.floor(d.silentColorIndex), 1, #fovColorPresets) end
			if type(d.silentWallbangEnabled) == "boolean" then applySilentWallbangState(d.silentWallbangEnabled) end
			if type(d.isSilentAimEnabled) == "boolean" then applySilentState(d.isSilentAimEnabled) end

			if type(d.fovColorIndex) == "number" then fovColorIndex = math.clamp(math.floor(d.fovColorIndex), 1, #fovColorPresets) end
			if type(d.crosshairIndex) == "number" then crosshairIndex = math.clamp(math.floor(d.crosshairIndex), 1, #crosshairModes) end

			syncVisualColors()
			configDataBox.Text = rawJson
			_G.MurdockPanelSavedConfig = rawJson
			loadConfigBtn.Text = "Config Cargada"
		else
			loadConfigBtn.Text = "JSON Inválido"
		end

		task.delay(1.6, function()
			if loadConfigBtn and loadConfigBtn.Parent then
				loadConfigBtn.Text = "Cargar Configuración"
			end
		end)
	end

	-- Eventos de botones
	local function togglePanel()
		isPanelExpanded = not isPanelExpanded
		panelContainer.Visible = isPanelExpanded
		topBarTitle.Text = isPanelExpanded and "Murdock PANEL  [-]" or "Murdock PANEL  [+]"
	end

	topBarButton.MouseButton1Click:Connect(togglePanel)
	espButton.MouseButton1Click:Connect(function() applyEspState(not isEspActive) end)
	teamCheckButton.MouseButton1Click:Connect(function() applyTeamCheckState(not teamCheckEnabled) end)
	aimbotButton.MouseButton1Click:Connect(function() applyAimbotState(not isAimbotEnabled) end)
	wallbangButton.MouseButton1Click:Connect(function() applyWallbangState(not wallbangEnabled) end)
	targetPartButton.MouseButton1Click:Connect(function()
		targetBodyIndex = (targetBodyIndex % #targetBodyParts) + 1
		targetPartButton.Text = "Aim Target: " .. targetBodyParts[targetBodyIndex]
	end)
	lockMouseButton.MouseButton1Click:Connect(function()
		currentAimbotTarget = nil
		if aimbotMouseButton == Enum.UserInputType.MouseButton2 then
			aimbotMouseButton = Enum.UserInputType.MouseButton1
			lockMouseButton.Text = "Lock: Left Click"
		else
			aimbotMouseButton = Enum.UserInputType.MouseButton2
			lockMouseButton.Text = "Lock: Right Click"
		end
	end)

	ignorePoliceBtn.MouseButton1Click:Connect(function()
		ignorePolice = not ignorePolice
		currentAimbotTarget = nil
		currentSilentTarget = nil
		updateSilentGlobalState(nil, nil)
		syncFilterButtons()
	end)
	ignoreCivilBtn.MouseButton1Click:Connect(function()
		ignoreCivil = not ignoreCivil
		currentAimbotTarget = nil
		currentSilentTarget = nil
		updateSilentGlobalState(nil, nil)
		syncFilterButtons()
	end)
	ignoreCriminalBtn.MouseButton1Click:Connect(function()
		ignoreCriminal = not ignoreCriminal
		currentAimbotTarget = nil
		currentSilentTarget = nil
		updateSilentGlobalState(nil, nil)
		syncFilterButtons()
	end)
	ignoreDownedBtn.MouseButton1Click:Connect(function()
		ignoreDowned = not ignoreDowned
		currentAimbotTarget = nil
		currentSilentTarget = nil
		updateSilentGlobalState(nil, nil)
		syncFilterButtons()
	end)

	silentButton.MouseButton1Click:Connect(function() applySilentState(not isSilentAimEnabled) end)
	silentWallbangButton.MouseButton1Click:Connect(function() applySilentWallbangState(not silentWallbangEnabled) end)
	silentTargetPartButton.MouseButton1Click:Connect(function()
		silentTargetIndex = (silentTargetIndex % #silentTargetParts) + 1
		silentTargetPartButton.Text = "Silent Target: " .. silentTargetParts[silentTargetIndex]
	end)
	silentLockButton.MouseButton1Click:Connect(function()
		silentLockMode = (silentLockMode % #silentLockModes) + 1
		silentLockButton.Text = "Silent Lock: " .. silentLockModes[silentLockMode]
	end)
	silentColorButton.MouseButton1Click:Connect(function()
		silentColorIndex = (silentColorIndex % #fovColorPresets) + 1
		syncVisualColors()
	end)

	fovColorButton.MouseButton1Click:Connect(function()
		fovColorIndex = (fovColorIndex % #fovColorPresets) + 1
		syncVisualColors()
	end)

	crosshairButton.MouseButton1Click:Connect(function()
		crosshairIndex = (crosshairIndex % #crosshairModes) + 1
		syncVisualColors()
	end)

	saveConfigBtn.MouseButton1Click:Connect(saveConfiguration)
	loadConfigBtn.MouseButton1Click:Connect(loadConfiguration)

	switchTab(activeTabName)
	syncVisualColors()
	syncFilterButtons()

	return {
		silentTargetRing = silentTargetRing,
		perfLabel = perfLabel,
		togglePanel = togglePanel
	}
end

local ui = createMenu()

-- === Bucle de renderizado para Aimbot & Silent Aim ===
RunService:BindToRenderStep("Murdock_AimCam", Enum.RenderPriority.Camera.Value + 1, function()
	local myChar = LocalPlayer.Character
	local myRoot = myChar and (myChar:FindFirstChild("HumanoidRootPart") or myChar:FindFirstChild("Torso") or myChar:FindFirstChild("UpperTorso"))
	local myHead = myChar and (myChar:FindFirstChild("Head") or myRoot)

	-- 1. Aimbot (cámara)
	if isAimbotEnabled and UserInputService:IsMouseButtonPressed(aimbotMouseButton) then
		if not isEntryValidForTarget(currentAimbotTarget, myRoot, myHead, myChar, maxAimbotDistance, wallbangEnabled, getAimPosition, teamCheckEnabled) then
			currentAimbotTarget = getClosestEnemyInRadius(myRoot, myHead, myChar, fovRadius, maxAimbotDistance, wallbangEnabled, getAimPosition, teamCheckEnabled)
		end
		if currentAimbotTarget then
			aimAtEntry(currentAimbotTarget)
		end
	else
		currentAimbotTarget = nil
	end

	-- 2. Silent Aim (selección de objetivo y actualización de _G.MurdockSilentTarget)
	if isSilentLockActive() then
		if not isEntryValidForTarget(currentSilentTarget, myRoot, myHead, myChar, silentMaxDistance, silentWallbangEnabled, getSilentAimPosition, teamCheckEnabled) then
			currentSilentTarget, currentSilentAimPos = getClosestEnemyInRadius(myRoot, myHead, myChar, silentFovRadius, silentMaxDistance, silentWallbangEnabled, getSilentAimPosition, teamCheckEnabled)
		else
			currentSilentAimPos = getSilentAimPosition(currentSilentTarget)
		end

		updateSilentGlobalState(currentSilentTarget, currentSilentAimPos)

		local cam = Workspace.CurrentCamera
		if currentSilentTarget and currentSilentAimPos and cam then
			local sp, onScreen = cam:WorldToScreenPoint(currentSilentAimPos)
			if onScreen then
				ui.silentTargetRing.Position = UDim2.new(0, sp.X, 0, sp.Y)
				ui.silentTargetRing.Visible = true
			else
				ui.silentTargetRing.Visible = false
			end
		else
			ui.silentTargetRing.Visible = false
		end
	else
		currentSilentTarget = nil
		currentSilentAimPos = nil
		updateSilentGlobalState(nil, nil)
		ui.silentTargetRing.Visible = false
	end
end)

-- === Bucle Heartbeat para FPS/Ping y ESP ===
local espAccumulator = 0
local statsAccumulator = 0
local frameCounter = 0

RunService.Heartbeat:Connect(function(dt)
	rainbowHue = (rainbowHue + dt * 0.25) % 1

	frameCounter += 1
	statsAccumulator += dt
	if statsAccumulator >= 0.5 and ui.perfLabel then
		local fps = math.floor((frameCounter / statsAccumulator) + 0.5)
		local pingMs = 0
		pcall(function()
			local dataPing = Stats.Network.ServerStatsItem["Data Ping"]
			if dataPing then pingMs = math.floor(dataPing:GetValue() + 0.5) end
		end)
		ui.perfLabel.Text = string.format("FPS: %d | Ping: %d ms", fps, pingMs)
		frameCounter = 0
		statsAccumulator = 0
	end

	local myChar = LocalPlayer.Character
	local myRoot = myChar and (myChar:FindFirstChild("HumanoidRootPart") or myChar:FindFirstChild("Torso") or myChar:FindFirstChild("UpperTorso"))

	espAccumulator += dt
	if isEspActive and myRoot and espAccumulator >= 0.033 then
		espAccumulator = 0
		for _, player in ipairs(Players:GetPlayers()) do
			if player ~= LocalPlayer then
				updateEspElements(player, myRoot)
			end
		end
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessedEvent)
	if gameProcessedEvent then return end
	if input.KeyCode == toggleKeybind and ui.togglePanel then
		ui.togglePanel()
	end
end)