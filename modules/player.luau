return function(ctx)
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local UserInputService = game:GetService("UserInputService")
	local LocalPlayer = Players.LocalPlayer
	local Window = ctx.Window
	local screen = ctx.screen
	local getChar = ctx.getChar
	local createInstance = ctx.createInstance
	local readJson = ctx.readJson
	local writeJson = ctx.writeJson

	local NORMAL_MAX_SPEED = 300
	local BYPASS_DISTANCE = 150
	local BYPASS_PAUSE = 0.15
	local JUMP_POS_FILE = "FarmHub/jump_button.json"

	local state = {
		speed = false,
		bypass = false,
		speedVal = 50,
		travelled = 0,
		pauseUntil = 0,
		jump = false,
		jumpVal = 30,
		tapJumpUntil = 0,
		noclip = false,
		jumpLocked = false,
	}

	local jumpCtx = { hum = nil, usePower = nil, height = nil }
	local noclipParts = {}

	local function restoreJump()
		local hum = jumpCtx.hum
		if hum and hum.Parent then
			pcall(function()
				hum.JumpHeight = jumpCtx.height
				hum.UseJumpPower = jumpCtx.usePower
			end)
		end
		jumpCtx.hum = nil
	end

	local function applyJump(hum)
		if jumpCtx.hum ~= hum then
			restoreJump()
			jumpCtx.hum = hum
			jumpCtx.usePower = hum.UseJumpPower
			jumpCtx.height = hum.JumpHeight
		end
		hum.UseJumpPower = false
		hum.JumpHeight = state.jumpVal
	end

	local function restoreCollision()
		for part in noclipParts do
			if part and part.Parent then
				part.CanCollide = true
			end
		end
		table.clear(noclipParts)
	end

	Window:Connect(LocalPlayer.CharacterAdded, function()
		table.clear(noclipParts)
	end)

	local PlayerTab = Window:CreateTab("Player")
	PlayerTab:AddSwitch("Speed", false, function(v) state.speed = v end, "speed_enabled")
	PlayerTab:AddSwitch("Bypass speed (tới 750)", false, function(v)
		state.bypass = v
		state.travelled, state.pauseUntil = 0, 0
	end, "speed_bypass")
	PlayerTab:AddSlider("Tốc độ", 1, 750, state.speedVal, function(v) state.speedVal = v end, 0, "speed_value_v2")

	PlayerTab:AddSwitch("Noclip", false, function(v)
		state.noclip = v
		if not v then ctx.refreshCollision() end
	end, "noclip")

	PlayerTab:AddSwitch("Nhảy cao", false, function(v)
		state.jump = v
		if not v then restoreJump() end
	end, "jump_enabled")
	PlayerTab:AddSlider("Độ cao nhảy", 1, 1000, state.jumpVal, function(v) state.jumpVal = v end, 0, "jump_value")

	-- Tăng tầm lướt: nhân giá trị gốc với hệ số (chưa có tác dụng khi lướt trên không)
	do
		local enabled, factor = false, 1
		local original = setmetatable({}, { __mode = "k" })

		local function restore()
			for char, found in original do
				if char.Parent then
					for name, base in found do
						char:SetAttribute(name, base)
					end
				end
			end
			table.clear(original)
		end

		local function apply()
			if not enabled then return end
			local char = LocalPlayer.Character
			if not char or char:GetAttribute("DashLength") == nil then return end
			if not original[char] then
				local found = {}
				for name, v in char:GetAttributes() do
					if type(v) == "number" and string.find(name, "Dash") and not string.find(name, "Cooldown") then
						found[name] = v
					end
				end
				original[char] = found
			end
			for name, base in original[char] do
				local target = base * factor
				if char:GetAttribute(name) ~= target then
					char:SetAttribute(name, target)
				end
			end
		end

		PlayerTab:AddSwitch("Tăng tầm lướt", false, function(v)
			enabled = v
			if v then apply() else restore() end
		end, "dash_enabled")
		PlayerTab:AddSlider("Hệ số lướt", 1, 2.5, factor, function(v)
			factor = v
			apply()
		end, 1, "dash_multiplier")

		Window:Connect(RunService.Heartbeat, apply)
		ctx.onDestroy(function()
			enabled = false
			restore()
		end)
	end

	-- Superhuman Z: nằm ngang, xoay chong chóng rồi bị bắn đi hướng ngẫu nhiên
	do
		local SKILL_TOOL, SKILL_KEY = "Superhuman", "Z"
		local LIFT, LAUNCH_TIME = 4, 0.6

		local cfg = { enabled = false, delay = 0.2, spinTime = 1.2, spinSpeed = 6, force = 250 }
		local rng = Random.new()
		local move, lastBar, wasReady = nil, nil, false

		local function stop()
			local m = move
			move, state.spinning = nil, false
			if not m or not m.hum or not m.hum.Parent then return end
			m.hum.PlatformStand = false
			m.hum.AutoRotate = m.autoRotate
			if m.root.Parent then
				m.root.AssemblyAngularVelocity = Vector3.zero
				m.root.AssemblyLinearVelocity *= 0.2
				m.root.CFrame = CFrame.new(m.root.Position) * CFrame.Angles(0, m.angle, 0)
			end
			m.hum:ChangeState(Enum.HumanoidStateType.GettingUp)
		end

		-- đúng 1 lần mỗi khi thanh hồi chiêu chuyển từ sẵn sàng sang đang hồi
		local function justCast(char)
			local tool = char:FindFirstChildOfClass("Tool")
			if not tool or tool.Name ~= SKILL_TOOL then
				lastBar = nil
				return false
			end
			local gui = LocalPlayer:FindFirstChild("PlayerGui")
			local main = gui and gui:FindFirstChild("Main")
			local skills = main and main:FindFirstChild("Skills")
			local frame = skills and skills:FindFirstChild(SKILL_TOOL)
			local skill = frame and frame:FindFirstChild(SKILL_KEY)
			local bar = skill and skill:FindFirstChild("Cooldown")
			if not bar then
				lastBar = nil
				return false
			end
			local ready = bar.Size.X.Scale <= 0.01
			local cast = lastBar == bar and wasReady and not ready
			lastBar, wasReady = bar, ready
			return cast
		end

		Window:Connect(RunService.Heartbeat, function(dt)
			local char, hum, root = getChar()
			if not char then
				lastBar = nil
				stop()
				return
			end
			local cast = justCast(char)
			if not move then
				if cast and cfg.enabled and not ctx.isFarming() and not hum.SeatPart then
					move = { char = char, hum = hum, root = root, t = -cfg.delay, angle = 0 }
				end
				return
			end
			if move.char ~= char or root.Anchored or hum.SeatPart then
				stop()
				return
			end

			move.t += dt
			if move.t < 0 then return end

			if not move.pos then
				move.pos = root.Position + Vector3.new(0, LIFT, 0)
				move.autoRotate = hum.AutoRotate
				local _, yaw = root.CFrame:ToEulerAnglesYXZ()
				move.angle = yaw
				state.spinning = true
			end
			hum.PlatformStand = true
			hum.AutoRotate = false

			local spin = cfg.spinSpeed * math.pi * 2
			if move.t < cfg.spinTime then
				move.angle += spin * dt
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
				root.CFrame = CFrame.new(move.pos) * CFrame.Angles(0, move.angle, 0) * CFrame.Angles(-math.pi / 2, 0, 0)
			elseif move.t < cfg.spinTime + LAUNCH_TIME then
				if not move.velocity then
					local yaw = rng:NextNumber(0, math.pi * 2)
					local up = math.rad(rng:NextNumber(10, 60))
					move.velocity = Vector3.new(math.cos(yaw) * math.cos(up), math.sin(up), math.sin(yaw) * math.cos(up)) * cfg.force
				end
				root.AssemblyLinearVelocity = move.velocity
				root.AssemblyAngularVelocity = Vector3.new(0, spin, 0)
			else
				stop()
			end
		end)

		local SkillTab = Window:CreateTab("Chiêu Super")
		SkillTab:AddSwitch("Chiêu 1: xoay rồi bay", false, function(v)
			cfg.enabled = v
			if not v then stop() end
		end, "super_spin_enabled")
		SkillTab:AddSlider("Trễ sau khi tung (giây)", 0, 1, cfg.delay, function(v) cfg.delay = v end, 2, "super_spin_delay")
		SkillTab:AddSlider("Thời gian xoay (giây)", 0.3, 3, cfg.spinTime, function(v) cfg.spinTime = v end, 1, "super_spin_time")
		SkillTab:AddSlider("Tốc độ xoay (vòng/giây)", 1, 15, cfg.spinSpeed, function(v) cfg.spinSpeed = v end, 0, "super_spin_speed")
		SkillTab:AddSlider("Lực bắn", 50, 300, cfg.force, function(v) cfg.force = v end, 0, "super_spin_force")

		ctx.isSpinning = function() return state.spinning end
		ctx.onDestroy(function()
			cfg.enabled = false
			stop()
		end)
	end

	Window:Connect(RunService.Stepped, function()
		if not (state.noclip or ctx.isFarming()) then return end
		local char = LocalPlayer.Character
		if not char then return end
		for _, part in char:GetDescendants() do
			if part:IsA("BasePart") and part.CanCollide then
				noclipParts[part] = true
				part.CanCollide = false
			end
		end
	end)

	ctx.refreshCollision = function()
		if not (state.noclip or ctx.isFarming()) then
			restoreCollision()
		end
	end

	local jumpButton = createInstance("TextButton", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.82, 0.55),
		Size = UDim2.fromOffset(70, 70),
		BackgroundColor3 = Color3.fromRGB(25, 25, 25),
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Text = "Nhảy cao",
		TextColor3 = Color3.new(1, 1, 1),
		TextScaled = true,
		Font = Enum.Font.GothamBold,
		Visible = false,
	}, screen)
	createInstance("UICorner", { CornerRadius = UDim.new(1, 0) }, jumpButton)
	createInstance("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, jumpButton)
	createInstance("UIPadding", {
		PaddingLeft = UDim.new(0.12, 0),
		PaddingRight = UDim.new(0.12, 0),
		PaddingTop = UDim.new(0.25, 0),
		PaddingBottom = UDim.new(0.25, 0),
	}, jumpButton)

	local savedPos = readJson(JUMP_POS_FILE)
	if savedPos and savedPos.x and savedPos.y then
		jumpButton.Position = UDim2.fromScale(math.clamp(savedPos.x, 0, 1), math.clamp(savedPos.y, 0, 1))
	end

	local function tapJump()
		local char, hum, root = getChar()
		if not char or state.spinning then return end
		state.tapJumpUntil = os.clock() + 0.3
		applyJump(hum)
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
		if not root.Anchored and not hum.SeatPart then
			local v = root.AssemblyLinearVelocity
			local upSpeed = math.sqrt(2 * workspace.Gravity * state.jumpVal)
			root.AssemblyLinearVelocity = Vector3.new(v.X, upSpeed, v.Z)
		end
	end

	local activeInput, dragStart, startCenter, dragged = nil, nil, nil, false

	Window:Connect(jumpButton.InputBegan, function(input)
		if activeInput then return end
		if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
		activeInput, dragged, dragStart = input, false, input.Position
		startCenter = jumpButton.AbsolutePosition + jumpButton.AbsoluteSize * 0.5 - screen.AbsolutePosition
		if state.jumpLocked then tapJump() end
	end)

	Window:Connect(UserInputService.InputChanged, function(input)
		if not activeInput or state.jumpLocked then return end
		local isMouse = activeInput.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement
		if input ~= activeInput and not isMouse then return end
		local delta = input.Position - dragStart
		if not dragged and delta.Magnitude < 8 then return end
		dragged = true
		local area = screen.AbsoluteSize
		jumpButton.Position = UDim2.fromScale(
			math.clamp((startCenter.X + delta.X) / area.X, 0, 1),
			math.clamp((startCenter.Y + delta.Y) / area.Y, 0, 1)
		)
	end)

	Window:Connect(UserInputService.InputEnded, function(input)
		if not activeInput then return end
		local isMouse = activeInput.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1
		if input ~= activeInput and not isMouse then return end
		activeInput = nil
		if dragged then
			local p = jumpButton.Position
			writeJson(JUMP_POS_FILE, { x = p.X.Scale, y = p.Y.Scale })
		elseif not state.jumpLocked and input.UserInputState ~= Enum.UserInputState.Cancel then
			tapJump()
		end
	end)

	PlayerTab:AddSwitch("Nút nổi nhảy", false, function(v)
		jumpButton.Visible = v
		if not v then activeInput = nil end
	end, "utility_jump_button")
	PlayerTab:AddSwitch("Khoá nút nổi", false, function(v) state.jumpLocked = v end, "utility_jump_lock")
	PlayerTab:AddSlider("Kích thước nút nổi", 40, 200, 70, function(v)
		jumpButton.Size = UDim2.fromOffset(v, v)
	end, 0, "utility_jump_size")

	Window:Connect(RunService.Heartbeat, function(dt)
		local char, hum, root = getChar()
		if not char then return end

		if state.speed and not state.spinning and not ctx.isFarming() and not root.Anchored and not hum.SeatPart then
			local speed = state.bypass and state.speedVal or math.min(state.speedVal, NORMAL_MAX_SPEED)
			if speed > NORMAL_MAX_SPEED then
				if os.clock() < state.pauseUntil then
					speed = 1
				else
					state.travelled += speed * hum.MoveDirection.Magnitude * dt
					if state.travelled >= BYPASS_DISTANCE then
						state.travelled = 0
						state.pauseUntil = os.clock() + BYPASS_PAUSE
					end
				end
			end
			root.CFrame += hum.MoveDirection * (speed - hum.WalkSpeed) * dt
		end

		if state.jump or os.clock() < state.tapJumpUntil then
			applyJump(hum)
		else
			restoreJump()
		end
	end)

	ctx.onDestroy(function()
		state.noclip = false
		restoreJump()
		restoreCollision()
	end)
end
