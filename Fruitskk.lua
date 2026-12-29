-- Blox Fruits: Winter 2026 Robux Gacha (PremiumChromaticWinterGacha26) Fake Gift & Spin
-- Full merged: Spin + Gift + Fake Fruit (Hold / Drop / Eat / Store) - visual only
-- Hotkey: F7 toggle main UI

local Players = game:GetService("Players")
local ContentProvider = game:GetService("ContentProvider")
local CoreGui = game:GetService("CoreGui")
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local LocalPlayer = Players.LocalPlayer
local Net = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("Net"))
local ItemConfig = require(ReplicatedStorage:WaitForChild("ItemConfig"))
local IdMap = require(ReplicatedStorage:WaitForChild("IdMap"))
local KEYS = require(ReplicatedStorage:WaitForChild("ItemReplicationService"):WaitForChild("KEYS"))
local Notification = require(ReplicatedStorage:WaitForChild("Notification"))
local Sound = require(ReplicatedStorage:WaitForChild("Util"):WaitForChild("Sound"))
local ConfirmationDialog = require(ReplicatedStorage:WaitForChild("React"):WaitForChild("Components"):WaitForChild("ConfirmationDialog"):WaitForChild("Controller"))
local GiftClaimWindow = require(ReplicatedStorage:WaitForChild("Controllers"):WaitForChild("UI"):WaitForChild("GiftClaimWindow"))

local BOX_NAME = "PremiumChromaticWinterGacha26"
local GUI_NAME = "FakeWinterRobuxSpinUI"

-- ============================================================
-- SESSION GUARD: reset mọi fake state khi vào session mới
-- ============================================================
local _SESSION_KEY = tostring(game.JobId) .. "|" .. tostring(game.PlaceId) .. "|" .. tostring(os.time())
if getgenv()._FakeWinterSessionKey ~= _SESSION_KEY then
	getgenv()._FakeWinterSessionKey = _SESSION_KEY
	getgenv()._FakeWinterGiftState = nil
	getgenv()._FakeWinterGiftHookInstalled = nil
	getgenv()._FakeWinterSpinStop = nil
	print("[FakeWinterSpin] Session mới — fake state đã reset (thoát game là mất).")
end

if getgenv()._FakeWinterSpinStop then
	pcall(getgenv()._FakeWinterSpinStop)
end

-- ============================================================
-- HELPERS
-- ============================================================
local function getGuiParent()
	if type(gethui) == "function" then
		local ok, hui = pcall(gethui)
		if ok and hui then return hui end
	end
	local ok = pcall(function() return CoreGui.Name end)
	if ok then return CoreGui end
	return LocalPlayer:WaitForChild("PlayerGui")
end

local function buildEntry(itemName, isGrandPrize)
	local itemId = IdMap.PhysicalMoveset[itemName]
	assert(itemId, "Missing PhysicalMoveset ID for: " .. tostring(itemName))
	local cfg = ItemConfig.match(itemId):unwrap()
	return {
		StorageName = cfg.Index.StorageKey,
		DisplayName = cfg.Display.Title or cfg.Display.Name or cfg.Index.StorageKey,
		ImageName = cfg.Index.StorageKey,
		Rarity = (cfg.Quality and cfg.Quality.Rarity) or "Mythical",
		ItemType = cfg.Index.IdType or "PhysicalMoveset",
		ItemId = itemId,
		Attributes = isGrandPrize and { GrandPrize = true } or {},
	}
end

local ALL_POOL_NAMES = {
	"Bluesteel Rocket", "Requiem Eagle", "Moonstone Ice", "Sundown Dark",
	"Daydream Portal", "Snow Leopard Tiger", "Ravenous Venom", "Frostbound Dragon (North)",
}
local TOP_ITEMS = {
	"Frostbound Dragon (North)", "Ravenous Venom", "Snow Leopard Tiger", "Daydream Portal",
}

local function buildRaffleData()
	local raffle = {}
	for _, name in ipairs(ALL_POOL_NAMES) do
		table.insert(raffle, buildEntry(name, name == "Frostbound Dragon (North)"))
	end
	return raffle
end

local function triggerFakeSpin(count, mode)
	local spinRemote = Net:RemoteEvent("SpinGacha")
	local raffleData = buildRaffleData()
	local winners = {}
	for i = 1, count do
		local chosenName
		if mode == "dragon" or count == 1 then
			chosenName = "Frostbound Dragon (North)"
		elseif mode == "top3" or count == 3 then
			local top3 = { "Frostbound Dragon (North)", "Ravenous Venom", "Snow Leopard Tiger" }
			chosenName = top3[((i - 1) % #top3) + 1]
		else
			chosenName = TOP_ITEMS[((i - 1) % #TOP_ITEMS) + 1]
		end
		table.insert(winners, buildEntry(chosenName, chosenName == "Frostbound Dragon (North)"))
	end
	local payload = { BoxName = BOX_NAME, RaffleData = raffleData, Winners = winners }
	assert(type(firesignal) == "function", "Executor không hỗ trợ firesignal()")
	firesignal(spinRemote.OnClientEvent, payload)
end

-- ============================================================
-- STATE
-- ============================================================
local state = getgenv()._FakeWinterGiftState or {}
state.fakeGifts = state.fakeGifts or {}
state.fakeOwnedPermFruits = state.fakeOwnedPermFruits or {}
state.fakeFruitTools = state.fakeFruitTools or {}   -- [name] = Tool
state.fakeHeldFruit = state.fakeHeldFruit or nil
state.fakeDroppedParts = state.fakeDroppedParts or {}  -- [part] = { name, conn, expireAt }
state.fakeShopEnabled = state.fakeShopEnabled or false
getgenv()._FakeWinterGiftState = state

local fakeGifts = state.fakeGifts
local giftFunction = Net:RemoteFunction("GiftFunction")
local shopNetwork = Net:RemoteEvent("ShopNetwork")
local onItemChangedRemote = Net:RemoteEvent("OnItemValueChanged")
local CommF_ = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("CommF_")
local fakeInvQty = {}

-- ============================================================
-- FAKE GIFT SYSTEM
-- ============================================================
local function addGiftCount(delta)
	local cur = LocalPlayer:GetAttribute("GiftCount")
	if type(cur) ~= "number" then cur = 0 end
	LocalPlayer:SetAttribute("GiftCount", math.max(0, cur + delta))
end

local function resolveSender(rawName)
	local clean = tostring(rawName or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("^@", "")
	if clean == "" then clean = "rip_indra" end
	local lowerClean = string.lower(clean)
	for _, p in ipairs(Players:GetPlayers()) do
		if string.lower(p.Name) == lowerClean or string.lower(p.DisplayName) == lowerClean then
			return p.Name, p.UserId, true
		end
	end
	local ok, id = pcall(function() return Players:GetUserIdFromNameAsync(clean) end)
	if ok and type(id) == "number" and id > 0 then
		local ok2, realName = pcall(function() return Players:GetNameFromUserIdAsync(id) end)
		return (ok2 and realName) or clean, id, true
	end
	return clean, 1, false
end

local function sendFakeGift(count, senderName, message)
	assert(type(firesignal) == "function", "Executor không hỗ trợ firesignal()")
	local boxKey = ("x%d Chromatic Winter 2026 Box"):format(count)
	local uid = "FAKE_GIFT_" .. HttpService:GenerateGUID(false)
	local sentAt = os.time()
	local resolvedName, senderUserId, found = resolveSender(senderName)
	local thumbUrl = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(senderUserId)
	task.spawn(function() pcall(function() ContentProvider:PreloadAsync({ thumbUrl }) end) end)

	fakeGifts[uid] = {
		boxKey = boxKey, count = count, senderName = resolvedName,
		senderUserId = senderUserId, sentAt = sentAt,
		message = message or ("Gift x" .. tostring(count) .. " Winter 2026 Box!"),
	}
	firesignal(shopNetwork.OnClientEvent, {
		Context = "GiftsChanged",
		Added = { [uid] = {
			s = boxKey, u = senderUserId, n = resolvedName, t = sentAt,
			m = fakeGifts[uid].message,
		}},
	})
	addGiftCount(1)
	print(("[FakeWinterSpin] Sent fake gift: %s from %s (UserId=%d, Found=%s)"):format(boxKey, resolvedName, senderUserId, tostring(found)))
	return resolvedName, senderUserId, found
end

local function addFakeInventoryItem(storageName)
	local ok, cfg = pcall(function()
		return ItemConfig.tryGet(storageName, "Redeemable") or ItemConfig.tryGet(storageName)
	end)
	if not ok or not cfg or not cfg.Index or not cfg.Index.ItemId then return end
	local id = cfg.Index.ItemId
	fakeInvQty[id] = (fakeInvQty[id] or 0) + 1
	if type(firesignal) == "function" then
		pcall(firesignal, onItemChangedRemote.OnClientEvent, {
			{ Key = KEYS.IS_OWNED, ItemId = id, Value = true },
			{ Key = KEYS.QUANTITY, ItemId = id, Value = fakeInvQty[id] },
			{ Key = KEYS.IS_NEW, ItemId = id, Value = true },
		})
	end
end

local claimFakeGift
claimFakeGift = function(uid)
	local data = fakeGifts[uid]
	if not data then return false end
	fakeGifts[uid] = nil
	firesignal(shopNetwork.OnClientEvent, {
		Context = "GiftsChanged",
		Removed = { uid },
		History = { Added = { [uid] = {
			s = data.boxKey, u = data.senderUserId, n = data.senderName, t = data.sentAt,
			m = data.message, claimed = { tc = os.time() },
		}}},
	})
	addGiftCount(-1)
	task.defer(function()
		pcall(function() if GiftClaimWindow:IsOpen() then GiftClaimWindow:Close() end end)
		task.wait(0.15)
		local winterCount = tonumber(string.match(data.boxKey or "", "^x(%d+) Chromatic Winter 2026 Box$"))
		if winterCount then
			triggerFakeSpin(winterCount, winterCount == 1 and "dragon" or "mythical")
		else
			local permFruit = string.match(tostring(data.boxKey or ""), "^Permanent (.+)$")
			if permFruit then state.fakeOwnedPermFruits[permFruit] = true end
			addFakeInventoryItem(data.boxKey)
			pcall(function()
				Notification.new(("<Color=Green>Claimed <%s>!<Color=/>"):format(tostring(data.boxKey)), 5):Display()
			end)
		end
	end)
	return true
end

-- ============================================================
-- CROSS-CLIENT SYNC (cùng PC nhiều acc)
-- ============================================================
local SYNC_FILE = "fake_gift_sync.json"
local seenSyncIds = {}

local function readSyncQueue()
	if type(isfile) ~= "function" or type(readfile) ~= "function" then return {} end
	if not isfile(SYNC_FILE) then return {} end
	local ok, raw = pcall(readfile, SYNC_FILE)
	if not ok or type(raw) ~= "string" or raw == "" then return {} end
	local ok2, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
	if ok2 and type(decoded) == "table" then return decoded end
	return {}
end

local function writeSyncQueue(tbl)
	if type(writefile) ~= "function" then return end
	local now = os.time()
	local pruned = {}
	for _, entry in ipairs(tbl) do
		if type(entry) == "table" and type(entry.sentAt) == "number" and (now - entry.sentAt) < 600 then
			table.insert(pruned, entry)
		end
	end
	pcall(writefile, SYNC_FILE, HttpService:JSONEncode(pruned))
end

local function pushCrossClientGift(data)
	local queue = readSyncQueue()
	table.insert(queue, {
		uid = "SYNC_GIFT_" .. HttpService:GenerateGUID(false),
		receiverUserId = tonumber(data.ReceiverUserId),
		receiverName = tostring(data.ReceiverName or ""),
		storageName = data.StorageName,
		senderUserId = LocalPlayer.UserId,
		senderName = LocalPlayer.Name,
		message = data.Message or ("Gift from @" .. LocalPlayer.Name),
		sentAt = os.time(),
	})
	writeSyncQueue(queue)
end

local function deliverIncomingSyncGift(entry)
	if seenSyncIds[entry.uid] then return end
	seenSyncIds[entry.uid] = true
	local thumbUrl = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(entry.senderUserId or 1)
	task.spawn(function() pcall(function() ContentProvider:PreloadAsync({ thumbUrl }) end) end)
	fakeGifts[entry.uid] = {
		boxKey = entry.storageName,
		count = tonumber(string.match(entry.storageName or "", "^x(%d+)")) or 1,
		senderName = entry.senderName, senderUserId = entry.senderUserId,
		sentAt = entry.sentAt, message = entry.message,
	}
	if type(firesignal) == "function" then
		firesignal(shopNetwork.OnClientEvent, {
			Context = "GiftsChanged",
			Added = { [entry.uid] = {
				s = entry.storageName, u = entry.senderUserId, n = entry.senderName,
				t = entry.sentAt, m = entry.message,
			}},
		})
	end
	addGiftCount(1)
	pcall(function()
		Notification.new(("<Color=Yellow>@%s sent you a gift: <%s>!<Color=/>"):format(tostring(entry.senderName), tostring(entry.storageName)), 6):Display()
	end)
end

-- ============================================================
-- FAKE SHOP PURCHASE
-- ============================================================
local function handleFakeShopPurchase(data)
	local storageName = (type(data) == "table" and data.StorageName) or "Item"
	local action = type(data) == "table" and data.PurchaseAction or nil
	local receiverName = type(data) == "table" and data.ReceiverName or nil
	local receiverUserId = type(data) == "table" and data.ReceiverUserId or nil
	task.defer(function()
		local promptText
		if action == "Gift" and receiverName then
			promptText = ("Confirm gifting <%s> to @%s?"):format(storageName, receiverName)
		elseif action == "Store" then
			promptText = ("Confirm storing <%s> in your Inventory?"):format(storageName)
		else
			promptText = ("Confirm purchasing <%s>?"):format(storageName)
		end
		local confirmed = nil
		local okDialog = pcall(function()
			ConfirmationDialog.new("Confirm Purchase", promptText, function(choice)
				confirmed = (choice == true)
			end, "Buy", "Cancel")
		end)
		if okDialog then
			while confirmed == nil do task.wait(0.05) end
		else
			task.wait(0.35); confirmed = true
		end
		if type(firesignal) == "function" then
			pcall(firesignal, MarketplaceService.PromptProductPurchaseFinished, LocalPlayer.UserId, 0, confirmed)
			pcall(firesignal, MarketplaceService.PromptGamePassPurchaseFinished, LocalPlayer, 0, confirmed)
		end
		if not confirmed then return end
		pcall(function() Sound:Play("Blox_Purchase_01", nil, nil, nil, 2) end)
		local winterCount = tonumber(string.match(storageName, "^x(%d+) Chromatic Winter 2026 Box$"))
		if action == "Gift" and receiverName then
			if receiverUserId or receiverName ~= "" then pushCrossClientGift(data) end
			pcall(function()
				Notification.new(("<Color=Green>Successfully gifted <%s> to @%s!<Color=/>"):format(storageName, receiverName), 5):Display()
			end)
		elseif action == "Store" then
			local permFruit = string.match(tostring(storageName), "^Permanent (.+)$")
			if permFruit then state.fakeOwnedPermFruits[permFruit] = true end
			addFakeInventoryItem(storageName)
			pcall(function()
				Notification.new(("<Color=Green>Stored <%s> in your Inventory!<Color=/>"):format(storageName), 5):Display()
			end)
		elseif winterCount then
			triggerFakeSpin(winterCount, winterCount == 1 and "dragon" or "mythical")
		else
			local permFruit = string.match(tostring(storageName), "^Permanent (.+)$")
			if permFruit then state.fakeOwnedPermFruits[permFruit] = true end
			addFakeInventoryItem(storageName)
			pcall(function()
				Notification.new(("<Color=Green>Successfully purchased <%s>!<Color=/>"):format(storageName), 5):Display()
			end)
		end
	end)
	return true
end

-- ============================================================
-- FAKE FRUIT VISUAL SYSTEM
-- ============================================================
local FAKE_FRUIT_TAG = "FakeFruitVisualOnly"
local FAKE_DROPPED_TAG = "FakeDroppedFruitVisual"

local function getFruitConfig(fruitName)
	if not fruitName or fruitName == "" then return nil end
	local cfg = nil
	pcall(function()
		cfg = ItemConfig.tryGet(fruitName, "Moveset")
			or ItemConfig.tryGet(fruitName, "PhysicalMoveset")
			or ItemConfig.tryGet(fruitName)
	end)
	return cfg
end

local function getFruitSprite(fruitName)
	local cfg = getFruitConfig(fruitName)
	local sp = cfg and cfg.Display and cfg.Display.Sprite
	return sp and sp.Image, sp and sp.ImageRectOffset, sp and sp.ImageRectSize
end

-- Fallback color theo rarity
local function getFruitColor(fruitName)
	local cfg = getFruitConfig(fruitName)
	local rarity = cfg and cfg.Quality and cfg.Quality.Rarity or "Common"
	local map = {
		Common = Color3.fromRGB(180, 180, 180),
		Uncommon = Color3.fromRGB(90, 200, 90),
		Rare = Color3.fromRGB(80, 140, 220),
		Legendary = Color3.fromRGB(190, 90, 220),
		Mythical = Color3.fromRGB(255, 90, 90),
	}
	return map[rarity] or map.Common
end

-- Tìm model fruit thật trong ReplicatedStorage
local function findRealFruitModel(fruitName)
	local roots = {
		ReplicatedStorage:FindFirstChild("Fruits"),
		ReplicatedStorage:FindFirstChild("FruitModels"),
		ReplicatedStorage:FindFirstChild("Items"),
		ReplicatedStorage:FindFirstChild("Models"),
		ReplicatedStorage:FindFirstChild("Assets"),
		ReplicatedStorage,
	}
	for _, r in ipairs(roots) do
		if r then
			local m = r:FindFirstChild(fruitName, true)
			if m and (m:IsA("Model") or m:IsA("BasePart")) then
				return m
			end
		end
	end
	return nil
end

-- Tạo Tool visual cho fruit (cầm tay / trong backpack)
local function createFakeFruitTool(fruitName, fruitState)
	local cfg = getFruitConfig(fruitName)
	local tool = Instance.new("Tool")
	tool.Name = fruitName
	tool.ToolTip = "Blox Fruit"
	tool.CanBeDropped = false
	tool.RequiresHandle = (fruitState ~= "held")
	tool:SetAttribute(FAKE_FRUIT_TAG, true)
	tool:SetAttribute("FakeFruitState", fruitState or "stored")
	if cfg and cfg.Index and cfg.Index.ItemId then
		tool:SetAttribute("ItemId", cfg.Index.ItemId)
	end

	if fruitState ~= "held" then
		local handle = nil
		local realModel = findRealFruitModel(fruitName)
		if realModel then
			if realModel:IsA("BasePart") then
				handle = realModel:Clone()
				handle.Name = "Handle"
			elseif realModel:IsA("Model") then
				local mp = realModel.PrimaryPart or realModel:FindFirstChildWhichIsA("BasePart")
				if mp then
					handle = mp:Clone()
					handle.Name = "Handle"
					for _, ch in ipairs(realModel:GetChildren()) do
						if ch ~= mp and (ch:IsA("BasePart") or ch:IsA("MeshPart")) then
							ch:Clone().Parent = handle
						end
					end
				end
			end
		end
		if not handle then
			handle = Instance.new("Part")
			handle.Name = "Handle"
			handle.Size = Vector3.new(0.9, 0.9, 0.9)
			handle.Material = Enum.Material.Neon
			handle.Color = getFruitColor(fruitName)
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Scale = Vector3.new(1.2, 1.2, 1.2)
			mesh.Parent = handle
		end
		handle.CanCollide = false
		handle.Anchored = false
		handle.Massless = true
		handle.Parent = tool
		tool.GripPos = Vector3.new(0, -0.3, 0)
	end
	return tool
end

local function destroyFakeFruitTool(fruitName)
	local char = LocalPlayer.Character
	local backpack = LocalPlayer:FindFirstChild("Backpack")
	for _, container in ipairs({ char, backpack }) do
		if container then
			for _, t in ipairs(container:GetChildren()) do
				if t:IsA("Tool") and t:GetAttribute(FAKE_FRUIT_TAG) and t.Name == fruitName then
					pcall(function() t:Destroy() end)
				end
			end
		end
	end
	state.fakeFruitTools[fruitName] = nil
	if state.fakeHeldFruit == fruitName then state.fakeHeldFruit = nil end
end

-- CẦM: tool vào Character
local function holdFruit(fruitName)
	if not fruitName or fruitName == "" then return nil end
	local char = LocalPlayer.Character
	if not char then return nil end
	destroyFakeFruitTool(fruitName)
	local tool = createFakeFruitTool(fruitName, "held")
	tool.Parent = char
	state.fakeFruitTools[fruitName] = tool
	state.fakeHeldFruit = fruitName
	pcall(function()
		Notification.new(("<Color=Cyan>Đang cầm %s<Color=/>"):format(fruitName), 3):Display()
	end)
	return tool
end

-- LƯU KHO: tool vào Backpack
local function storeFruit(fruitName)
	if not fruitName or fruitName == "" then return nil end
	local backpack = LocalPlayer:WaitForChild("Backpack")
	destroyFakeFruitTool(fruitName)
	local tool = createFakeFruitTool(fruitName, "stored")
	tool.Parent = backpack
	state.fakeFruitTools[fruitName] = tool
	pcall(function()
		Notification.new(("<Color=Green>Đã lưu %s vào túi<Color=/>"):format(fruitName), 3):Display()
	end)
	return tool
end

-- TẠO PHYSICAL FRUIT TRÊN MẶT ĐẤT
local function spawnPhysicalFruit(fruitName, pos)
	local part
	local realModel = findRealFruitModel(fruitName)
	if realModel and realModel:IsA("Model") and realModel.PrimaryPart then
		local model = realModel:Clone()
		model:SetPrimaryPartCFrame(CFrame.new(pos))
		for _, p in ipairs(model:GetDescendants()) do
			if p:IsA("BasePart") then
				p.Anchored = false
				p.CanCollide = true
				p.Massless = true
			end
		end
		model:SetAttribute(FAKE_DROPPED_TAG, true)
		model:SetAttribute("FruitName", fruitName)
		model.Parent = workspace
		part = model.PrimaryPart
		-- gán model cho part để pickup dễ
		part:SetAttribute("FakeDroppedModel", model)
	else
		part = Instance.new("Part")
		part.Size = Vector3.new(1.6, 1.6, 1.6)
		part.Shape = Enum.PartType.Ball
		part.Material = Enum.Material.Neon
		part.Color = getFruitColor(fruitName)
		part.Position = pos
		part.Anchored = false
		part.CanCollide = true
		part.Massless = true
		part.Name = "Fruit_" .. fruitName
		part:SetAttribute(FAKE_DROPPED_TAG, true)
		part:SetAttribute("FruitName", fruitName)
		-- BillBoardGui hiển thị sprite giống fruit thật
		local img, offset, size = getFruitSprite(fruitName)
		if img then
			local bb = Instance.new("BillboardGui")
			bb.Size = UDim2.fromOffset(80, 80)
			bb.AlwaysOnTop = true
			bb.StudsOffset = Vector3.new(0, 1.6, 0)
			bb.Parent = part
			local il = Instance.new("ImageLabel")
			il.Size = UDim2.fromScale(1, 1)
			il.BackgroundTransparency = 1
			il.Image = img
			if offset then il.ImageRectOffset = offset end
			if size then il.ImageRectSize = size end
			il.Parent = bb
		end
		part.Parent = workspace
	end

	-- Pickup: chạm vào → nhặt
	if part then
		local pickupConns = {}
		local function handleTouch(hit)
			local char = LocalPlayer.Character
			if char and (hit:IsDescendantOf(char) or hit == char) then
				-- pickup
				for _, c in ipairs(pickupConns) do pcall(function() c:Disconnect() end) end
				table.clear(pickupConns)
				local model = part:GetAttribute("FakeDroppedModel")
				if model and model.Destroy then pcall(function() model:Destroy() end) end
				pcall(function() part:Destroy() end)
				state.fakeDroppedParts[part] = nil
				storeFruit(fruitName)
				pcall(function()
					Notification.new(("<Color=Green>Đã nhặt %s!<Color=/>"):format(fruitName), 3):Display()
				end)
			end
		end
		table.insert(pickupConns, part.Touched:Connect(handleTouch))
		if part:GetAttribute("FakeDroppedModel") then
			local model = part:GetAttribute("FakeDroppedModel")
			for _, p in ipairs(model:GetDescendants()) do
				if p:IsA("BasePart") then
					table.insert(pickupConns, p.Touched:Connect(handleTouch))
				end
			end
		end

		-- Hết hạn sau 5 phút
		state.fakeDroppedParts[part] = {
			name = fruitName,
			conns = pickupConns,
			model = part:GetAttribute("FakeDroppedModel"),
			expireAt = os.time() + 300,
		}
	end
	return part
end

-- THẢ: từ tay xuống đất
local function dropHeldFruit(fruitName)
	fruitName = fruitName or state.fakeHeldFruit
	if not fruitName then return end
	local char = LocalPlayer.Character
	if not char then return end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local dropPos = hrp.Position + hrp.CFrame.LookVector * 6 + Vector3.new(0, 2, 0)
	destroyFakeFruitTool(fruitName)
	spawnPhysicalFruit(fruitName, dropPos)
	pcall(function()
		Notification.new(("<Color=Yellow>Đã thả %s xuống đất<Color=/>"):format(fruitName), 3):Display()
	end)
end

-- THẢ: từ kho (backpack) xuống đất (không cần cầm trước)
local function dropFruitFromInventory(fruitName)
	if not fruitName then return end
	local char = LocalPlayer.Character
	if not char then return end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local dropPos = hrp.Position + hrp.CFrame.LookVector * 6 + Vector3.new(0, 2, 0)
	destroyFakeFruitTool(fruitName)
	spawnPhysicalFruit(fruitName, dropPos)
	pcall(function()
		Notification.new(("<Color=Yellow>Đã thả %s xuống đất<Color=/>"):format(fruitName), 3):Display()
	end)
end

-- ĂN: biến thành Devil Fruit (slot 1), fruit cũ tự rơi ra đất
local function eatFruit(fruitName)
	if not fruitName or fruitName == "" then return end
	local char = LocalPlayer.Character
	if not char then return end
	local hrp = char:FindFirstChild("HumanoidRootPart")

	-- Kiểm tra xem có fruit tool này không
	local tool = state.fakeFruitTools[fruitName]
	if not tool or not tool.Parent then
		-- Cho phép ăn nếu có trong fakeOwnedPermFruits
		if not state.fakeOwnedPermFruits[fruitName] then
			pcall(function()
				Notification.new(("<Color=Red>Không có %s để ăn<Color=/>"):format(fruitName), 3):Display()
			end)
			return
		end
	end

	-- Lấy Devil Fruit cũ (nếu có)
	local oldFruit = nil
	pcall(function()
		local dataFolder = LocalPlayer:FindFirstChild("Data")
		local df = dataFolder and dataFolder:FindFirstChild("DevilFruit")
		if df and df:IsA("StringValue") then
			oldFruit = df.Value
		end
	end)

	-- Xác nhận
	local confirmed = nil
	local okDialog = pcall(function()
		ConfirmationDialog.new("Eat Fruit", ("Bạn có chắc muốn ăn <%s>? Không thể hoàn tác!"):format(fruitName), function(choice)
			confirmed = (choice == true)
		end, "Eat", "Cancel")
	end)
	if okDialog then
		task.spawn(function()
			while confirmed == nil do task.wait(0.05) end
			if confirmed then doEat() end
		end)
	else
		doEat()
	end

	function doEat()
		-- Xoá tool
		destroyFakeFruitTool(fruitName)
		state.fakeOwnedPermFruits[fruitName] = nil

		-- Nếu có fruit cũ → thả ra đất (giống game thật)
		if oldFruit and oldFruit ~= "" and oldFruit ~= fruitName and hrp then
			local dropPos = hrp.Position + hrp.CFrame.LookVector * 5 + Vector3.new(0, 2, 0)
			task.spawn(function()
				spawnPhysicalFruit(oldFruit, dropPos)
			end)
			pcall(function()
				Notification.new(("<Color=Yellow>%s cũ đã rơi ra đất<Color=/>"):format(oldFruit), 3):Display()
			end)
		end

		-- Set Devil Fruit mới
		pcall(function()
			local dataFolder = LocalPlayer:FindFirstChild("Data")
			local df = dataFolder and dataFolder:FindFirstChild("DevilFruit")
			if df and df:IsA("StringValue") then
				df.Value = fruitName
			end
		end)

		pcall(function()
			Sound:Play("Blox_Fruit_Eat_01", nil, nil, nil, 2)
		end)
		pcall(function()
			Notification.new(("<Color=Cyan>Đã ăn %s — nhân vật giờ có Devil Fruit (visual)<Color=/>"):format(fruitName), 5):Display()
		end)

		-- Refresh UI list
		if state._refreshFruitList then
			pcall(state._refreshFruitList)
		end
	end
	return true
end

-- Equip như Devil Fruit slot 2 (dùng lại hàm gốc)
local function equipFakeSlot2(fruitName, formId)
	local backpack = LocalPlayer:WaitForChild("Backpack")
	local char = LocalPlayer.Character
	pcall(function()
		local dataFolder = LocalPlayer:FindFirstChild("Data")
		local df = dataFolder and dataFolder:FindFirstChild("DevilFruit")
		if df and df:IsA("StringValue") then df.Value = fruitName end
	end)
	local cfg = getFruitConfig(fruitName)
	local sp = cfg and cfg.Display and cfg.Display.Sprite
	local existingFruit = nil
	for _, container in ipairs({ backpack, char }) do
		if container then
			for _, t in ipairs(container:GetChildren()) do
				if t:IsA("Tool") and t.ToolTip == "Blox Fruit" and not t:GetAttribute(FAKE_FRUIT_TAG) then
					existingFruit = t; break
				end
			end
		end
		if existingFruit then break end
	end
	if existingFruit then
		local wasEquipped = (existingFruit.Parent == char)
		existingFruit.Parent = backpack
		existingFruit.Name = fruitName
		if sp then
			existingFruit:SetAttribute("OriginalImage", sp.Image)
			existingFruit:SetAttribute("ImageRectOffset", sp.ImageRectOffset)
			existingFruit:SetAttribute("ImageRectSize", sp.ImageRectSize)
		end
		if wasEquipped and char then existingFruit.Parent = char end
	else
		local tool = Instance.new("Tool")
		tool.Name = fruitName; tool.RequiresHandle = false; tool.ToolTip = "Blox Fruit"
		tool:SetAttribute("FakePermEquip", true)
		if cfg and cfg.Index and cfg.Index.ItemId then tool:SetAttribute("ItemId", cfg.Index.ItemId) end
		if sp then
			tool:SetAttribute("OriginalImage", sp.Image)
			tool:SetAttribute("ImageRectOffset", sp.ImageRectOffset)
			tool:SetAttribute("ImageRectSize", sp.ImageRectSize)
		end
		tool.Parent = backpack
	end
	pcall(function()
		Notification.new(("<Color=Cyan>Equipped %s!<Color=/>"):format(fruitName), 4):Display()
	end)
end

state.claimFakeGift = claimFakeGift
state.handleFakeShopPurchase = handleFakeShopPurchase
state.equipFakeSlot2 = equipFakeSlot2
state.holdFruit = holdFruit
state.storeFruit = storeFruit
state.dropHeldFruit = dropHeldFruit
state.dropFruitFromInventory = dropFruitFromInventory
state.eatFruit = eatFruit
state.spawnPhysicalFruit = spawnPhysicalFruit

-- ============================================================
-- RESPAWN: tự động cầm lại fruit đang cầm
-- ============================================================
LocalPlayer.CharacterAdded:Connect(function()
	task.wait(1.2)
	if state.fakeHeldFruit then
		local tool = state.fakeFruitTools[state.fakeHeldFruit]
		if not tool or tool.Parent == nil or not tool.Parent:IsDescendantOf(workspace) then
			task.defer(function()
				pcall(holdFruit, state.fakeHeldFruit)
			end)
		end
	end
end)

-- ============================================================
-- AUTO CLEANUP dropped fruits hết hạn
-- ============================================================
task.spawn(function()
	while true do
		task.wait(15)
		local now = os.time()
		for part, info in pairs(state.fakeDroppedParts) do
			if not part or not part.Parent or now >= info.expireAt then
				if info and info.conns then
					for _, c in ipairs(info.conns) do pcall(function() c:Disconnect() end) end
				end
				if info and info.model then pcall(function() info.model:Destroy() end) end
				if part and part.Parent then pcall(function() part:Destroy() end) end
				state.fakeDroppedParts[part] = nil
			end
		end
	end
end)

-- ============================================================
-- HOOK: GiftFunction + CommF_
-- ============================================================
if type(hookmetamethod) == "function" and type(getnamecallmethod) == "function" then
	if not getgenv()._FakeWinterGiftHookInstalled then
		getgenv()._FakeWinterGiftHookInstalled = true
		local oldNamecall
		oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
			local method = getnamecallmethod()
			if not checkcaller() and method == "InvokeServer" then
				local s = getgenv()._FakeWinterGiftState
				if self == giftFunction then
					local args = ...
					if type(args) == "table" and args.Context == "Claim" and s and s.fakeGifts[args.UID] then
						return s.claimFakeGift(args.UID)
					end
				elseif self == CommF_ and s then
					local cmd, arg1, arg2 = ...
					if cmd == "buyRobuxShop" and s.fakeShopEnabled and s.handleFakeShopPurchase then
						return s.handleFakeShopPurchase(arg1)
					elseif cmd == "SwitchFruit" and type(arg1) == "string" and s.fakeOwnedPermFruits and s.fakeOwnedPermFruits[arg1] then
						task.defer(function() pcall(s.equipFakeSlot2, arg1, arg2) end)
						return true, nil
					elseif cmd == "GetFruits" and s.fakeOwnedPermFruits and next(s.fakeOwnedPermFruits) ~= nil then
						local res = oldNamecall(self, ...)
						if type(res) == "table" then
							local cloned = {}
							for k, v in pairs(res) do
								if type(v) == "table" and s.fakeOwnedPermFruits[v.Name] then
									local copy = {}
									for fk, fv in pairs(v) do copy[fk] = fv end
									copy.HasPermanent = true
									cloned[k] = copy
								else
									cloned[k] = v
								end
							end
							return cloned
						end
						return res
					end
				end
			end
			return oldNamecall(self, ...)
		end))
	end
else
	warn("[FakeWinterSpin] hookmetamethod không khả dụng — hook gift/shop bị skip.")
end

-- ============================================================
-- UI
-- ============================================================
local guiParent = getGuiParent()
local existing = guiParent:FindFirstChild(GUI_NAME)
if existing then existing:Destroy() end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = GUI_NAME
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = guiParent

-- ===== Main Frame =====
local frame = Instance.new("Frame")
frame.Name = "MainFrame"
frame.Size = UDim2.fromOffset(240, 400)
frame.Position = UDim2.new(0, 22, 0, 110)
frame.BackgroundColor3 = Color3.fromRGB(16, 20, 32)
frame.BackgroundTransparency = 0.08
frame.BorderSizePixel = 0
frame.Active = true
frame.Draggable = true
frame.Parent = screenGui
local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 10); corner.Parent = frame
local stroke = Instance.new("UIStroke"); stroke.Thickness = 1.8; stroke.Color = Color3.fromRGB(0, 185, 255); stroke.Parent = frame

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -34, 0, 26); title.Position = UDim2.fromOffset(10, 4)
title.BackgroundTransparency = 1; title.Font = Enum.Font.GothamBold; title.TextSize = 13
title.TextXAlignment = Enum.TextXAlignment.Left; title.TextColor3 = Color3.fromRGB(130, 225, 255)
title.Text = "Fake Winter Gift & Spin [F7]"; title.Parent = frame

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(22, 22); closeBtn.Position = UDim2.new(1, -26, 0, 5)
closeBtn.BackgroundColor3 = Color3.fromRGB(180, 50, 60); closeBtn.BorderSizePixel = 0
closeBtn.Font = Enum.Font.GothamBold; closeBtn.TextSize = 12; closeBtn.TextColor3 = Color3.new(1, 1, 1)
closeBtn.Text = "X"; closeBtn.Parent = frame
local closeCorner = Instance.new("UICorner"); closeCorner.CornerRadius = UDim.new(0, 6); closeCorner.Parent = closeBtn

local avatarPreview = Instance.new("ImageLabel")
avatarPreview.Size = UDim2.fromOffset(26, 26); avatarPreview.Position = UDim2.fromOffset(10, 34)
avatarPreview.BackgroundColor3 = Color3.fromRGB(28, 34, 52); avatarPreview.BorderSizePixel = 0
avatarPreview.Image = "rbxthumb://type=AvatarHeadShot&id=3095250&w=150&h=150"; avatarPreview.Parent = frame
local avCorner = Instance.new("UICorner"); avCorner.CornerRadius = UDim.new(1, 0); avCorner.Parent = avatarPreview

local senderBox = Instance.new("TextBox")
senderBox.Size = UDim2.new(1, -52, 0, 26); senderBox.Position = UDim2.fromOffset(42, 34)
senderBox.BackgroundColor3 = Color3.fromRGB(28, 34, 52); senderBox.BorderSizePixel = 0
senderBox.Font = Enum.Font.Gotham; senderBox.TextSize = 12; senderBox.TextColor3 = Color3.new(1, 1, 1)
senderBox.PlaceholderText = "Tên người gửi"; senderBox.Text = "rip_indra"
senderBox.ClearTextOnFocus = false; senderBox.Parent = frame
local sbCorner = Instance.new("UICorner"); sbCorner.CornerRadius = UDim.new(0, 6); sbCorner.Parent = senderBox

local function refreshAvatarPreview()
	task.spawn(function()
		local _, uid, found = resolveSender(senderBox.Text)
		avatarPreview.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(uid)
		avatarPreview.BackgroundColor3 = found and Color3.fromRGB(35, 110, 65) or Color3.fromRGB(130, 45, 45)
	end)
end
senderBox.FocusLost:Connect(refreshAvatarPreview); refreshAvatarPreview()

local function makeBtn(parent, text, yOffset, bgColor, callback)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -20, 0, 28); btn.Position = UDim2.fromOffset(10, yOffset)
	btn.BackgroundColor3 = bgColor; btn.BorderSizePixel = 0
	btn.Font = Enum.Font.GothamBold; btn.TextSize = 11; btn.TextColor3 = Color3.new(1, 1, 1)
	btn.Text = text; btn.Parent = parent
	local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 7); c.Parent = btn
	btn.Activated:Connect(function()
		local ok, err = pcall(callback)
		if not ok then warn("[FakeWinterSpin]", err) end
	end)
	return btn
end

makeBtn(frame, "Gửi Thư Gift x50 Box (Shop)", 68, Color3.fromRGB(0, 145, 225), function()
	sendFakeGift(50, senderBox.Text, "Chúc mừng bạn trúng x50 Box!")
end)
makeBtn(frame, "Gửi Thư Gift x10 Box (Shop)", 100, Color3.fromRGB(0, 120, 195), function()
	sendFakeGift(10, senderBox.Text, "Tặng bạn x10 Winter Box nè!")
end)
makeBtn(frame, "Mở Hộp Thư Gift Ngay", 132, Color3.fromRGB(70, 95, 140), function()
	GiftClaimWindow:Open()
end)
makeBtn(frame, "Quay Nhanh x1 - Frostbound Dragon", 168, Color3.fromRGB(36, 125, 210), function()
	triggerFakeSpin(1, "dragon")
end)
makeBtn(frame, "Quay Nhanh x3 - Top 3 Mythical", 200, Color3.fromRGB(45, 145, 95), function()
	triggerFakeSpin(3, "top3")
end)
makeBtn(frame, "Quay Nhanh x10 - Full Mythical", 232, Color3.fromRGB(190, 130, 25), function()
	triggerFakeSpin(10, "mythical")
end)
makeBtn(frame, "Quay Nhanh x50 - Full Mythical", 264, Color3.fromRGB(165, 55, 195), function()
	triggerFakeSpin(50, "mythical")
end)

local shopBtn = Instance.new("TextButton")
shopBtn.Size = UDim2.new(1, -20, 0, 28); shopBtn.Position = UDim2.fromOffset(10, 298)
shopBtn.BackgroundColor3 = state.fakeShopEnabled and Color3.fromRGB(34, 150, 80) or Color3.fromRGB(135, 50, 55)
shopBtn.BorderSizePixel = 0; shopBtn.Font = Enum.Font.GothamBold; shopBtn.TextSize = 11
shopBtn.TextColor3 = Color3.new(1, 1, 1)
shopBtn.Text = state.fakeShopEnabled and "Fake Shop Buy/Gift: ON" or "Fake Shop Buy/Gift: OFF"
shopBtn.Parent = frame
local shopCorner = Instance.new("UICorner"); shopCorner.CornerRadius = UDim.new(0, 7); shopCorner.Parent = shopBtn
shopBtn.Activated:Connect(function()
	state.fakeShopEnabled = not state.fakeShopEnabled
	shopBtn.Text = state.fakeShopEnabled and "Fake Shop Buy/Gift: ON" or "Fake Shop Buy/Gift: OFF"
	shopBtn.BackgroundColor3 = state.fakeShopEnabled and Color3.fromRGB(34, 150, 80) or Color3.fromRGB(135, 50, 55)
end)

makeBtn(frame, "Fake Fruit Panel (Cầm/Thả/Ăn/Lưu)", 332, Color3.fromRGB(200, 80, 140), function()
	if state._toggleFruitPanel then state._toggleFruitPanel() end
end)

-- ===== Fruit Panel =====
local fruitPanel = Instance.new("Frame")
fruitPanel.Name = "FruitPanel"
fruitPanel.Size = UDim2.fromOffset(280, 470)
fruitPanel.Position = UDim2.new(0, 280, 0, 110)
fruitPanel.BackgroundColor3 = Color3.fromRGB(16, 20, 32)
fruitPanel.BackgroundTransparency = 0.08
fruitPanel.BorderSizePixel = 0; fruitPanel.Active = true; fruitPanel.Draggable = true
fruitPanel.Parent = screenGui; fruitPanel.Visible = false

local fpc = Instance.new("UICorner"); fpc.CornerRadius = UDim.new(0, 10); fpc.Parent = fruitPanel
local fps = Instance.new("UIStroke"); fps.Thickness = 1.8; fps.Color = Color3.fromRGB(255, 130, 200); fps.Parent = fruitPanel

local fpTitle = Instance.new("TextLabel")
fpTitle.Size = UDim2.new(1, -34, 0, 26); fpTitle.Position = UDim2.fromOffset(10, 4)
fpTitle.BackgroundTransparency = 1; fpTitle.Font = Enum.Font.GothamBold; fpTitle.TextSize = 13
fpTitle.TextXAlignment = Enum.TextXAlignment.Left; fpTitle.TextColor3 = Color3.fromRGB(255, 170, 220)
fpTitle.Text = "Fake Fruit (Cầm / Thả / Ăn / Lưu)"; fpTitle.Parent = fruitPanel

local fpClose = Instance.new("TextButton")
fpClose.Size = UDim2.fromOffset(22, 22); fpClose.Position = UDim2.new(1, -26, 0, 5)
fpClose.BackgroundColor3 = Color3.fromRGB(180, 50, 60); fpClose.BorderSizePixel = 0
fpClose.Font = Enum.Font.GothamBold; fpClose.TextSize = 12; fpClose.TextColor3 = Color3.new(1, 1, 1)
fpClose.Text = "X"; fpClose.Parent = fruitPanel
local fpcc = Instance.new("UICorner"); fpcc.CornerRadius = UDim.new(0, 6); fpcc.Parent = fpClose
fpClose.Activated:Connect(function() fruitPanel.Visible = false end)

local fruitBox = Instance.new("TextBox")
fruitBox.Size = UDim2.new(1, -20, 0, 28); fruitBox.Position = UDim2.fromOffset(10, 38)
fruitBox.BackgroundColor3 = Color3.fromRGB(28, 34, 52); fruitBox.BorderSizePixel = 0
fruitBox.Font = Enum.Font.Gotham; fruitBox.TextSize = 12; fruitBox.TextColor3 = Color3.new(1, 1, 1)
fruitBox.PlaceholderText = "Tên fruit (vd: Dragon, Leopard, Rocket...)"
fruitBox.Text = "Dragon"; fruitBox.ClearTextOnFocus = false; fruitBox.Parent = fruitPanel
local fbc = Instance.new("UICorner"); fbc.CornerRadius = UDim.new(0, 6); fbc.Parent = fruitBox

-- Quick pick fruit names
local QUICK_FRUITS = { "Dragon", "Leopard", "Kitsune", "Dough", "Venom", "Shadow", "Portal", "Buddha", "Rumble", "Quake" }
local quickRow = Instance.new("Frame")
quickRow.Size = UDim2.new(1, -20, 0, 22); quickRow.Position = UDim2.fromOffset(10, 70)
quickRow.BackgroundTransparency = 1; quickRow.Parent = fruitPanel
local qrl = Instance.new("UIListLayout"); qrl.FillDirection = Enum.FillDirection.Horizontal
qrl.Padding = UDim.new(0, 3); qrl.SortOrder = Enum.SortOrder.LayoutOrder; qrl.Parent = quickRow
for _, n in ipairs(QUICK_FRUITS) do
	local qb = Instance.new("TextButton")
	qb.Size = UDim2.fromOffset(50, 22); qb.BackgroundColor3 = Color3.fromRGB(50, 60, 85)
	qb.BorderSizePixel = 0; qb.Font = Enum.Font.Gotham; qb.TextSize = 10
	qb.TextColor3 = Color3.fromRGB(220, 220, 240); qb.Text = n
	qb.Parent = quickRow
	local qc = Instance.new("UICorner"); qc.CornerRadius = UDim.new(0, 5); qc.Parent = qb
	qb.Activated:Connect(function() fruitBox.Text = n end)
end

makeBtn(fruitPanel, "Cầm Fruit (tool vào tay)", 100, Color3.fromRGB(60, 140, 210), function()
	holdFruit(fruitBox.Text)
end)
makeBtn(fruitPanel, "Lưu vào Kho (Backpack)", 132, Color3.fromRGB(50, 160, 90), function()
	storeFruit(fruitBox.Text)
end)
makeBtn(fruitPanel, "Thả Fruit xuống đất", 164, Color3.fromRGB(140, 100, 60), function()
	-- thả fruit đang cầm; nếu không có thì thả fruit nhập trong box
	if state.fakeHeldFruit then
		dropHeldFruit()
	else
		dropFruitFromInventory(fruitBox.Text)
	end
end)
makeBtn(fruitPanel, "ĂN Fruit (thành Devil Fruit)", 196, Color3.fromRGB(190, 60, 60), function()
	eatFruit(fruitBox.Text)
end)
makeBtn(fruitPanel, "Xoá Tất Cả Fruit Visual", 228, Color3.fromRGB(160, 50, 60), function()
	local char = LocalPlayer.Character
	local backpack = LocalPlayer:FindFirstChild("Backpack")
	for name, _ in pairs(state.fakeFruitTools) do destroyFakeFruitTool(name) end
	for part, info in pairs(state.fakeDroppedParts) do
		if info and info.conns then
			for _, c in ipairs(info.conns) do pcall(function() c:Disconnect() end) end
		end
		if info and info.model then pcall(function() info.model:Destroy() end) end
		if part and part.Parent then pcall(function() part:Destroy() end) end
	end
	state.fakeDroppedParts = {}
	state.fakeHeldFruit = nil
	pcall(function()
		Notification.new("<Color=Yellow>Đã xoá toàn bộ fruit visual<Color=/>", 3):Display()
	end)
end)

-- Inventory list
local invHeader = Instance.new("TextLabel")
invHeader.Size = UDim2.new(1, -20, 0, 20); invHeader.Position = UDim2.fromOffset(10, 264)
invHeader.BackgroundTransparency = 1; invHeader.Font = Enum.Font.GothamBold; invHeader.TextSize = 12
invHeader.TextXAlignment = Enum.TextXAlignment.Left; invHeader.TextColor3 = Color3.fromRGB(255, 220, 130)
invHeader.Text = "Fruit đang có:"; invHeader.Parent = fruitPanel

local invList = Instance.new("ScrollingFrame")
invList.Size = UDim2.new(1, -20, 0, 150); invList.Position = UDim2.fromOffset(10, 286)
invList.BackgroundColor3 = Color3.fromRGB(10, 14, 22); invList.BorderSizePixel = 0
invList.ScrollBarThickness = 4; invList.CanvasSize = UDim2.new(0, 0, 0, 0)
invList.AutomaticCanvasSize = Enum.AutomaticSize.Y; invList.Parent = fruitPanel
local ilc = Instance.new("UICorner"); ilc.CornerRadius = UDim.new(0, 6); ilc.Parent = invList

local invLayout = Instance.new("UIListLayout")
invLayout.Padding = UDim.new(0, 3); invLayout.SortOrder = Enum.SortOrder.LayoutOrder
invLayout.Parent = invList

local function refreshFruitList()
	for _, ch in ipairs(invList:GetChildren()) do
		if ch:IsA("TextLabel") or ch:IsA("TextButton") or ch:IsA("Frame") then
			ch:Destroy()
		end
	end
	local hasAny = false

	-- Fake fruit tools
	for fruitName, tool in pairs(state.fakeFruitTools) do
		if tool and tool.Parent then
			hasAny = true
			local st = tool:GetAttribute("FakeFruitState") or "?"
			local row = Instance.new("Frame")
			row.Size = UDim2.new(1, -6, 0, 26)
			row.BackgroundColor3 = (st == "held") and Color3.fromRGB(50, 130, 80) or Color3.fromRGB(40, 60, 90)
			row.BorderSizePixel = 0; row.Parent = invList
			local rc = Instance.new("UICorner"); rc.CornerRadius = UDim.new(0, 5); rc.Parent = row

			-- Icon
			local img, offset, size = getFruitSprite(fruitName)
			if img then
				local icon = Instance.new("ImageLabel")
				icon.Size = UDim2.fromOffset(22, 22); icon.Position = UDim2.fromOffset(3, 2)
				icon.BackgroundTransparency = 1; icon.Image = img
				if offset then icon.ImageRectOffset = offset end
				if size then icon.ImageRectSize = size end
				icon.ScaleType = Enum.ScaleType.Fit; icon.Parent = row
			end

			local lbl = Instance.new("TextLabel")
			lbl.Size = UDim2.new(1, -30, 1, 0); lbl.Position = UDim2.fromOffset(28, 0)
			lbl.BackgroundTransparency = 1; lbl.Font = Enum.Font.Gotham; lbl.TextSize = 11
			lbl.TextColor3 = Color3.new(1, 1, 1); lbl.TextXAlignment = Enum.TextXAlignment.Left
			lbl.Text = ("%s  [%s]"):format(fruitName, st); lbl.Parent = row

			row.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 then
					fruitBox.Text = fruitName
				end
			end)
		end
	end

	-- Devil Fruit đang equip (Data.DevilFruit)
	local df = nil
	pcall(function()
		local dataFolder = LocalPlayer:FindFirstChild("Data")
		df = dataFolder and dataFolder:FindFirstChild("DevilFruit")
	end)
	if df and df:IsA("StringValue") and df.Value and df.Value ~= "" then
		hasAny = true
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, -6, 0, 26)
		row.BackgroundColor3 = Color3.fromRGB(90, 40, 140)
		row.BorderSizePixel = 0; row.Parent = invList
		local rc = Instance.new("UICorner"); rc.CornerRadius = UDim.new(0, 5); rc.Parent = row

		local img, offset, size = getFruitSprite(df.Value)
		if img then
			local icon = Instance.new("ImageLabel")
			icon.Size = UDim2.fromOffset(22, 22); icon.Position = UDim2.fromOffset(3, 2)
			icon.BackgroundTransparency = 1; icon.Image = img
			if offset then icon.ImageRectOffset = offset end
			if size then icon.ImageRectSize = size end
			icon.ScaleType = Enum.ScaleType.Fit; icon.Parent = row
		end

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(1, -30, 1, 0); lbl.Position = UDim2.fromOffset(28, 0)
		lbl.BackgroundTransparency = 1; lbl.Font = Enum.Font.GothamBold; lbl.TextSize = 11
		lbl.TextColor3 = Color3.fromRGB(220, 180, 255); lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Text = ("%s  [ĐÃ ĂN — Devil Fruit]"):format(df.Value); lbl.Parent = row
	end

	if not hasAny then
		local empty = Instance.new("TextLabel")
		empty.Size = UDim2.new(1, -6, 0, 24); empty.BackgroundTransparency = 1
		empty.Font = Enum.Font.Gotham; empty.TextSize = 11
		empty.TextColor3 = Color3.fromRGB(150, 150, 160)
		empty.Text = "  (trống — nhập tên fruit rồi bấm Cầm/Lưu)"; empty.Parent = invList
	end
end

state._refreshFruitList = refreshFruitList
refreshFruitList()

local refreshBtn = Instance.new("TextButton")
refreshBtn.Size = UDim2.new(1, -20, 0, 26); refreshBtn.Position = UDim2.new(0, 10, 1, -32)
refreshBtn.BackgroundColor3 = Color3.fromRGB(60, 100, 140); refreshBtn.BorderSizePixel = 0
refreshBtn.Font = Enum.Font.GothamBold; refreshBtn.TextSize = 11; refreshBtn.TextColor3 = Color3.new(1, 1, 1)
refreshBtn.Text = "Làm mới"; refreshBtn.Parent = fruitPanel
local rbc = Instance.new("UICorner"); rbc.CornerRadius = UDim.new(0, 6); rbc.Parent = refreshBtn
refreshBtn.Activated:Connect(refreshFruitList)

-- auto-refresh
task.spawn(function()
	while fruitPanel.Parent do
		task.wait(1.5)
		if fruitPanel.Visible then pcall(refreshFruitList) end
	end
end)

state._toggleFruitPanel = function()
	fruitPanel.Visible = not fruitPanel.Visible
	if fruitPanel.Visible then pcall(refreshFruitList) end
end

-- ============================================================
-- HOTKEY + SYNC LOOP + CLEANUP
-- ============================================================
local connections = {}
table.insert(connections, UserInputService.InputBegan:Connect(function(input, gp)
	if not gp and input.KeyCode == Enum.KeyCode.F7 then
		screenGui.Enabled = not screenGui.Enabled
	end
end))

local syncRunning = true
task.spawn(function()
	while syncRunning do
		local queue = readSyncQueue()
		local myId = LocalPlayer.UserId
		local myName = string.lower(LocalPlayer.Name)
		for _, entry in ipairs(queue) do
			if type(entry) == "table" and not seenSyncIds[entry.uid] then
				local matchId = (tonumber(entry.receiverUserId) == myId)
				local matchName = (type(entry.receiverName) == "string" and entry.receiverName ~= "" and string.lower(entry.receiverName) == myName)
				if matchId or matchName then
					pcall(deliverIncomingSyncGift, entry)
				end
			end
		end
		task.wait(0.8)
	end
end)

local function cleanup()
	syncRunning = false
	for _, conn in ipairs(connections) do pcall(function() conn:Disconnect() end) end
	table.clear(connections)
	for name, _ in pairs(state.fakeFruitTools) do
		pcall(destroyFakeFruitTool, name)
	end
	for part, info in pairs(state.fakeDroppedParts) do
		if info and info.conns then
			for _, c in ipairs(info.conns) do pcall(function() c:Disconnect() end) end
		end
		if info and info.model then pcall(function() info.model:Destroy() end) end
		if part and part.Parent then pcall(function() part:Destroy() end) end
	end
	state.fakeDroppedParts = {}
	if fruitPanel then pcall(function() fruitPanel:Destroy() end) end
	if screenGui then pcall(function() screenGui:Destroy() end) end
end

closeBtn.Activated:Connect(function()
	screenGui.Enabled = false
end)

getgenv()._FakeWinterSpinStop = cleanup
print("[FakeWinterSpin] Ready! F7 toggle UI. Fruit Panel: Cầm/Thả/Ăn/Lưu.")
