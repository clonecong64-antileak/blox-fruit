return function(ctx)
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local LocalPlayer = Players.LocalPlayer
	local Window = ctx.Window
	local screen = ctx.screen
	local getChar = ctx.getChar
	local createInstance = ctx.createInstance

	local Camera = workspace.CurrentCamera

	local function newFrame(props)
		props.BorderSizePixel = 0
		props.Visible = false
		return createInstance("Frame", props, screen)
	end

	local function newLine(color)
		return newFrame({ AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = color })
	end

	local function newLabel()
		return createInstance("TextLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(200, 16),
			BackgroundTransparency = 1,
			TextColor3 = Color3.new(1, 1, 1),
			TextStrokeTransparency = 0,
			TextSize = 13,
			Font = Enum.Font.GothamBold,
			Visible = false,
		}, screen)
	end

	local function drawLine(line, from, to, thickness)
		local delta = to - from
		line.Position = UDim2.fromOffset((from.X + to.X) * 0.5, (from.Y + to.Y) * 0.5)
		line.Size = UDim2.fromOffset(delta.Magnitude, thickness)
		line.Rotation = math.deg(math.atan2(delta.Y, delta.X))
		line.Visible = true
	end

	local fovRadius = 150
	local fovCircle = newFrame({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
	})
	createInstance("UICorner", { CornerRadius = UDim.new(1, 0) }, fovCircle)
	local fovStroke = createInstance("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 1.5 }, fovCircle)

	local HOLD_TIME = 0.8
	local BULLET_SPEED = 350
	local MAX_LEAD_TIME = 0.18
	local INSTANT_SKILLS = { ["Lightning Wave"] = true }
	local instantUntil = 0

	local aim = {
		range = 2000,
		cast = false,
		full = true,
		wall = false,
		teamCheck = true,
		skipSafe = true,
		debugRemotes = false,
	}

	local function updateFov()
		fovCircle.Visible = fovRadius > 0 and not aim.full
		fovCircle.Size = UDim2.fromOffset(fovRadius * 2, fovRadius * 2)
	end

	local castTarget, castRoot
	local myHumanoid, faceUntil = nil, 0
	local turnedHumanoid, oldAutoRotate
	local hookActive = true
	local enemiesFolder = workspace:FindFirstChild("Enemies")
	local charsFolder = workspace:FindFirstChild("Characters")

	local function restoreRotate()
		if turnedHumanoid then
			turnedHumanoid.AutoRotate = oldAutoRotate
			turnedHumanoid = nil
		end
	end

	local function isTeammate(player)
		local t1 = LocalPlayer.Team and LocalPlayer.Team.Name
		local t2 = player.Team and player.Team.Name
		if t1 == "Marines" and t2 == "Marines" then return true end
		if t1 and t2 and t1 == t2 and t1 ~= "Pirates" then return true end
		return false
	end

	local function inSafeZone(pos)
		local origin = workspace:FindFirstChild("_WorldOrigin")
		local zones = origin and origin:FindFirstChild("SafeZones")
		if not zones then return false end
		for _, zone in zones:GetChildren() do
			if zone:IsA("BasePart") then
				local mesh = zone:FindFirstChildOfClass("SpecialMesh")
				if (mesh and mesh.MeshType == Enum.MeshType.Sphere) or (zone:IsA("Part") and zone.Shape == Enum.PartType.Ball) then
					local radius = zone.Size.X * (mesh and mesh.Scale.X or 1) * 0.5
					if (pos - zone.Position).Magnitude <= radius then return true end
				else
					local p = zone.CFrame:PointToObjectSpace(pos)
					local half = zone.Size * 0.5
					if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then return true end
				end
			end
		end
		return false
	end

	local function isSafe(player, char)
		local root = char:FindFirstChild("HumanoidRootPart")
		return player:GetAttribute("InSafeZone") == true
			or player:GetAttribute("PvPEnabled") == false
			or player:GetAttribute("PvpDisabled") == true
			or char:GetAttribute("SafeZone") == true
			or char:FindFirstChild("PvPDisabled") ~= nil
			or char:FindFirstChildOfClass("ForceField") ~= nil
			or (root ~= nil and inSafeZone(root.Position))
	end

	local function isAlive(char)
		local hum = char:FindFirstChildOfClass("Humanoid")
		return hum ~= nil and hum.Health > 0 and hum:GetState() ~= Enum.HumanoidStateType.Dead
	end

	local function canSee(origin, targetPos, targetChar)
		local ignore = { LocalPlayer.Character, targetChar }
		if enemiesFolder then table.insert(ignore, enemiesFolder) end
		if charsFolder then table.insert(ignore, charsFolder) end

		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		for _ = 1, 5 do
			params.FilterDescendantsInstances = ignore
			local hit = workspace:Raycast(origin, targetPos - origin, params)
			if not hit then return true end
			if hit.Instance:IsA("Terrain") or (hit.Instance.CanCollide and hit.Instance.Transparency < 0.8) then
				return false
			end
			table.insert(ignore, hit.Instance)
		end
		return false
	end

	local function scoreRoot(root, char, player, origin)
		local dist = (root.Position - origin).Magnitude
		if dist > aim.range then return nil end

		local point = Camera:WorldToViewportPoint(root.Position)
		local offset = (Vector2.new(point.X, point.Y) - Camera.ViewportSize * 0.5).Magnitude
		if not aim.full and (point.Z <= 0 or offset > fovRadius) then return nil end
		if aim.wall and not canSee(origin, root.Position, char) then return nil end

		return point.Z > 0 and offset or (1e6 + dist)
	end

	local function checkTarget(player, origin)
		if not player or player == LocalPlayer or player.Parent ~= Players then return nil end
		local char, _, root = getChar(player)
		if not char or not root or not isAlive(char) then return nil end
		if aim.teamCheck and isTeammate(player) then return nil end
		if aim.skipSafe then
			local myChar = LocalPlayer.Character
			if myChar and isSafe(LocalPlayer, myChar) then return nil end
			if isSafe(player, char) then return nil end
		end

		local score = scoreRoot(root, char, player, origin)
		if not score then return nil end
		return root, score
	end

	local function findTarget(origin)
		local best, bestRoot, bestScore = nil, nil, math.huge
		for _, player in Players:GetPlayers() do
			local root, score = checkTarget(player, origin)
			if root and score < bestScore then
				best, bestRoot, bestScore = player, root, score
			end
		end
		return best, bestRoot
	end

	local function isValidTargetInstance(inst, origin)
		if not inst or not inst.Parent then return nil end
		if inst:IsA("Player") then
			return checkTarget(inst, origin)
		end
		return nil
	end

	local function keepOrFind(current, origin)
		if current and isValidTargetInstance(current, origin) then
			local _, _, root = getChar(current)
			if root then
				return current, root
			end
		end
		return findTarget(origin)
	end

	local function getAimPoint(root)
		if os.clock() < instantUntil then return root.Position end
		local vel = root.AssemblyLinearVelocity
		local dist = (root.Position - Camera.CFrame.Position).Magnitude
		local leadTime = math.clamp(dist / BULLET_SPEED, 0, MAX_LEAD_TIME)
		return root.Position + Vector3.new(vel.X, vel.Y * 0.35, vel.Z) * leadTime
	end

	local function faceTarget()
		local _, hum, myRoot = getChar()
		if not myRoot or (ctx.isSpinning and ctx.isSpinning()) or myRoot.Anchored or hum.SeatPart or not castRoot or not castRoot.Parent then return end
		if turnedHumanoid ~= hum then
			restoreRotate()
			turnedHumanoid = hum
			oldAutoRotate = hum.AutoRotate
		end
		hum.AutoRotate = false
		local aimPos = getAimPoint(castRoot)
		local pos = myRoot.Position
		local flat = Vector3.new(aimPos.X, pos.Y, aimPos.Z)
		if (flat - pos).Magnitude > 0.1 then
			myRoot.CFrame = CFrame.lookAt(pos, flat)
		end
	end

	local hookedTool, toolConn
	local function hookTool(char)
		local tool = char:FindFirstChildOfClass("Tool")
		if tool ~= hookedTool then
			if toolConn then toolConn:Disconnect() end
			hookedTool = tool
			toolConn = tool and tool.Activated:Connect(function()
				if aim.cast and castRoot then
					faceUntil = os.clock() + HOLD_TIME
					faceTarget()
				end
			end)
		end
	end

	local function aimRoot()
		if ctx.isSpinning and ctx.isSpinning() then return nil end
		return (hookActive and aim.cast and castRoot and castRoot.Parent) and castRoot or nil
	end

	local function rewriteAimArgs(tbl, targetPos, targetPart)
		local changed = false
		for i, v in tbl do
			if typeof(v) == "Vector3" then
				if (v - Camera.CFrame.Position).Magnitude > 5 then
					tbl[i] = targetPos
					changed = true
				end
			elseif targetPart and typeof(v) == "Instance" and v.Name == "HumanoidRootPart" and v.Parent ~= LocalPlayer.Character then
				tbl[i] = targetPart
				changed = true
			elseif type(v) == "table" then
				if rewriteAimArgs(v, targetPos, targetPart) then
					changed = true
				end
			end
		end
		return changed
	end

	local function isSkillScript(script)
		local char = LocalPlayer.Character
		if not script or not char then return false end
		if script.Name == "spawnFunction" then return true end
		local parent = script.Parent
		while parent do
			if parent == char then return true end
			parent = parent.Parent
		end
		return false
	end

	if hookmetamethod and getnamecallmethod and checkcaller then
		local origNamecall
		local function namecallHook(self, ...)
			local method = getnamecallmethod()
			local isRemote = (method == "FireServer" or method == "InvokeServer")
			if hookActive and aim.cast and method == "Fire" and not checkcaller() and typeof(self) == "Instance" and self.Name == "ActivatedSkill" then
				local skill = ...
				instantUntil = INSTANT_SKILLS[skill] and os.clock() + HOLD_TIME or 0
				faceUntil = os.clock() + HOLD_TIME
			end
			local isRay = (method == "ScreenPointToRay" or method == "ViewportPointToRay")
			if hookActive and aim.cast and isRay and getcallingscript and not checkcaller() and self == workspace.CurrentCamera then
				local root = aimRoot()
				if root and isSkillScript(getcallingscript()) then
					local _, _, depth = ...
					local camPos = self.CFrame.Position
					local dir = (getAimPoint(root) - camPos).Unit
					return Ray.new(camPos + dir * (depth or 0), dir)
				end
			end
			if hookActive and aim.cast and not checkcaller() and isRemote and typeof(self) == "Instance" then
				local root = aimRoot()
				if root then
					local targetPos = getAimPoint(root)
					local args = table.pack(...)
					local parent = self.Parent
					local targetPart = parent and parent.ClassName == "Humanoid" and root or nil
					local changed = rewriteAimArgs(args, targetPos, targetPart)
					if targetPart and os.clock() < instantUntil and args.n >= 3 and args[3] == nil then
						args[3] = targetPart
						changed = true
					end
					if aim.debugRemotes and changed then
						warn("[FarmHub Aim]", method, self:GetFullName())
					end
					if changed then
						faceUntil = os.clock() + HOLD_TIME
						if setnamecallmethod then setnamecallmethod(method) end
						return origNamecall(self, table.unpack(args, 1, args.n))
					end
				end
			end
			return origNamecall(self, ...)
		end
		origNamecall = hookmetamethod(game, "__namecall", newcclosure and newcclosure(namecallHook) or namecallHook)
	end

	local function writeMouse()
		local root = aimRoot()
		if not root then return end
		local char = LocalPlayer.Character
		local tool = char and char:FindFirstChildOfClass("Tool")
		local mousePos = tool and tool:FindFirstChild("MousePos")
		if mousePos and mousePos:IsA("Vector3Value") then
			mousePos.Value = getAimPoint(root)
		end
	end

	if hookmetamethod and checkcaller then
		local mouse = LocalPlayer:GetMouse()
		local origIndex
		local function indexHook(self, key)
			if hookActive and rawequal(self, mouse) and not checkcaller() then
				local root = aimRoot()
				if root then
					local pos = getAimPoint(root)
					local camPos = Camera.CFrame.Position
					if key == "Hit" then
						local dist = (pos - camPos).Magnitude
						return CFrame.lookAt(camPos, pos) * CFrame.new(0, 0, -dist)
					elseif key == "Target" then
						return root
					elseif key == "UnitRay" then
						local dir = pos - camPos
						if dir.Magnitude > 0.01 then
							return Ray.new(camPos, dir.Unit)
						end
					end
				end
			end
			return origIndex(self, key)
		end
		origIndex = hookmetamethod(game, "__index", newcclosure and newcclosure(indexHook) or indexHook)
	end

	local AimTab = Window:CreateTab("PvP")
	AimTab:AddSwitch("Aim tự động (khi tung chiêu)", false, function(v) aim.cast = v; faceUntil = 0; if not v then restoreRotate() end end, "cast_aim")
	AimTab:AddSwitch("Bỏ qua đồng đội", aim.teamCheck, function(v) aim.teamCheck = v; castTarget = nil end, "aim_team_check")
	AimTab:AddSwitch("Bỏ qua vùng an toàn", aim.skipSafe, function(v) aim.skipSafe = v; castTarget = nil end, "aim_skip_safe")
	AimTab:AddSlider("Tầm aim", 0, 5000, aim.range, function(v) aim.range = v end, 0, "aim_range_v2")
	AimTab:AddSwitch("Aim 360 độ", aim.full, function(v) aim.full = v; castTarget = nil; updateFov() end, "aim_360")
	AimTab:AddSwitch("Aim check tường", aim.wall, function(v) aim.wall = v; castTarget = nil end, "aim_wall")
	AimTab:AddSwitch("Log Remote aim (F9)", aim.debugRemotes, function(v) aim.debugRemotes = v end, "aim_debug_remotes")

	ctx.isAimCasting = function()
		return aim.cast
	end

	local TRACER_OFF, TRACER_TOP, TRACER_BOTTOM = "Tắt", "Từ trên xuống", "Từ dưới lên"
	local ESP_COLOR = Color3.fromRGB(255, 70, 70)
	local TRACER_MAX_DISTANCE = 2000

	local esp = {
		enabled = false, box = true, health = true, skeleton = false,
		name = true, distance = true, tracer = TRACER_OFF, aimLine = false,
	}
	local objects = {}
	local aimLine = newLine(Color3.fromRGB(255, 220, 0))

	local function getEspObj(player)
		local obj = objects[player]
		if obj then return obj end
		obj = {
			box = newFrame({ BackgroundTransparency = 1 }),
			healthBack = newFrame({ BackgroundColor3 = Color3.new(0, 0, 0) }),
			tracer = newLine(ESP_COLOR),
			name = newLabel(),
			distance = newLabel(),
			bones = {},
		}
		createInstance("UIStroke", { Color = ESP_COLOR, Thickness = 1.5 }, obj.box)
		obj.healthFill = createInstance("Frame", {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			BorderSizePixel = 0,
		}, obj.healthBack)
		objects[player] = obj
		return obj
	end

	local function hideBones(obj, from)
		for i = from, #obj.bones do
			obj.bones[i].Visible = false
		end
	end

	local function hideEsp(obj)
		obj.box.Visible = false
		obj.healthBack.Visible = false
		obj.tracer.Visible = false
		obj.name.Visible = false
		obj.distance.Visible = false
		hideBones(obj, 1)
	end

	local function removeEsp(player)
		local obj = objects[player]
		if not obj then return end
		for _, line in obj.bones do line:Destroy() end
		obj.box:Destroy()
		obj.healthBack:Destroy()
		obj.tracer:Destroy()
		obj.name:Destroy()
		obj.distance:Destroy()
		objects[player] = nil
	end

	local function updateEspPlayer(player)
		local obj = getEspObj(player)
		local char, hum, root = getChar(player)
		if not (esp.enabled and char) then
			hideEsp(obj)
			return
		end

		local rootScreen = Camera:WorldToViewportPoint(root.Position)
		if rootScreen.Z <= 0 then
			hideEsp(obj)
			return
		end

		local dist = (Camera.CFrame.Position - root.Position).Magnitude
		local scale = math.clamp(1 / math.max(dist * 0.04, 0.25), 0.35, 2.5)
		local width = 42 * scale
		local height = 64 * scale
		local minX = rootScreen.X - width * 0.5
		local minY = rootScreen.Y - height * 0.5
		local maxX = minX + width
		local maxY = minY + height

		local vp = Camera.ViewportSize
		if maxX < 0 or maxY < 0 or minX > vp.X or minY > vp.Y then
			hideEsp(obj)
			return
		end

		obj.box.Visible = esp.box
		obj.box.Position = UDim2.fromOffset(minX, minY)
		obj.box.Size = UDim2.fromOffset(width, height)

		local ratio = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
		obj.healthBack.Visible = esp.health
		obj.healthBack.Position = UDim2.fromOffset(minX - 7, minY)
		obj.healthBack.Size = UDim2.fromOffset(3, height)
		obj.healthFill.Size = UDim2.fromScale(1, ratio)
		obj.healthFill.BackgroundColor3 = Color3.fromHSV(ratio * 0.33, 1, 1)

		local cx = (minX + maxX) * 0.5
		obj.name.Visible = esp.name
		obj.name.Position = UDim2.fromOffset(cx, minY - 10)
		obj.name.Text = player.DisplayName

		obj.distance.Visible = esp.distance
		obj.distance.Position = UDim2.fromOffset(cx, maxY + 10)
		obj.distance.Text = math.floor(dist) .. "m"

		if esp.tracer ~= TRACER_OFF and dist <= TRACER_MAX_DISTANCE then
			local startY = esp.tracer == TRACER_TOP and 0 or vp.Y
			local endY = esp.tracer == TRACER_TOP and minY or maxY
			drawLine(obj.tracer, Vector2.new(vp.X * 0.5, startY), Vector2.new(cx, endY), 1)
		else
			obj.tracer.Visible = false
		end

		if esp.skeleton then
			local used = 0
			for _, joint in char:GetDescendants() do
				if joint:IsA("Motor6D") and joint.Part0 and joint.Part1 and joint.Part0.Name ~= "HumanoidRootPart" then
					local a = Camera:WorldToViewportPoint(joint.Part0.Position)
					local b = Camera:WorldToViewportPoint(joint.Part1.Position)
					if a.Z > 0 and b.Z > 0 then
						used += 1
						local line = obj.bones[used] or newLine(Color3.new(1, 1, 1))
						obj.bones[used] = line
						drawLine(line, Vector2.new(a.X, a.Y), Vector2.new(b.X, b.Y), 1)
					end
				end
			end
			hideBones(obj, used + 1)
		else
			hideBones(obj, 1)
		end
	end

	AimTab:AddSwitch("ESP Player", esp.enabled, function(v) esp.enabled = v end, "esp_enabled")
	AimTab:AddDropdown("Đường kẻ", { TRACER_OFF, TRACER_TOP, TRACER_BOTTOM }, function(v) esp.tracer = v end, "esp_tracer_from")
	AimTab:AddSwitch("Kẻ tới mục tiêu aim", esp.aimLine, function(v) esp.aimLine = v end, "esp_aim_line")
	for _, opt in {
		{ "Vẽ hộp", "box" }, { "Vẽ thanh máu", "health" }, { "Vẽ xương", "skeleton" },
		{ "Tên", "name" }, { "Khoảng cách", "distance" },
	} do
		AimTab:AddSwitch(opt[1], esp[opt[2]], function(v) esp[opt[2]] = v end, "esp_" .. opt[2])
	end

	local DEFAULT_POV = 70
	local povValue = DEFAULT_POV
	local originalPov
	local FOV_COLORS = {
		["Trắng"] = Color3.new(1, 1, 1), ["Hồng"] = Color3.fromRGB(255, 105, 180),
		["Xanh dương"] = Color3.fromRGB(0, 150, 255), ["Xanh lá"] = Color3.fromRGB(60, 255, 100),
		["Đỏ"] = Color3.fromRGB(255, 50, 50), ["Vàng"] = Color3.fromRGB(255, 220, 0),
		["Tím"] = Color3.fromRGB(170, 90, 255),
	}

	AimTab:AddSlider("FOV (0 = ẩn)", 0, 650, fovRadius, function(v) fovRadius = v; updateFov() end, 0, "fov_radius_v2")
	AimTab:AddDropdown("Màu FOV", { "Trắng", "Hồng", "Xanh dương", "Xanh lá", "Đỏ", "Vàng", "Tím" }, function(v)
		fovStroke.Color = FOV_COLORS[v] or Color3.new(1, 1, 1)
	end, "fov_color")
	AimTab:AddSlider("POV (góc nhìn)", 70, 120, povValue, function(v) povValue = v end, 0, "pov_value")
	updateFov()

	local POV_STEP = "FarmHubPov"
	RunService:BindToRenderStep(POV_STEP, Enum.RenderPriority.Camera.Value + 2, function()
		if povValue > DEFAULT_POV then
			originalPov = originalPov or Camera.FieldOfView
			Camera.FieldOfView = povValue
		elseif originalPov then
			Camera.FieldOfView = originalPov
			originalPov = nil
		end
	end)

	Window:Connect(RunService.Stepped, function()
		local char, hum, root = getChar()
		myHumanoid = hum
		if not aim.cast or not char then
			castTarget, castRoot = nil, nil
			restoreRotate()
			return
		end
		hookTool(char)
		if os.clock() < faceUntil then
			castTarget, castRoot = keepOrFind(castTarget, root.Position)
			faceTarget()
		else
			castTarget, castRoot = findTarget(root.Position)
			restoreRotate()
		end
		writeMouse()
	end)

	Window:Connect(Players.PlayerRemoving, removeEsp)

	Window:Connect(RunService.RenderStepped, function()
		Camera = workspace.CurrentCamera
		for _, player in Players:GetPlayers() do
			if player ~= LocalPlayer then
				updateEspPlayer(player)
			end
		end
		local root = esp.aimLine and aimRoot()
		if root then
			local p = Camera:WorldToViewportPoint(getAimPoint(root))
			if p.Z > 0 then
				local vp = Camera.ViewportSize
				local startY = esp.tracer == TRACER_TOP and 0 or vp.Y
				drawLine(aimLine, Vector2.new(vp.X * 0.5, startY), Vector2.new(p.X, p.Y), 2)
				return
			end
		end
		aimLine.Visible = false
	end)

	ctx.onDestroy(function()
		hookActive = false
		aim.cast = false
		restoreRotate()
		if toolConn then toolConn:Disconnect() end
		RunService:UnbindFromRenderStep(POV_STEP)
		if originalPov then Camera.FieldOfView = originalPov end
		for player in objects do removeEsp(player) end
	end)
end
