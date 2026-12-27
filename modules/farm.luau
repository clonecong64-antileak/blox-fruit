return function(ctx)
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local LocalPlayer = Players.LocalPlayer
	local Library = ctx.Library
	local Window = ctx.Window
	local getChar = ctx.getChar
	local createInstance = ctx.createInstance

	local AURA_DELAY = 0.06
	local WEAPON_HELD = "Đang cầm"
	local auraEnabled, auraRange, auraWeapon, lastAura = false, 50, WEAPON_HELD, 0
	local auraMax = 10
	local combo = 0
	local remotes = {}

	local function getNetRemote(name)
		local remote = remotes[name]
		if remote and remote.Parent then return remote end
		local modules = ReplicatedStorage:FindFirstChild("Modules")
		local net = modules and modules:FindFirstChild("Net")
		remote = net and net:FindFirstChild(name)
		remotes[name] = remote
		return remote
	end

	local function getSendHits()
		if not getrenv then return nil end
		local ok, fn = pcall(function()
			return getrenv()._G.SendHitsToServer
		end)
		return ok and type(fn) == "function" and fn or nil
	end

	local function isMeleeWeapon(tool)
		return tool.ToolTip == "Melee" or tool.ToolTip == "Sword"
	end

	local function getWeapon(char, hum)
		local held = char:FindFirstChildOfClass("Tool")
		if auraWeapon == WEAPON_HELD then
			return held and isMeleeWeapon(held) and held or nil
		end
		if held and held.ToolTip == auraWeapon then return held end
		local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
		if not backpack then return nil end
		for _, tool in backpack:GetChildren() do
			if tool:IsA("Tool") and tool.ToolTip == auraWeapon then
				hum:EquipTool(tool)
				return tool
			end
		end
		return nil
	end

	local function getTargets(origin, range)
		local targets = {}
		local enemies = workspace:FindFirstChild("Enemies")
		if not enemies then return targets end
		for _, model in enemies:GetChildren() do
			local hum = model:FindFirstChildOfClass("Humanoid")
			local root = model:FindFirstChild("HumanoidRootPart")
			if hum and root and hum.Health > 0 then
				local dist = (root.Position - origin).Magnitude
				if dist <= (range or auraRange) then
					table.insert(targets, { model, model:FindFirstChild("Head") or root, dist })
				end
			end
		end
		table.sort(targets, function(a, b)
			return a[3] < b[3]
		end)
		return targets
	end

	local function sendHit(registerHit, sendHits, targets)
		local list = {}
		for i = 1, math.min(#targets, auraMax) do
			table.insert(list, { targets[i][1], targets[i][2] })
		end
		local part = targets[1][2]
		if not (sendHits and pcall(sendHits, part, list)) then
			registerHit:FireServer(part, list)
		end
	end

	local function attack(char, hum, root, range)
		local targets = getTargets(root.Position, range)
		if #targets == 0 then return end
		local tool = getWeapon(char, hum)
		if not tool then return end
		lastAura = os.clock()
		local registerAttack = getNetRemote("RE/RegisterAttack")
		local registerHit = getNetRemote("RE/RegisterHit")
		if not (registerAttack and registerHit) then
			tool:Activate()
			return
		end
		combo = combo % 3 + 1
		registerAttack:FireServer(0.4, combo)
		sendHit(registerHit, getSendHits(), targets)
	end

	local CombatTab = Window:CreateTab("Combat")
	CombatTab:AddSwitch("Kill aura", false, function(v) auraEnabled = v end, "kill_aura")
	CombatTab:AddDropdown("Vũ khí", { WEAPON_HELD, "Melee", "Sword" }, function(v) auraWeapon = v end, "kill_aura_weapon")
	CombatTab:AddSlider("Khoảng cách đánh", 10, 400, auraRange, function(v) auraRange = v end, 0, "kill_aura_range")
	CombatTab:AddSlider("Số quái mỗi đòn", 1, 30, auraMax, function(v) auraMax = v end, 0, "kill_aura_max")

	local FLY_SPEED = 300
	local CHEST_SPEED = 350
	local CHEST_TELEPORT = 150
	local ISLAND_DISTANCE = 2000
	local CHEST_WAIT = 0.4
	local CHEST_RESET = 60
	local CHEST_EMPTY = 3      -- không thấy rương trong chừng này giây thì đổi đảo
	local ISLAND_SAME = 1000   -- điểm đảo trong bán kính này coi là đảo đang đứng
	local ISLAND_RESET = 90    -- đảo đã ghé được xét lại sau chừng này giây
	local CHEST_ALL = "Tất cả"

	local chestFarm = { enabled = false, run = 0, kind = CHEST_ALL }
	local levelFarm = { enabled = false, run = 0, mode = "Farm level" }
	local giftFarm = { enabled = false, run = 0 }
	local visited = {}
	local holder
	local resetAfter = 0
	local landing = false
	local LAND_TIME = 1 -- đứng trên đất bấy lâu rồi reset

	ctx.isFarming = function()
		return not landing and (chestFarm.enabled or levelFarm.enabled or giftFarm.enabled)
	end

	local function commF(...)
		local folder = ReplicatedStorage:FindFirstChild("Remotes")
		local remote = folder and folder:FindFirstChild("CommF_")
		if remote then
			pcall(remote.InvokeServer, remote, ...)
		end
	end

	local function dropHolder()
		if not holder then return end
		for _, inst in holder do
			inst:Destroy()
		end
		holder = nil
	end

	local function holdCharacter(root)
		if holder and holder[1].Parent == root and holder[2].Parent == root and holder[3].Parent == root then
			holder[3].Enabled = not ctx.isAimCasting()
			return
		end
		dropHolder()
		local attachment = createInstance("Attachment", { Name = "FarmHubAttachment" }, root)
		local velocity = createInstance("LinearVelocity", {
			Name = "FarmHubVelocity",
			Attachment0 = attachment,
			RelativeTo = Enum.ActuatorRelativeTo.World,
			MaxForce = math.huge,
			VectorVelocity = Vector3.zero,
		}, root)
		local align = createInstance("AlignOrientation", {
			Name = "FarmHubAlign",
			Attachment0 = attachment,
			Mode = Enum.OrientationAlignmentMode.OneAttachment,
			CFrame = CFrame.new(),
			MaxTorque = math.huge,
			Responsiveness = 200,
			Enabled = not ctx.isAimCasting(),
		}, root)
		holder = { attachment, velocity, align }
	end

	local function moveTo(root, goal, dt, speed)
		local delta = goal - root.Position
		local step = math.min((speed or FLY_SPEED) * dt, delta.Magnitude)
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		if delta.Magnitude > 0.05 then
			root.CFrame += delta.Unit * step
		end
		return delta.Magnitude - step
	end

	local function hasFruit()
		for _, container in { LocalPlayer.Character, LocalPlayer:FindFirstChildOfClass("Backpack") } do
			for _, item in container:GetChildren() do
				if item:IsA("Tool") and string.match(item.Name, " Fruit$") then
					return true
				end
			end
		end
		return false
	end

	local function tryReset(goal, force)
		local char, hum, root = getChar()
		if not char or os.clock() < resetAfter or (not force and (goal - root.Position).Magnitude < ISLAND_DISTANCE) or hasFruit() then
			return false
		end
		-- Game tự lưu điểm hồi sinh khi đứng trên đảo: đáp xuống đất rồi reset ngay
		landing = true -- tạm tắt trạng thái farm để không bị xuyên đất
		dropHolder()
		ctx.refreshCollision()
		local origin = root.Position
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { char, workspace:FindFirstChild("Enemies"), workspace:FindFirstChild("Characters") }
		params.RespectCanCollide = true
		params.IgnoreWater = true
		local ground
		local deadline = os.clock() + 5
		while not ground and root.Parent and os.clock() < deadline do
			-- giữ tại chỗ trong lúc chờ đảo tải về
			root.CFrame = CFrame.new(goal)
			root.AssemblyLinearVelocity = Vector3.zero
			RunService.Heartbeat:Wait()
			local hit = workspace:Raycast(goal + Vector3.new(0, 500, 0), Vector3.new(0, -1500, 0), params)
			ground = hit and hit.Position
		end
		if not ground then
			landing = false
			resetAfter = os.clock() + 5
			warn("[Farm] Không tìm thấy mặt đất ở đích, không reset")
			return false
		end
		goal = ground + Vector3.new(0, 4, 0)
		root.CFrame = CFrame.new(goal)
		local standUntil, landed = os.clock() + 4, nil
		while root.Parent and os.clock() < standUntil do
			RunService.Heartbeat:Wait()
			if (root.Position - goal).Magnitude > 30 then
				root.CFrame = CFrame.new(goal)
				root.AssemblyLinearVelocity = Vector3.zero
			end
			if hum.FloorMaterial ~= Enum.Material.Air then
				landed = landed or os.clock()
				if os.clock() - landed >= LAND_TIME then break end
			end
		end
		hum.Health = 0
		char:BreakJoints()
		local deadline = os.clock() + 20
		repeat
			task.wait(0.2)
		until (LocalPlayer.Character ~= char and getChar()) or os.clock() > deadline
		task.wait(1)
		local newChar, _, newRoot = getChar()
		local arrived = newChar and (newRoot.Position - goal).Magnitude < math.min(ISLAND_DISTANCE, (newRoot.Position - origin).Magnitude)
		resetAfter = os.clock() + (arrived and 5 or 60)
		landing = false
		return true
	end

	local function chestVisible(inst)
		if inst:IsA("BasePart") and inst.Transparency < 1 then return true end
		for _, part in inst:GetDescendants() do
			if part:IsA("BasePart") and part.Transparency < 1 then return true end
		end
		return false
	end

	local function findChest(origin)
		local folder = workspace:FindFirstChild("ChestModels") or workspace:FindFirstChild("ChestModels", true)
		if not folder then return nil end
		local best, bestDist = nil, math.huge
		for _, inst in folder:GetDescendants() do
			if (inst:IsA("Model") or inst:IsA("BasePart")) and string.find(inst.Name, "Chest") then
				local matches = chestFarm.kind == CHEST_ALL or string.find(inst:GetFullName(), chestFarm.kind, 1, true)
				local seen = visited[inst]
				if matches and (not seen or os.clock() - seen > CHEST_RESET) and chestVisible(inst) then
					local dist = (inst:GetPivot().Position - origin).Magnitude
					if dist < bestDist then
						best, bestDist = inst, dist
					end
				end
			end
		end
		return best
	end

	local islandSeen = {}

	-- Đảo gần nhất chưa ghé; ghé hết rồi thì quay vòng lại
	local function nextIsland(origin)
		local world = workspace:FindFirstChild("_WorldOrigin")
		local folder = world and world:FindFirstChild("Locations")
		if not folder then return nil end
		local best, bestDist = nil, math.huge
		for _, inst in folder:GetChildren() do
			if inst.Name ~= "Sea" and (inst:IsA("BasePart") or inst:IsA("Model")) then
				local dist = (inst:GetPivot().Position - origin).Magnitude
				if dist <= ISLAND_SAME then
					islandSeen[inst] = os.clock()
				elseif (not islandSeen[inst] or os.clock() - islandSeen[inst] > ISLAND_RESET) and dist < bestDist then
					best, bestDist = inst, dist
				end
			end
		end
		if not best then table.clear(islandSeen) end
		return best
	end

	local function hopIsland(active)
		local char, _, root = getChar()
		if not char then return end
		local island = nextIsland(root.Position)
		if not island then
			warn("[Farm rương] Chưa có đảo để chuyển, thử lại")
			task.wait(1)
			return
		end
		islandSeen[island] = os.clock()
		local goal = island:GetPivot().Position + Vector3.new(0, 60, 0)
		-- Vừa reset xong thì chờ hết hồi chiêu (tối đa 5s)
		local cooldown = resetAfter - os.clock()
		if cooldown > 0 and cooldown <= 5 then
			task.wait(cooldown)
			if not active() or getChar() ~= char then return end
		end
		if tryReset(goal, true) then return end
		-- Không reset được (cầm trái ác quỷ, reset vừa thất bại hoặc chưa tải được đất): bay tới
		while active() and root.Parent and getChar() == char do
			local dt = RunService.Heartbeat:Wait()
			if not active() then break end
			holdCharacter(root)
			if moveTo(root, goal, dt, CHEST_SPEED) <= 5 then break end
		end
	end

	local function runChestFarm(run)
		local function active()
			return chestFarm.enabled and chestFarm.run == run
		end
		local emptySince
		table.clear(islandSeen)
		while active() do
			local char, _, root = getChar()
			local chest = char and findChest(root.Position)
			if not chest then
				if char then
					holdCharacter(root)
					emptySince = emptySince or os.clock()
					if os.clock() - emptySince >= CHEST_EMPTY then
						emptySince = nil
						hopIsland(active)
					end
				else
					emptySince = nil
				end
				task.wait(0.2)
				continue
			end
			emptySince = nil
			local goal = chest:GetPivot().Position
			while active() and chest.Parent and root.Parent and getChar() == char do
				local dt = RunService.Heartbeat:Wait()
				if not active() then break end
				holdCharacter(root)
				if tryReset(goal) then break end
				if (goal - root.Position).Magnitude <= CHEST_TELEPORT then
					root.CFrame = CFrame.new(goal)
					root.AssemblyLinearVelocity = Vector3.zero
					task.wait(CHEST_WAIT)
					visited[chest] = os.clock()
					break
				end
				moveTo(root, goal, dt, CHEST_SPEED)
			end
			task.wait()
		end
	end

	local function stopGift()
		if not giftFarm.enabled then return end
		giftFarm.enabled = false
		giftFarm.run += 1
		dropHolder()
		ctx.refreshCollision()
	end

	local function setChestFarm(v)
		chestFarm.enabled = v
		if v then
			stopGift()
			levelFarm.enabled = false
			levelFarm.run += 1
			if levelFarm.cleanup then levelFarm.cleanup() end
		end
		chestFarm.run += 1
		dropHolder()
		if v then
			task.spawn(runChestFarm, chestFarm.run)
		else
			ctx.refreshCollision()
		end
	end

	local FarmTab = Window:CreateTab("Farm")
	FarmTab:AddDropdown("Loại rương", { CHEST_ALL, "DiamondChest", "GoldChest", "SilverChest" }, function(v)
		chestFarm.kind = v
	end, "chest_kind")
	FarmTab:AddSwitch("Farm rương", false, setChestFarm, "chest_farm")

	do
		local HOVER = Vector3.new(0, 25, 0)
		local PULL_RANGE = 300
		local CENTER_RANGE = 280
		local GRAB_DISTANCE = 100
		local NO_DAMAGE_TIME = 2.5
		local STUCK_TIME = 8
		local SIDE_RANGE = 1500     -- bãi phụ cách bãi chính tối đa
		local SIDE_CLUSTER = 350    -- bán kính một bãi phụ
		local SIDE_TIMEOUT = 45     -- chống kẹt ở bãi phụ
		local ORBIT_RADIUS = 35     -- bán kính bay vòng khi chờ quái spawn
		local ORBIT_SPEED = 80      -- tốc độ bay vòng (stud/s)
		local ORBIT_TIME = 4        -- vòng quanh mỗi điểm spawn rồi sang điểm kế
		local DONE_DELAY = 3        -- bảng nhiệm vụ ẩn đủ lâu mới coi là xong
		local BOSS_GONE_DELAY = 5
		local LEVEL_MODE, BONE_MODE, CAKE_MODE = "Farm level", "Farm xương", "Farm Katakuri"
		local BONE_CAMPS = {
			{ mob = "Reborn Skeleton", pos = Vector3.new(-9500, 171, 6110) },
			{ mob = "Living Zombie", pos = Vector3.new(-10180, 150, 5840) },
			{ mob = "Demonic Soul", pos = Vector3.new(-9500, 171, 6110) },
			{ mob = "Posessed Mummy", pos = Vector3.new(-9760, 27, 6200) },
		}

		local CAKE_ISLAND = Vector3.new(-2077, 252, -12373)
		local CAKE_DIMENSION = Vector3.new(-1991, 4533, -14974)
		local DIMENSION_RANGE = 2000
		local SPAWNER_DELAY = 5
		local CAKE_BOSSES = { "Cake Prince", "Dough King" }
		local CAKE_CAMPS = {
			{ mob = "Cookie Crafter", pos = CAKE_ISLAND },
			{ mob = "Cake Guard", pos = CAKE_ISLAND },
			{ mob = "Baking Staff", pos = CAKE_ISLAND },
			{ mob = "Head Baker", pos = CAKE_ISLAND },
		}
		local CAMPS = { [BONE_MODE] = BONE_CAMPS, [CAKE_MODE] = CAKE_CAMPS }
		local MODE_MOBS = {}
		for name, camps in CAMPS do
			MODE_MOBS[name] = {}
			for _, entry in camps do
				MODE_MOBS[name][entry.mob] = true
			end
		end

		local function notify(text)
			warn("[Farm Level] " .. text)
			Library:Success("Farm Level", text)
		end

		local function getLevel()
			local data = LocalPlayer:FindFirstChild("Data")
			local value = data and data:FindFirstChild("Level")
			return value and value.Value or 0
		end

		local function findMobs(name)
			local list = {}
			local folder = workspace:FindFirstChild("Enemies")
			if not folder then return list end
			for _, model in folder:GetChildren() do
				local hum = model:FindFirstChildOfClass("Humanoid")
				local root = model:FindFirstChild("HumanoidRootPart")
				if hum and root and hum.Health > 0 and model.Name == name then
					table.insert(list, { model = model, hum = hum, root = root })
				end
			end
			return list
		end

		local function findSpawns(name)
			local list = {}
			local origin = workspace:FindFirstChild("_WorldOrigin")
			local folder = origin and origin:FindFirstChild("EnemySpawns")
			if not folder then return list end
			for _, inst in folder:GetChildren() do
				if string.find(inst.Name, name, 1, true) and (inst:IsA("BasePart") or inst:IsA("Model")) then
					table.insert(list, inst:GetPivot().Position)
				end
			end
			return list
		end

		local function inThisSea(mob)
			if #findSpawns(mob) > 0 then return true end
			local enemies = workspace:FindFirstChild("Enemies")
			return (enemies and enemies:FindFirstChild(mob) or ReplicatedStorage:FindFirstChild(mob)) ~= nil
		end

		local function questVisible()
			local gui = LocalPlayer:FindFirstChild("PlayerGui")
			local main = gui and gui:FindFirstChild("Main")
			local quest = main and main:FindFirstChild("Quest")
			if quest then return quest.Visible end
			return nil
		end

		local function questHasMob(mob)
			local gui = LocalPlayer:FindFirstChild("PlayerGui")
			local main = gui and gui:FindFirstChild("Main")
			local quest = main and main:FindFirstChild("Quest")
			local label = quest and quest:FindFirstChild("Title", true)
			if not label or not label:IsA("TextLabel") then return false end
			return string.find(label.Text, (string.gsub(mob, "y$", "")), 1, true) ~= nil
		end

		-- Mọi nhiệm vụ <= level, level cao đứng trước. count == 1 là nhiệm vụ boss.
		local function listQuests(wanted)
			local ok, quests, guide = pcall(function()
				return require(ReplicatedStorage.Quests), require(ReplicatedStorage.GuideModule)
			end)
			local normal, bosses = {}, {}
			if not ok then return normal, bosses end
			local level = getLevel()
			for _, npc in guide.Data.NPCList do
				local list = quests[npc.InternalQuestName]
				if list then
					for index, required in npc.Levels do
						local info = list[index]
						if info and required <= level then
							for mob, count in info.Task do
								if not wanted or wanted[mob] then
									table.insert(count > 1 and normal or bosses, { quest = npc.InternalQuestName, index = index, level = required, mob = mob, count = count, giver = npc.Position, boss = count == 1 })
								end
							end
						end
					end
				end
			end
			local function higher(a, b)
				return a.level > b.level
			end
			table.sort(normal, higher)
			table.sort(bosses, higher)
			return normal, bosses
		end

		local function findAlive(name)
			local enemies = workspace:FindFirstChild("Enemies")
			for _, container in { enemies or ReplicatedStorage, ReplicatedStorage } do
				for _, model in container:GetChildren() do
					if model.Name == name then
						local hum = model:FindFirstChildOfClass("Humanoid")
						if hum and hum.Health > 0 then return model end
					end
				end
			end
			return nil
		end

		-- Nhiệm vụ cao nhất của biển này; nếu cùng người giao có boss đang sống thì lấy boss.
		local function pickQuest(wanted)
			local normal, bosses = listQuests(wanted)
			local best = normal[1]
			for _, entry in normal do
				if inThisSea(entry.mob) then
					best = entry
					break
				end
			end
			if not wanted and best then
				for _, entry in bosses do
					if entry.quest == best.quest and findAlive(entry.mob) then return entry end
				end
			end
			return best
		end

		-- Nhận diện nhiệm vụ đang có theo tiêu đề (ưu tiên tên quái dài nhất)
		local function questFromTitle()
			local normal, bosses = listQuests()
			local found
			for _, list in { normal, bosses } do
				for _, entry in list do
					if questHasMob(entry.mob) and (not found or #entry.mob > #found.mob) then
						found = entry
					end
				end
			end
			return found
		end

		-- Bãi phụ: quái thường gần nhất trên đảo (kể cả level cao hơn mình), không đánh boss
		local function pickSide(origin, quest)
			local bossNames = {}
			pcall(function()
				for _, list in require(ReplicatedStorage.Quests) do
					for _, info in list do
						for mob, count in info.Task do
							if count == 1 then bossNames[mob] = true end
						end
					end
				end
			end)
			local folder = workspace:FindFirstChild("Enemies")
			if not folder then return nil end
			local home = findSpawns(quest.mob)[1] or quest.giver
			local best, bestDist = nil, math.huge
			for _, model in folder:GetChildren() do
				local hum = model:FindFirstChildOfClass("Humanoid")
				local root = model:FindFirstChild("HumanoidRootPart")
				if model.Name ~= quest.mob and not bossNames[model.Name] and hum and not string.find(hum.DisplayName, "Boss", 1, true) and root and hum.Health > 0 and (root.Position - home).Magnitude <= SIDE_RANGE then
					local dist = (root.Position - origin).Magnitude
					if dist < bestDist then
						best, bestDist = root, dist
					end
				end
			end
			if not best then return nil end
			local side = { name = best.Parent.Name, wave = {}, started = os.clock() }
			for _, mob in findMobs(side.name) do
				if (mob.root.Position - best.Position).Magnitude <= SIDE_CLUSTER then
					side.wave[mob.model] = true
				end
			end
			return side
		end

		local function findCenter(mobs, spawns, origin)
			local points = {}
			for _, mob in mobs do
				if not mob.info.far then
					table.insert(points, { pos = mob.root.Position, mob = mob })
				end
			end
			if #points == 0 then
				return mobs[1].root.Position, mobs[1]
			end
			for _, pos in spawns do
				table.insert(points, { pos = pos })
			end

			local function score(center)
				local live, total, sum, near, nearDist = 0, 0, Vector3.zero, nil, math.huge
				for _, point in points do
					local dist = (point.pos - center).Magnitude
					if dist <= CENTER_RANGE then
						total += 1
						sum += point.pos
						if point.mob then
							live += 1
							if dist < nearDist then
								near, nearDist = point.mob, dist
							end
						end
					end
				end
				return live, total, sum, near
			end

			local best, bestTotal, bestDist, bestSum, bestMob = nil, 0, math.huge, nil, nil
			local function try(center)
				local live, total, sum, near = score(center)
				if live == 0 then return end
				local dist = (center - origin).Magnitude
				if total > bestTotal or (total == bestTotal and dist < bestDist) then
					best, bestTotal, bestDist, bestSum, bestMob = center, total, dist, sum, near
				end
			end

			for i, a in points do
				for j = i, #points do
					try((a.pos + points[j].pos) / 2)
				end
			end

			local middle = bestSum / bestTotal
			local live, total, _, near = score(middle)
			if live > 0 and total >= bestTotal then
				return middle, near
			end
			return best, bestMob
		end

		local function claimRadius()
			if sethiddenproperty then
				pcall(sethiddenproperty, LocalPlayer, "SimulationRadius", 5000)
			end
			if setsimulationradius then
				pcall(setsimulationradius, 5000, 5000)
			end
		end

		local function groundAt(pos)
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			local ignore = { LocalPlayer.Character }
			for _, name in { "Enemies", "Characters" } do
				local folder = workspace:FindFirstChild(name)
				if folder then table.insert(ignore, folder) end
			end
			params.FilterDescendantsInstances = ignore
			params.RespectCanCollide = true
			local hit = workspace:Raycast(pos + Vector3.new(0, 5, 0), Vector3.new(0, -500, 0), params)
			return hit and hit.Position
		end

		local function holdMob(held, mob)
			local info = mob.info
			local parts = {}
			for _, part in mob.model:GetDescendants() do
				if part:IsA("BasePart") and part.CanCollide then
					table.insert(parts, part)
				end
			end
			info.root, info.parts = mob.root, parts
			info.walk, info.jump = mob.hum.WalkSpeed, mob.hum.JumpPower
			info.height = math.max(mob.hum.HipHeight + mob.root.Size.Y / 2, 3)
			info.origin = mob.root.Position
			info.slot, info.lastHp, info.idle, info.damaged = nil, nil, 0, false
			held[mob.model] = info
		end

		local function release(held, model)
			local info = held[model]
			if not info then return end
			held[model] = nil
			for _, part in info.parts do
				if part.Parent then part.CanCollide = true end
			end
			if info.hum.Parent and info.hum.Health > 0 then
				if info.walk > 0 then info.hum.WalkSpeed = info.walk end
				if info.jump > 0 then info.hum.JumpPower = info.jump end
			end
			info.slot, info.lastHp, info.idle = nil, nil, 0
		end

		local function releaseAll(held)
			for model in held do
				release(held, model)
			end
		end

		local function force(info)
			local root, hum = info.root, info.hum
			root.CFrame = CFrame.new(info.slot)
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			hum.WalkSpeed = 0
			hum.JumpPower = 0
			for _, part in info.parts do
				part.CanCollide = false
			end
		end

		local function pin(held, anchor, groundY)
			for model, info in held do
				if not model.Parent or not info.root.Parent or info.hum.Health <= 0 then
					release(held, model)
				else
					info.slot = Vector3.new(anchor.X, groundY and groundY + info.height or anchor.Y, anchor.Z)
					force(info)
				end
			end
		end

		Window:Connect(RunService.Stepped, function()
			local held = levelFarm.holding
			if not held or not next(held) then return end
			claimRadius()
			for _, info in held do
				if info.slot and info.root.Parent and info.hum.Health > 0 then
					force(info)
				end
			end
		end)

		local function hasQuest(mode, quest)
			if questVisible() ~= true then return false end
			local saved = levelFarm.questMode == mode and levelFarm.questKey
			if MODE_MOBS[mode] then
				for mob in MODE_MOBS[mode] do
					if questHasMob(mob) then return true end
				end
				return saved and true or false
			end
			return questHasMob(quest.mob) or saved == quest.quest .. quest.index
		end

		local function equipMelee(char, hum)
			if auraWeapon ~= WEAPON_HELD then return end
			local held = char:FindFirstChildOfClass("Tool")
			if held and isMeleeWeapon(held) then return end
			local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
			if not backpack then return end
			for _, tool in backpack:GetChildren() do
				if tool:IsA("Tool") and tool.ToolTip == "Melee" then
					hum:EquipTool(tool)
					return
				end
			end
		end

		local function findBoss()
			local enemies = workspace:FindFirstChild("Enemies")
			for _, container in { enemies or ReplicatedStorage, ReplicatedStorage } do
				for _, name in CAKE_BOSSES do
					local model = container:FindFirstChild(name)
					local hum = model and model:FindFirstChildOfClass("Humanoid")
					local root = model and model:FindFirstChild("HumanoidRootPart")
					if hum and root and hum.Health > 0 then
						return model, root
					end
				end
			end
			return nil
		end

		local function findMirror()
			local map = workspace:FindFirstChild("Map")
			local loaf = map and map:FindFirstChild("CakeLoaf")
			local mirror = loaf and loaf:FindFirstChild("BigMirror")
			local other = mirror and mirror:FindFirstChild("Other")
			return other and other:IsA("BasePart") and other or nil
		end

		local function hasChalice()
			for _, container in { LocalPlayer.Character, LocalPlayer:FindFirstChildOfClass("Backpack") } do
				if container:FindFirstChild("Sweet Chalice") then return true end
			end
			return false
		end

		local function raidStep(char, hum, root, dt)
			local boss, bossRoot = findBoss()
			local mirror = findMirror()
			local open = mirror and mirror.Transparency == 0
			if not boss and not open then return false end
			local inside = (root.Position - CAKE_DIMENSION).Magnitude < DIMENSION_RANGE
			if inside then
				local goal = boss and bossRoot.Position + HOVER or CAKE_DIMENSION
				if moveTo(root, goal, dt) <= 60 and boss then
					equipMelee(char, hum)
					if os.clock() - lastAura >= AURA_DELAY then
						attack(char, hum, root, math.max(auraRange, 60))
					end
				end
				return true
			end
			local door = mirror and mirror.Position or CAKE_ISLAND
			if tryReset(door) then return true end
			if (door - root.Position).Magnitude > 15 then
				moveTo(root, door, dt)
			elseif mirror then
				local side = os.clock() % 1 < 0.5 and 6 or -6
				root.CFrame = mirror.CFrame * CFrame.new(0, 0, side)
				if firetouchinterest then
					firetouchinterest(root, mirror, 0)
					firetouchinterest(root, mirror, 1)
				end
			end
			return true
		end

		local function runLevelFarm(run)
			local target, quest, wave, anchor, groundY, anchorY
			local centerAt = 0
			local held = {}
			local questSeen, questHidden = true, nil
			local mode, camp, campSince, fought = nil, 1, nil, false
			local spawnIndex, lastCheck, questOk = 1, 0, false
			local kills, tracked = 0, {}
			local lastError, lastSpawner = 0, 0
			local side, checkedMain, bossGone = nil, false, nil
			local orbitSince, orbitAngle = nil, 0
			local function active()
				return levelFarm.enabled and levelFarm.run == run
			end

			local function cleanup()
				releaseAll(held)
				dropHolder()
				anchor = nil
			end
			levelFarm.cleanup, levelFarm.holding = cleanup, held

			local function nextCamp()
				releaseAll(held)
				anchor = nil
				camp = camp % #CAMPS[mode] + 1
				spawnIndex, campSince, fought = 1, nil, false
				target, wave, lastCheck = nil, nil, 0
			end

			local function step(dt)
				local char, hum, root = getChar()
				if not char then
					questOk, questHidden, side = false, nil, nil
					cleanup()
					return
				end
				holdCharacter(root)

				if mode ~= levelFarm.mode then
					mode = levelFarm.mode
					releaseAll(held)
					table.clear(tracked)
					anchor, target, quest, wave, questOk = nil, nil, nil, nil, false
					kills, lastCheck, spawnIndex, campSince, fought = 0, 0, 1, nil, false
					camp = 1
					side, checkedMain, bossGone = nil, false, nil
				end
				local camps = CAMPS[mode]

				if mode == CAKE_MODE then
					if os.clock() - lastSpawner >= SPAWNER_DELAY then
						lastSpawner = os.clock()
						if not hasChalice() and not findBoss() then
							task.spawn(commF, "CakePrinceSpawner", true)
						end
					end
					if raidStep(char, hum, root, dt) then
						releaseAll(held)
						anchor, wave = nil, nil
						return
					end
				end

				if os.clock() - lastCheck >= 1 or not target then
					lastCheck = os.clock()
					if camps then
						target = { mob = camps[camp].mob }
						quest = pickQuest(MODE_MOBS[mode])
						if questOk then
							local visible = questVisible()
							if visible then
								questSeen, questHidden = true, nil
							elseif visible == false and questSeen then
								questHidden = questHidden or os.clock()
								if os.clock() - questHidden >= DONE_DELAY then
									questOk, levelFarm.questKey = false, nil
								end
							end
						elseif quest and hasQuest(mode, quest) then
							questOk, questSeen, questHidden = true, true, nil
							levelFarm.questMode, levelFarm.questKey = mode, quest.quest .. quest.index
						end
					else
						-- Đã nhận thì khoá: lên level hay danh sách đổi cũng không nhận lại
						local lock = levelFarm.lock
						local visible = questVisible()
						if visible then
							local shown = questFromTitle()
							if shown and (not lock or shown.mob ~= lock.mob) then
								lock = shown
							end
							if lock then questSeen = true end
							questHidden = nil
						elseif visible == false and lock and questSeen then
							questHidden = questHidden or os.clock()
							if os.clock() - questHidden >= DONE_DELAY then lock = nil end
						end
						-- Boss bị người khác giết thì không chờ được nữa
						if lock and lock.boss and not findAlive(lock.mob) then
							bossGone = bossGone or os.clock()
							if os.clock() - bossGone >= BOSS_GONE_DELAY then lock = nil end
						else
							bossGone = nil
						end
						if lock ~= levelFarm.lock then
							releaseAll(held)
							anchor, side, checkedMain, questHidden, kills = nil, nil, false, nil, 0
						end
						levelFarm.lock = lock
						questOk = lock ~= nil
						quest = lock or pickQuest()
						target = quest
					end
				end
				if not target then
					cleanup()
					holdCharacter(root)
					notify("Không tìm được nhiệm vụ phù hợp ở biển này")
					task.wait(3)
					return
				end

				for model, info in tracked do
					if info.hum.Health <= 0 then
						if info.attacked and quest and model.Name == quest.mob then kills += 1 end
						tracked[model] = nil
					elseif not model.Parent then
						tracked[model] = nil
					end
				end
				-- Dự phòng khi không đọc được bảng nhiệm vụ: đếm số quái đã giết
				if questOk and quest and kills >= quest.count and (questVisible() == nil or not questSeen) then
					questOk, levelFarm.questKey, levelFarm.lock = false, nil, nil
				end

				if quest and not questOk then
					releaseAll(held)
					anchor, wave = nil, nil
					if tryReset(quest.giver) then return end
					if moveTo(root, quest.giver, dt) <= 3 then
						commF("AbandonQuest")
						commF("StartQuest", quest.quest, quest.index)
						task.wait(1)
						levelFarm.questMode, levelFarm.questKey = mode, quest.quest .. quest.index
						kills, questOk = 0, true
						questSeen, questHidden = false, nil
						side, checkedMain, bossGone = nil, false, nil
						if not camps then levelFarm.lock = quest end
						table.clear(tracked)
					end
					return
				end

				claimRadius()

				local now = os.clock()

				local hunt = target.mob
				local mobs = findMobs(hunt)
				if not camps and not target.boss then
					if #mobs > 0 then checkedMain = true end
					if side then
						local left = {}
						for _, mob in findMobs(side.name) do
							if side.wave[mob.model] then table.insert(left, mob) end
						end
						if #left == 0 or now - side.started > SIDE_TIMEOUT then
							releaseAll(held)
							side, anchor = nil, nil
						end
					end
					if not side and #mobs == 0 and checkedMain then
						side = pickSide(root.Position, target)
						if side then
							releaseAll(held)
							anchor = nil
						end
					end
					-- Đang đánh bãi phụ thì đánh xong mới quay về
					if side then
						hunt, mobs = side.name, {}
						for _, mob in findMobs(hunt) do
							if side.wave[mob.model] then table.insert(mobs, mob) end
						end
					end
				end
				if #mobs > 0 then
					fought, campSince, orbitSince = true, nil, nil
					local range = math.max(auraRange, 60)
					for _, mob in mobs do
						local info = tracked[mob.model]
						if not info then
							info = { hum = mob.hum }
							tracked[mob.model] = info
						end
						mob.info = info
					end

					local function hit()
						for _, mob in mobs do
							if (mob.root.Position - root.Position).Magnitude <= range then
								mob.info.attacked = true
							end
						end
						attack(char, hum, root, range)
					end

					local function canPull(mob, center)
						local dist = (mob.root.Position - center).Magnitude
						return dist <= (mob.info.far and 40 or PULL_RANGE)
					end

					if not anchor or (not next(held) and now - centerAt >= 0.5) then
						centerAt = now
						local center, model = findCenter(mobs, findSpawns(hunt), root.Position)
						anchor = center
						local ground = groundAt(anchor)
						if ground and math.abs(ground.Y - model.root.Position.Y) > 30 then
							anchor, ground = model.root.Position, groundAt(model.root.Position)
						end
						groundY = ground and ground.Y
						anchorY = groundY and groundY + math.max(model.hum.HipHeight + model.root.Size.Y / 2, 3) or anchor.Y
					end

					local left = moveTo(root, Vector3.new(anchor.X, anchorY, anchor.Z) + HOVER, dt)

					local heldCount = 0
					for _ in held do heldCount += 1 end
					local waiting = 0
					for _, mob in mobs do
						if not held[mob.model] and canPull(mob, anchor) then
							if left <= GRAB_DISTANCE and heldCount < auraMax then
								holdMob(held, mob)
								heldCount += 1
							else
								waiting += 1
							end
						end
					end
					pin(held, anchor, groundY)

					if camps then
						if not wave and left <= 5 then
							wave = {}
							for _, mob in mobs do
								wave[mob.model] = mob.hum
							end
						end
						if wave then
							local alive = false
							for model, mobHum in wave do
								if model.Parent and mobHum.Health > 0 then
									alive = true
									break
								end
							end
							if not alive then
								nextCamp()
								return
							end
						end
					end

					if left <= 5 then
						equipMelee(char, hum)
						if now - lastAura >= AURA_DELAY then
							hit()
						end
						for model, info in held do
							if not info.lastHp or info.hum.Health < info.lastHp then
								info.damaged = info.damaged or info.lastHp ~= nil
								info.lastHp, info.idle = info.hum.Health, 0
							else
								info.idle += dt
							end
							if info.idle > (info.damaged and STUCK_TIME or NO_DAMAGE_TIME) and (info.origin - anchor).Magnitude > 40 then
								info.far = true
								info.root.CFrame = CFrame.new(info.origin)
								release(held, model)
							end
						end
					end

					if not next(held) and waiting == 0 then
						anchor = nil
					end
				elseif camps and fought then
					nextCamp()
				else
					anchor = nil
					local spawns = findSpawns(hunt)
					if target.boss then
						local boss = findAlive(hunt)
						if boss then spawns = { boss:GetPivot().Position } end
					end
					if #spawns == 0 and camps then
						spawns = { camps[camp].pos }
					end
					if #spawns > 0 then
						spawnIndex = (spawnIndex - 1) % #spawns + 1
						local point = spawns[spawnIndex] + HOVER
						if camps then
							if tryReset(point) then return end
							if moveTo(root, point, dt) <= 3 then
								checkedMain = true
								campSince = campSince or now
								if now - campSince >= 1.5 then
									campSince = nil
									spawnIndex += 1
									if spawnIndex > #spawns then nextCamp() end
								end
							end
						elseif not orbitSince then
							-- Đang giữ nhiệm vụ cấp độ thì bay, không tự sát để dịch chuyển
							if moveTo(root, point, dt) <= ORBIT_RADIUS then
								checkedMain, orbitSince = true, now
							end
						else
							orbitAngle += dt * ORBIT_SPEED / ORBIT_RADIUS
							local offset = Vector3.new(math.cos(orbitAngle), 0, math.sin(orbitAngle)) * ORBIT_RADIUS
							moveTo(root, point + offset, dt)
							if now - orbitSince >= ORBIT_TIME then
								orbitSince = nil
								spawnIndex += 1
							end
						end
					elseif camps then
						nextCamp()
					end
				end
				root.AssemblyLinearVelocity = Vector3.zero
			end

			while active() do
				local dt = RunService.Heartbeat:Wait()
				if not active() then break end
				local ok, err = pcall(step, dt)
				if not ok then
					if os.clock() - lastError > 10 then
						lastError = os.clock()
						notify("Lỗi farm: " .. tostring(err))
					end
					task.wait(1)
				end
			end
			cleanup()
		end

		FarmTab:AddDropdown("Chế độ farm", { LEVEL_MODE, BONE_MODE, CAKE_MODE }, function(v)
			levelFarm.mode = v
		end, "farm_mode")

		FarmTab:AddSwitch("Bật farm", false, function(v)
			if v then stopGift() end
			if v and chestFarm.enabled then
				setChestFarm(false)
			end
			levelFarm.enabled = v
			levelFarm.run += 1
			if levelFarm.cleanup then levelFarm.cleanup() end
			if v then
				task.spawn(runLevelFarm, levelFarm.run)
			elseif not v then
				ctx.refreshCollision()
			end
		end, "level_farm")
	end

	-- ===== HỘP QUÀ NOEL =====
	do
		local BOX_HOVER = Vector3.new(0, 8, 0)
		local MOB_HOVER = Vector3.new(0, 25, 0)
		local HIT_DISTANCE = 12
		local BOX_TIMEOUT = 20    -- đánh quá lâu không vỡ thì bỏ
		local BOX_RETRY = 60
		local BOX_HITS = 3        -- số đòn đủ để vỡ hộp
		local BOX_ROUNDS = 2      -- hộp còn nguyên thì đánh tối đa bấy nhiêu lượt
		local SPAWN_WAIT = 0.3    -- chờ thêm sau khi con quái cuối chết
		local SPAWN_WATCH = 3     -- vẫn theo dõi quái của hộp cũ trong lúc đi tiếp
		local SPAWN_RANGE = 150
		local MOB_TIMEOUT = 60
		local SUMMON_WAIT = 4     -- hộp vỡ: chờ kẹo hoặc quái tối đa
		local skipped = setmetatable({}, { __mode = "k" })
		local rounds = setmetatable({}, { __mode = "k" })

		-- Phần để đánh vào; nil nghĩa là hộp đã biến mất
		local function boxPart(box)
			if not box.Parent then return nil end
			if box:IsA("BasePart") then
				return box.Transparency < 1 and box or nil
			end
			-- Ưu tiên nắp hộp: đây là phần game gửi đi khi đánh tay
			local lid = box:FindFirstChild("RibbonLid", true)
			if lid and lid:IsA("BasePart") and lid.Transparency < 1 then return lid end
			for _, part in box:GetDescendants() do
				if part:IsA("BasePart") and part.Transparency < 1 then
					return part
				end
			end
			return nil
		end

		local function findBox(origin)
			local folder = workspace:FindFirstChild("ChristmasGiftBoxes")
			if not folder then return nil end
			local best, bestDist = nil, math.huge
			for _, box in folder:GetChildren() do
				local part = (not skipped[box] or os.clock() > skipped[box]) and boxPart(box)
				if part then
					local dist = (part.Position - origin).Magnitude
					if dist < bestDist then
						best, bestDist = box, dist
					end
				end
			end
			return best
		end

		local function myLevel()
			local data = LocalPlayer:FindFirstChild("Data")
			local value = data and data:FindFirstChild("Level")
			return value and value.Value
		end

		local function mobLevel(model, hum)
			local value = model:FindFirstChild("Level")
			local level = model:GetAttribute("Level") or (value and value:IsA("ValueBase") and value.Value)
			if type(level) == "number" then return level end
			for _, text in { hum.DisplayName, model.Name } do
				local found = string.match(text, "Lv%.?%s*(%d+)") or string.match(text, "Cấp%s*(%d+)")
				if found then return tonumber(found) end
			end
			return nil
		end

		local function snapshot()
			local seen = {}
			local folder = workspace:FindFirstChild("Enemies")
			if folder then
				for _, model in folder:GetChildren() do
					seen[model] = true
				end
			end
			return seen
		end

		-- Quái mới hiện gần hộp và bằng level mình (không đọc được level thì vẫn tính)
		local function summoned(before, center)
			local folder = workspace:FindFirstChild("Enemies")
			if not folder then return nil end
			for _, model in folder:GetChildren() do
				local hum = model:FindFirstChildOfClass("Humanoid")
				local root = model:FindFirstChild("HumanoidRootPart")
				if not before[model] and hum and root and hum.Health > 0 and (root.Position - center).Magnitude <= SPAWN_RANGE then
					local level = mobLevel(model, hum)
					if not level or level == myLevel() then
						return model, hum, root
					end
				end
			end
			return nil
		end

		local function equip(char, hum)
			if getWeapon(char, hum) then return end
			local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
			if not backpack then return end
			for _, tool in backpack:GetChildren() do
				if tool:IsA("Tool") and isMeleeWeapon(tool) then
					hum:EquipTool(tool)
					return
				end
			end
		end

		local function hitBox(char, hum, box, part)
			equip(char, hum)
			local tool = char:FindFirstChildOfClass("Tool")
			if not tool then return end
			lastAura = os.clock()
			local registerAttack = getNetRemote("RE/RegisterAttack")
			local registerHit = getNetRemote("RE/RegisterHit")
			if registerAttack and registerHit then
				combo = combo % 3 + 1
				registerAttack:FireServer(0.4, combo)
				sendHit(registerHit, getSendHits(), { { box, part, 0 } })
			end
			tool:Activate()
			return true
		end

		-- Một nhịp đánh chung: có cả quái lẫn hộp thì luân phiên
		local boxTurn = false
		local function strike(char, hum, root, box, part)
			if os.clock() - lastAura < AURA_DELAY then return end
			local range = math.max(auraRange, 60)
			local hasMobs = #getTargets(root.Position, range) > 0
			if not hasMobs and not part then return end
			boxTurn = not boxTurn
			if part and (boxTurn or not hasMobs) then
				return hitBox(char, hum, box, part)
			else
				equip(char, hum)
				attack(char, hum, root, range)
			end
		end

		-- Ghi độ trong suốt ban đầu: phần nào mờ đi hoặc bị xoá là hộp đã được nhận
		local function markBox(box)
			local marks = {}
			local list = box:GetDescendants()
			table.insert(list, box)
			for _, part in list do
				if part:IsA("BasePart") and part.Transparency < 0.5 then
					marks[part] = part.Transparency
				end
			end
			return marks
		end

		local function claimed(marks)
			for part, start in marks do
				if not part.Parent or part.Transparency > start + 0.1 then return true end
			end
			return false
		end

		-- Đếm số lần nhận kẹo: từ thông báo mới trên màn hình hoặc giá trị Candy tăng
		local candyCount = 0
		local function isCandy(text)
			text = string.lower(text)
			return string.find(text, "candy", 1, true) ~= nil
				or string.find(text, "candies", 1, true) ~= nil
				or string.find(text, "kẹo", 1, true) ~= nil
		end

		local function watchCandy()
			local connections = {}
			local gui = LocalPlayer:FindFirstChild("PlayerGui")
			if gui then
				table.insert(connections, gui.DescendantAdded:Connect(function(inst)
					if not inst:IsA("TextLabel") then return end
					task.defer(function()
						if isCandy(inst.Text) then candyCount += 1 end
					end)
				end))
			end
			local data = LocalPlayer:FindFirstChild("Data")
			if data then
				for _, value in data:GetChildren() do
					if (value:IsA("IntValue") or value:IsA("NumberValue")) and string.find(string.lower(value.Name), "cand", 1, true) then
						local last = value.Value
						table.insert(connections, value.Changed:Connect(function(new)
							if new > last then candyCount += 1 end
							last = new
						end))
					end
				end
			end
			return connections
		end

		local watches = {}
		local function pendingSummon()
			for i = #watches, 1, -1 do
				local watch = watches[i]
				if summoned(watch.before, watch.center) then return watch end
				if os.clock() > watch.expires then table.remove(watches, i) end
			end
			return nil
		end

		local function runGiftFarm(run)
			local function active()
				return giftFarm.enabled and giftFarm.run == run
			end

			local function killSummoned(before, center)
				local deadline = os.clock() + MOB_TIMEOUT
				local waitUntil = os.clock() + SPAWN_WAIT
				while active() and os.clock() < deadline do
					local dt = RunService.Heartbeat:Wait()
					local char, hum, root = getChar()
					if not char or not active() then return end
					holdCharacter(root)
					strike(char, hum, root)
					local model, _, mobRoot = summoned(before, center)
					if model then
						waitUntil = os.clock() + SPAWN_WAIT
						moveTo(root, mobRoot.Position + MOB_HOVER, dt)
					elseif os.clock() > waitUntil then
						return
					end
				end
			end

			local function breakBox(box)
				local before = snapshot()
				local center = box:GetPivot().Position
				local reachedAt
				local marks = markBox(box)
				local candyStart, brokenAt = nil, nil
				local hits = 0
				local function gotCandy()
					return candyStart ~= nil and candyCount > candyStart
				end
				while active() do
					local dt = RunService.Heartbeat:Wait()
					local char, hum, root = getChar()
					if not char or not active() then return end
					local watch = pendingSummon()
					if watch then
						killSummoned(watch.before, watch.center)
						return
					end
					if gotCandy() then
						skipped[box] = os.clock() + BOX_RETRY
						return -- hộp cho kẹo: sang hộp tiếp theo ngay
					end
					local part = boxPart(box)
					if not part or claimed(marks) then
						skipped[box] = os.clock() + BOX_RETRY
						brokenAt = os.clock()
						break
					end
					holdCharacter(root)
					center = part.Position
					if moveTo(root, center + BOX_HOVER, dt) <= HIT_DISTANCE then
						reachedAt = reachedAt or os.clock()
						candyStart = candyStart or candyCount -- chỉ tính kẹo từ lúc bắt đầu đánh
						if strike(char, hum, root, box, part) then
							hits += 1
							if hits >= BOX_HITS then
								brokenAt = os.clock()
								break
							end
						end
						if os.clock() - reachedAt > BOX_TIMEOUT then
							skipped[box] = os.clock() + BOX_RETRY
							warn("[Hộp quà] Đánh " .. BOX_TIMEOUT .. "s không vỡ, bỏ qua")
							break
						end
					else
						strike(char, hum, root) -- đang bay vẫn đánh quái trong tầm
					end
				end
				-- Hộp đã vỡ mà chưa thấy kẹo: nhiều khả năng là hộp quái, chờ tại chỗ
				if brokenAt then
					skipped[box] = os.clock() + BOX_RETRY
					while active() do
						if gotCandy() then return end
						if summoned(before, center) then
							killSummoned(before, center)
							return
						end
						if os.clock() - brokenAt > SUMMON_WAIT then
							if boxPart(box) and not claimed(marks) then
								rounds[box] = (rounds[box] or 0) + 1
								if rounds[box] < BOX_ROUNDS then
									skipped[box] = nil -- còn nguyên: đánh lại
								else
									skipped[box] = os.clock() + BOX_RETRY
								end
							else
								warn("[Hộp quà] Không thấy kẹo cũng không thấy quái, đi tiếp")
							end
							break
						end
						RunService.Heartbeat:Wait()
						local char, _, root = getChar()
						if not char then return end
						holdCharacter(root)
					end
				end
				-- Quái hiện muộn thì vẫn quay lại
				table.insert(watches, { before = before, center = center, expires = os.clock() + SPAWN_WATCH })
			end

			local candyConnections = watchCandy()
			while active() do
				local char, _, root = getChar()
				local box = char and findBox(root.Position)
				local watch = char and pendingSummon()
				if watch then
					killSummoned(watch.before, watch.center)
				elseif box then
					local ok, err = pcall(breakBox, box)
					if not ok then
						warn("[Hộp quà] " .. tostring(err))
						task.wait(1)
					end
				else
					if char then holdCharacter(root) end
					task.wait(0.5)
				end
			end
			for _, connection in candyConnections do
				connection:Disconnect()
			end
		end

		FarmTab:AddSwitch("Farm hộp quà", false, function(v)
			if not v then
				stopGift()
				return
			end
			setChestFarm(false)
			levelFarm.enabled = false
			levelFarm.run += 1
			if levelFarm.cleanup then levelFarm.cleanup() end
			giftFarm.enabled = true
			giftFarm.run += 1
			task.spawn(runGiftFarm, giftFarm.run)
		end, "gift_farm")

		ctx.onDestroy(stopGift)
	end

	local UtilityTab = Window:CreateTab("Tiện ích")
	local BUSO_DELAY = 1.75
	local busoEnabled, busoRunning = true, true
	UtilityTab:AddSwitch("Tự bật Haki", busoEnabled, function(v) busoEnabled = v end, "auto_buso")

	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
		local commF = remotes and remotes:WaitForChild("CommF_", 30)
		if not commF then return end
		while busoRunning do
			if busoEnabled then
				local char, hum = getChar()
				if char and hum and not char:FindFirstChild("HasBuso") then
					pcall(commF.InvokeServer, commF, "Buso")
				end
			end
			task.wait(BUSO_DELAY)
		end
	end)

	-- ===== TỘC V3/V4 =====
	do
		local V3_OFF, V3_FARM, V3_PVP, V3_BOTH = "Tắt", "Khi farm", "Khi PvP", "Cả hai"
		local v3Mode, v4Enabled, running = V3_OFF, false, true

		local LOW_HP = 0.4        -- "máu thấp"
		local FIGHT_RANGE = 150   -- có người chơi trong tầm này mới tính PvP
		local V3_DURATION = 10    -- ước đoán, chỉnh theo thực tế
		local lastV3, lastV4, v3Start = 0, 0, -math.huge
		local hits, lastHit, lastDealt = {}, -math.huge, -math.huge
		local fightStart
		local myHp, myHum, enemyHp = nil, nil, {}

		local function getRace()
			local data = LocalPlayer:FindFirstChild("Data")
			local race = data and data:FindFirstChild("Race")
			return race and race.Value or "?"
		end

		local function nearEnemies(root)
			local list = {}
			for _, player in Players:GetPlayers() do
				local char = player ~= LocalPlayer and player.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				local other = char and char:FindFirstChild("HumanoidRootPart")
				local mate = player.Team and player.Team == LocalPlayer.Team and player.Team.Name ~= "Pirates"
				if hum and other and hum.Health > 0 and not mate and (other.Position - root.Position).Magnitude <= FIGHT_RANGE then
					table.insert(list, { player = player, hum = hum, root = other })
				end
			end
			return list
		end

		-- Đoán đối thủ sắp tung chiêu: ở gần, quay mặt về mình, đang chạy animation hành động
		local function enemyCasting(enemies, root)
			for _, e in enemies do
				local delta = root.Position - e.root.Position
				local animator = e.hum:FindFirstChildOfClass("Animator")
				if animator and delta.Magnitude <= 60 and delta.Magnitude > 0 and e.root.CFrame.LookVector:Dot(delta.Unit) > 0.7 then
					for _, track in animator:GetPlayingAnimationTracks() do
						if track.Priority.Value >= Enum.AnimationPriority.Action.Value and track.TimePosition < 0.4 then
							return true
						end
					end
				end
			end
			return false
		end

		local function skillFrames()
			local gui = LocalPlayer:FindFirstChild("PlayerGui")
			local main = gui and gui:FindFirstChild("Main")
			return main and main:FindFirstChild("Skills")
		end

		-- Trả về danh sách phần thời gian hồi còn lại (0 = hồi xong) của chiêu thuộc các loại vũ khí
		local function cooldowns(types)
			local out = {}
			local skills = skillFrames()
			if not skills then return out end
			for _, container in { LocalPlayer.Character, LocalPlayer:FindFirstChildOfClass("Backpack") } do
				for _, tool in container:GetChildren() do
					local frame = tool:IsA("Tool") and types[tool.ToolTip] and skills:FindFirstChild(tool.Name)
					if frame then
						for _, key in { "Z", "X", "C", "V", "F" } do
							local skill = frame:FindFirstChild(key)
							local bar = skill and skill:FindFirstChild("Cooldown")
							if bar then table.insert(out, math.clamp(bar.Size.X.Scale, 0, 1)) end
						end
					end
				end
			end
			return out
		end

		local function ghoulReady()
			local data = LocalPlayer:FindFirstChild("Data")
			local stats = data and data:FindFirstChild("Stats")
			local function point(name)
				local stat = stats and stats:FindFirstChild(name)
				local level = stat and stat:FindFirstChild("Level")
				return level and level.Value or 0
			end
			if point("Demon Fruit") > math.max(point("Melee"), point("Sword")) then
				local list = cooldowns({ ["Blox Fruit"] = true })
				if #list == 0 then return true end
				for _, left in list do
					if left <= 0.2 then return true end
				end
				return false
			end
			local list = cooldowns({ Melee = true, Sword = true })
			if #list == 0 then return true end
			local sum = 0
			for _, left in list do sum += left end
			return sum / #list <= 0.5
		end

		local function useV3()
			local now = os.clock()
			if now - lastV3 < 2 then return end
			lastV3 = now
			if now - v3Start >= 30 then v3Start = now end
			local folder = ReplicatedStorage:FindFirstChild("Remotes")
			local remote = folder and folder:FindFirstChild("CommE")
			if remote then remote:FireServer("ActivateAbility") end
		end

		local function useV4(char)
			local now = os.clock()
			if now - lastV4 < 3 then return end
			local energy = char:FindFirstChild("RaceEnergy")
			local formed = char:FindFirstChild("RaceTransformed")
			if (formed and formed.Value) or (energy and energy.Value < 1) then return end
			local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
			local tool = char:FindFirstChild("Awakening") or (backpack and backpack:FindFirstChild("Awakening"))
			local remote = tool and tool:FindFirstChild("RemoteFunction")
			if remote then
				lastV4 = now
				task.spawn(pcall, remote.InvokeServer, remote, true)
			end
		end

		local function raceStep()
			local char, hum, root = getChar()
			if not char then myHum = nil return end
			local now = os.clock()
			if hum ~= myHum then
				myHum, myHp = hum, hum.Health
				table.clear(hits)
			end
			local enemies = nearEnemies(root)
			if hum.Health < myHp - 1 then
				lastHit = now
				table.insert(hits, now)
			end
			myHp = hum.Health
			while hits[1] and now - hits[1] > 2 do table.remove(hits, 1) end
			for _, e in enemies do
				local old = enemyHp[e.player]
				if old and e.hum.Health < old - 1 then lastDealt = now end
				enemyHp[e.player] = e.hum.Health
			end

			local farming = ctx.isFarming() or auraEnabled
			local pvp = #enemies > 0 and now - math.max(lastHit, lastDealt) < 20
			fightStart = pvp and (fightStart or now) or nil
			local ratio = hum.Health / math.max(hum.MaxHealth, 1)
			local combo2 = pvp and #hits >= 2
			local race = getRace()

			local farmOn = farming and (v3Mode == V3_FARM or v3Mode == V3_BOTH)
			local pvpOn = pvp and (v3Mode == V3_PVP or v3Mode == V3_BOTH)
			if farmOn or pvpOn then
				local use
				if race == "Cyborg" then
					use = now - lastHit < 1
				elseif race == "Mink" then
					use = ratio <= LOW_HP
				elseif race == "Skypiea" then
					use = true
				elseif farmOn then
					use = true
				elseif race == "Ghoul" then
					use = ghoulReady()
				else -- Fishman, Human
					use = ratio <= 0.75 or combo2
				end
				if use then useV3() end
			end

			if v4Enabled and (pvp or farming) then
				local use
				if race == "Ghoul" then
					local v3Ended = v3Start > 0 and now - v3Start >= V3_DURATION and now - v3Start < V3_DURATION + 5
					use = ratio <= LOW_HP or (pvp and (v3Ended or enemyCasting(enemies, root) or now - math.max(lastHit, fightStart) >= 7))
				else
					use = ratio <= 0.5 or combo2
				end
				if use then useV4(char) end
			end
		end

		UtilityTab:AddDropdown("Bật tộc V3 (thông minh)", { V3_OFF, V3_FARM, V3_PVP, V3_BOTH }, function(v) v3Mode = v end, "race_v3_mode")
		UtilityTab:AddSwitch("Tự bật tộc V4 (thông minh)", false, function(v) v4Enabled = v end, "race_v4")

		task.spawn(function()
			while running do
				local ok, err = pcall(raceStep)
				if not ok then warn("[Tộc] " .. tostring(err)) task.wait(3) end
				task.wait(0.2)
			end
		end)

		ctx.onDestroy(function()
			running, v4Enabled, v3Mode = false, false, V3_OFF
		end)
	end

	-- Haki quan sát: gửi lại định kỳ vì chưa biết cách đọc trạng thái bật/tắt
	do
		local KEN_DELAY = 5
		local kenEnabled, running = false, true
		UtilityTab:AddSwitch("Tự bật Haki quan sát", false, function(v) kenEnabled = v end, "auto_ken")
		task.spawn(function()
			while running do
				if kenEnabled and getChar() then
					local folder = ReplicatedStorage:FindFirstChild("Remotes")
					local remote = folder and folder:FindFirstChild("CommE")
					if remote then remote:FireServer("Ken", true) end
				end
				task.wait(KEN_DELAY)
			end
		end)
		ctx.onDestroy(function()
			running, kenEnabled = false, false
		end)
	end

	Window:Connect(RunService.Heartbeat, function()
		if giftFarm.enabled or not auraEnabled or os.clock() - lastAura < AURA_DELAY then return end
		local char, hum, root = getChar()
		if char then
			attack(char, hum, root)
		end
	end)

	ctx.onDestroy(function()
		auraEnabled = false
		busoRunning = false
		setChestFarm(false)
		levelFarm.enabled = false
		levelFarm.run += 1
		if levelFarm.cleanup then levelFarm.cleanup() end
	end)
end
