local ADDON_NAME, ns = ...

ns.BUTTON_NAME = "MaxDpsAutoButton"

-- 未绑键就是默认状态，nil 在表里不存在、pairs 带不出来，所以 key 由 Reset 单独清
ns.defaults = {
	enabled = true,
	interval = 0.05,
	x = 0,
	y = -170,
	minimap = true,
	angle = 200,
}

local db
local button
local proxy
local ticker
local pushed
local pending = {}

-- 这个客户端不接受 "OVERLAY"（报 bad argument #1），逐个候选试到能用为止
local function SetStrata(f, ...)
	for i = 1, select("#", ...) do
		local strata = select(i, ...)
		if strata and pcall(f.SetFrameStrata, f, strata) then
			return strata
		end
	end
	return nil
end
ns.SetStrata = SetStrata

local function Say(text)
	print("|cff8ee5ffMaxDpsAuto|r: " .. text)
end
ns.Say = Say

-- 界面滑杆每动一下都会调 setter，确认信息只留给斜杠命令；战斗挂起的提示不静音
local function Tell(quiet, text)
	if not quiet then
		Say(text)
	end
end

local function SpellName(id)
	if C_Spell and C_Spell.GetSpellName then
		return C_Spell.GetSpellName(id)
	end
	return (GetSpellInfo(id))
end

local function SpellTexture(id)
	if C_Spell and C_Spell.GetSpellTexture then
		return C_Spell.GetSpellTexture(id)
	end
	return GetSpellTexture(id)
end

ns.SpellName = SpellName
ns.SpellTexture = SpellTexture

function ns.Spell()
	local spell = MaxDps and MaxDps.Spell
	if type(spell) ~= "number" or spell <= 0 then
		return nil
	end
	return spell
end

-- MaxDps 自己按 db.global.interval 刷新推荐，轮询比它更快只是空转
function ns.MaxDpsInterval()
	local global = MaxDps and MaxDps.db and MaxDps.db.global
	return global and global.interval
end

-- 安全帧上的 Show/Hide/SetPoint/EnableMouse 和按键绑定都受战斗锁定保护：
-- 脱战立刻做，战斗中按名字挂起，等 PLAYER_REGEN_ENABLED 统一补做（后写的覆盖先写的）。
local function Defer(name, fn)
	if InCombatLockdown() then
		pending[name] = fn
		return false
	end
	fn()
	return true
end
local function Flush()
	local queue = pending
	pending = {}
	for _, fn in pairs(queue) do
		fn()
	end
end

local function Sync()
	if not button then
		return
	end
	local spell = ns.Spell()
	if spell == pushed then
		return
	end
	pushed = spell

	if spell then
		button:SetAttribute("type", "spell")
		button:SetAttribute("spell", spell)
		button.icon:SetTexture(SpellTexture(spell))
		button.icon:Show()
	else
		button:SetAttribute("type", nil)
		button:SetAttribute("spell", nil)
		button.icon:Hide()
	end

	if ns.OnSync then
		ns.OnSync(spell)
	end
end

local function Bind()
	if not button then
		return
	end
	ClearOverrideBindings(button)
	if db.key then
		SetOverrideBindingClick(button, true, db.key, ns.BUTTON_NAME, "LeftButton")
	end
end

local function CreateButton()
	button = CreateFrame("Button", ns.BUTTON_NAME, UIParent, "SecureActionButtonTemplate")
	button:SetSize(44, 44)
	button:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)
	SetStrata(button, "MEDIUM", Enum and Enum.FrameStrata and Enum.FrameStrata.Medium)
	button:SetClampedToScreen(true)
	-- 不注册点击，绑定发过来的 click 不会走安全施法逻辑，按下去什么都不发生
	button:RegisterForClicks("AnyUp", "AnyDown")
	-- 施法靠按键绑定，鼠标不需要落在它上面；拖动由下面的把手帧负责
	button:EnableMouse(false)

	button.bg = button:CreateTexture(nil, "BACKGROUND")
	button.bg:SetColorTexture(0, 0, 0, 0.55)
	button.bg:SetAllPoints()

	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetPoint("TOPLEFT", 3, -3)
	button.icon:SetPoint("BOTTOMRIGHT", -3, 3)
	button.icon:Hide()

	button:SetAttribute("type", nil)
	button:SetAttribute("spell", nil)
end

local function Place()
	if button then
		button:ClearAllPoints()
		button:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)
	end
	if proxy and button then
		proxy:ClearAllPoints()
		proxy:SetPoint("CENTER", button, "CENTER", 0, 0)
	end
end

-- 覆盖在安全按钮上的普通帧，拖动只发生在它身上：安全帧从头到尾 EnableMouse(false)，
-- 既不会被误点施法，也避开 secure frame 拖动在战斗锁定下的各种坑。
local function Marked(on)
	if proxy then
		local a = on and 0.9 or 0
		proxy.top:SetAlpha(a)
		proxy.bottom:SetAlpha(a)
		proxy.left:SetAlpha(a)
		proxy.right:SetAlpha(a)
		proxy.hint:SetAlpha(a)
	end
end

-- 用几何中心反推偏移：StartMoving 之后 GetPoint 的偏移在不同客户端刷新得不一致
local function OffsetFromCenter(f)
	local cx, cy = f:GetCenter()
	local px, py = UIParent:GetCenter()
	if not (cx and px) then
		return nil
	end
	local scale = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
	return (cx - px) / scale, (cy - py) / scale
end

local function CreateProxy()
	proxy = CreateFrame("Button", "MaxDpsAutoProxy", UIParent)
	proxy:SetSize(46, 46)
	SetStrata(proxy, "OVERLAY", Enum and Enum.FrameStrata and Enum.FrameStrata.Overlay, "DIALOG", "HIGH")
	proxy:SetFrameLevel((button and button:GetFrameLevel() or 1) + 1)
	proxy:SetClampedToScreen(true)
	-- Lua 建的 Button 默认不吃鼠标，不显式开就既没有悬停也拖不动
	proxy:EnableMouse(true)
	proxy:SetMovable(true)
	proxy:RegisterForDrag("LeftButton")
	proxy:SetScript("OnDragStart", function(self)
		if InCombatLockdown() then
			return
		end
		Marked(true)
		self:StartMoving()
	end)
	proxy:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local x, y = OffsetFromCenter(self)
		if x then
			db.x, db.y = x, y
			Place()
		end
		Marked(false)
	end)
	proxy:SetScript("OnEnter", function() Marked(true) end)
	proxy:SetScript("OnLeave", function() Marked(false) end)

	local edge = proxy:CreateTexture(nil, "BACKGROUND")
	edge:SetColorTexture(1, 0.78, 0, 0.9)
	edge:SetPoint("TOPLEFT", 0, 0)
	edge:SetPoint("BOTTOMRIGHT", 0, -3)
	proxy.top = edge
	edge = proxy:CreateTexture(nil, "BACKGROUND")
	edge:SetColorTexture(1, 0.78, 0, 0.9)
	edge:SetPoint("BOTTOMLEFT", 0, 0)
	edge:SetPoint("BOTTOMRIGHT", 0, 3)
	proxy.bottom = edge
	edge = proxy:CreateTexture(nil, "BACKGROUND")
	edge:SetColorTexture(1, 0.78, 0, 0.9)
	edge:SetPoint("TOPLEFT", 0, 0)
	edge:SetPoint("BOTTOMLEFT", 3, 0)
	proxy.left = edge
	edge = proxy:CreateTexture(nil, "BACKGROUND")
	edge:SetColorTexture(1, 0.78, 0, 0.9)
	edge:SetPoint("TOPRIGHT", 0, 0)
	edge:SetPoint("BOTTOMRIGHT", -3, 0)
	proxy.right = edge

	local hint = proxy:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	hint:SetPoint("BOTTOM", proxy, "TOP", 0, 4)
	hint:SetText("拖动我")
	proxy.hint = hint
	Marked(false)
	proxy:Hide()
end

local function ShowProxy(on)
	if not proxy then
		CreateProxy()
	end
	if on then
		Place()
		proxy:Show()
	else
		proxy:Hide()
	end
end

local function StartTicker()
	if not ticker then
		ticker = C_Timer.NewTicker(db.interval, Sync)
	end
end

local function StopTicker()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
end

local function Arm()
	if not button then
		CreateButton()
	end
	button:Show()
	ShowProxy(not InCombatLockdown())
	pushed = false
	Bind()
	Sync()
end

local function Disarm()
	if not button then
		return
	end
	pushed = nil
	button:SetAttribute("type", nil)
	button:SetAttribute("spell", nil)
	button:Hide()
	if proxy then
		proxy:Hide()
	end
	ClearOverrideBindings(button)
end

function ns.Enable(quiet)
	db.enabled = true
	StartTicker()
	if not db.key then
		Tell(quiet, "脱战时用 /mdauto bind <按键> 指定一个键")
	end
	if not Defer("frame", Arm) then
		Say("战斗锁定中，安全按钮只能脱战创建，脱战自动接上")
	end
end

function ns.Disable(quiet)
	db.enabled = false
	StopTicker()
	if not button then
		return
	end
	pushed = nil
	if InCombatLockdown() then
		-- 战斗中属性写不进去也解不了绑定，这期间按下去照旧放技能
		Say("战斗锁定中，按钮要脱战才拆得掉，这期间按下去仍会施法")
	end
	Defer("frame", Disarm)
	Tell(quiet, "已停用")
end

function ns.Toggle(quiet)
	if db.enabled then
		ns.Disable(quiet)
	else
		ns.Enable(quiet)
	end
end

function ns.SetKey(key, quiet)
	key = (key and key ~= "") and key:upper() or nil
	db.key = key

	if not db.enabled then
		Tell(quiet, key and "按键已记住，/mdauto on 后生效" or "按键已清除")
		return true
	end
	if not Defer("bind", Bind) then
		Say("战斗锁定中，按键已记住，脱战生效")
	else
		Tell(quiet, key and ("已绑定 " .. key) or "按键已清除")
	end
	return true
end

function ns.SetInterval(value, quiet)
	value = tonumber(value)
	if not value or value < 0.01 or value > 1 then
		return false
	end
	db.interval = value
	StopTicker()
	if db.enabled then
		StartTicker()
	end
	Tell(quiet, "轮询间隔 " .. value .. "s")
	return true
end

function ns.SetPosition(x, y, quiet)
	x, y = tonumber(x), tonumber(y)
	if not x or not y then
		return false
	end
	db.x, db.y = x, y
	if not button then
		Tell(quiet, ("位置已记住 %d, %d"):format(x, y))
		return true
	end
	if not Defer("point", Place) then
		Say("战斗锁定中，位置已记住，脱战生效")
	end
	Tell(quiet, ("按钮位置 %d, %d"):format(db.x, db.y))
	return true
end

function ns.Reset(quiet)
	for key in pairs(ns.defaults) do
		db[key] = ns.defaults[key]
	end
	db.key = nil
	StopTicker()
	if button and not InCombatLockdown() then
		ClearOverrideBindings(button)
	end
	if db.enabled then
		ns.Enable(quiet)
	else
		ns.Disable(quiet)
	end
	Tell(quiet, "已恢复默认设置")
end

local function Handle(message)
	local cmd, arg = strsplit(" ", strtrim(message or ""))
	cmd = cmd:lower()

	if cmd == "on" then
		ns.Enable()
	elseif cmd == "off" then
		ns.Disable()
	elseif cmd == "toggle" then
		ns.Toggle()
	elseif cmd == "bind" then
		ns.SetKey(arg)
	elseif cmd == "interval" then
		if not ns.SetInterval(arg) then
			Say("范围 0.01 - 1，例如 /mdauto interval 0.05")
		end
	elseif cmd == "point" then
		local x, y = strsplit(" ", arg or "")
		if not ns.SetPosition(x, y) then
			Say("用法 /mdauto point <x> <y>")
		end
	elseif cmd == "config" or cmd == "options" or cmd == "ui" then
		if ns.ToggleUI then
			ns.ToggleUI()
		else
			Say("设置界面没加载：没找到 MaxDps 自带的 StdUi")
		end
	elseif cmd == "reset" then
		ns.Reset()
	else
		ns.Status()
	end
end

function ns.Status()
	Say(("%s | 按键 %s | 轮询 %ss"):format(db.enabled and "运行中" or "已停用",
		db.key or "未设置", tostring(db.interval)))

	if not MaxDps then
		Say("没找到 MaxDps")
		return
	end

	local spell = ns.Spell()
	if spell then
		Say(("当前推荐 %s (%d)"):format(tostring(SpellName(spell)), spell))
	else
		Say("当前没有推荐，进战斗打几下再看")
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 ~= ADDON_NAME then
			return
		end
		MaxDpsAutoDB = MaxDpsAutoDB or {}
		db = MaxDpsAutoDB
		ns.db = db
		for key, value in pairs(ns.defaults) do
			if db[key] == nil then
				db[key] = value
			end
		end
	elseif not db then
		return
	elseif event == "PLAYER_REGEN_DISABLED" then
		-- 战斗中挪不动安全帧，把手直接收起来
		if proxy then
			proxy:Hide()
		end
	elseif event == "PLAYER_REGEN_ENABLED" then
		Flush()
		if db.enabled then
			ns.Enable(true)
		end
	elseif event == "PLAYER_ENTERING_WORLD" and db.enabled then
		ns.Enable(true)
	end
end)

SLASH_MAXDPSAUTO1 = "/mdauto"
SLASH_MAXDPSAUTO2 = "/mda"
SlashCmdList.MAXDPSAUTO = Handle
