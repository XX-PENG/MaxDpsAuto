local ADDON_NAME, ns = ...

ns.BUTTON_NAME = "MaxDpsAutoButton"

-- state-md is the only attribute this addon may rewrite while combat lockdown holds;
-- the snippet runs in the secure environment and owns type/spell.
local SNIPPET = [[
local id = tonumber(tostring(newvalue))
if id and id > 0 then
	self:SetAttribute("type", "spell")
	self:SetAttribute("spell", id)
else
	self:SetAttribute("type", nil)
	self:SetAttribute("spell", nil)
end
]]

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
local ticker
local pushed
local unlocked
local pending = {}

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
	-- 解锁定位时不推技能：按钮上多点一下就会误施法，清空图标正好表示"在调位置"
	local spell
	if not unlocked then
		spell = ns.Spell()
	end
	if spell == pushed then
		return
	end
	pushed = spell

	button:SetAttribute("state-md", spell and tostring(spell) or "0")
	if spell then
		button.icon:SetTexture(SpellTexture(spell))
		button.icon:Show()
	else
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
	button:SetFrameStrata("MEDIUM")
	button:SetClampedToScreen(true)
	button:EnableMouse(false)

	button.bg = button:CreateTexture(nil, "BACKGROUND")
	button.bg:SetColorTexture(0, 0, 0, 0.55)
	button.bg:SetAllPoints()

	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetPoint("TOPLEFT", 3, -3)
	button.icon:SetPoint("BOTTOMRIGHT", -3, 3)
	button.icon:Hide()

	-- 注册一次就够，鼠标开关才是解锁与否的实际闸门
	button:RegisterForDrag("LeftButton")
	button:SetScript("OnDragStart", function(self)
		if unlocked then
			self:StartMoving()
		end
	end)
	button:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local _, _, _, x, y = self:GetPoint()
		if not x then
			return
		end
		db.x, db.y = x, y
		self:ClearAllPoints()
		self:SetPoint("CENTER", UIParent, "CENTER", x, y)
		end)

	button:SetAttribute("_onstate-md", SNIPPET)
	button:SetAttribute("state-md", "0")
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
	if unlocked then
		button:EnableMouse(true)
		button:SetMovable(true)
	end
	button:Show()
	pushed = false
	Bind()
	Sync()
end

local function Disarm()
	if not button then
		return
	end
	pushed = nil
	button:Hide()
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
	-- 合法：战斗中也能把按钮拆空，按下去放不出技能
	pushed = nil
	button:SetAttribute("state-md", "0")
	if InCombatLockdown() then
		Say("按键要脱战才解得掉，按钮已失效，按下去不会放技能")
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
	if not Defer("point", function()
			button:ClearAllPoints()
			button:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)
		end) then
		Say("战斗锁定中，位置已记住，脱战生效")
	end
	Tell(quiet, ("按钮位置 %d, %d"):format(db.x, db.y))
	return true
end

-- 解锁 = 让安全按钮可拖，同时停掉推技能；锁回去才恢复施法。战斗中一律拒绝。
function ns.SetUnlocked(flag, quiet)
	if InCombatLockdown() then
		Say("战斗锁定中，位置要脱战才解得开")
		return false
	end
	unlocked = not not flag
	if unlocked and not button then
		CreateButton()
	end
	if button then
		button:EnableMouse(unlocked)
		button:SetMovable(unlocked)
		button.bg:SetColorTexture(unlocked and 0.62 or 0, unlocked and 0.5 or 0, 0, 0.55)
		if unlocked then
			button:Show()
		elseif not db.enabled then
			button:Hide()
		end
		pushed = false
		Sync()
	end
	Tell(quiet, unlocked and "按钮已解锁，直接在屏幕上拖，调好锁回来" or "按钮已锁定")
	return true
end

function ns.IsUnlocked()
	return unlocked
end

function ns.Reset(quiet)
	for key in pairs(ns.defaults) do
		db[key] = ns.defaults[key]
	end
	db.key = nil
	unlocked = false
	StopTicker()
	if button and not InCombatLockdown() then
		button:EnableMouse(false)
		button:SetMovable(false)
		button.bg:SetColorTexture(0, 0, 0, 0.55)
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
		-- 战斗中绝不留一个可点击、可拖动的安全按钮
		if unlocked then
			ns.SetUnlocked(false)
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
