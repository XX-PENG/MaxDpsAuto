local ADDON_NAME = ...

local BUTTON_NAME = "MaxDpsAutoButton"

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

local defaults = {
	enabled = true,
	key = nil,
	interval = 0.05,
	x = 0,
	y = -170,
}

local db
local button
local ticker
local pushed

local function Say(text)
	print("|cff8ee5ffMaxDpsAuto|r: " .. text)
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

local function CreateButton()
	button = CreateFrame("Button", BUTTON_NAME, UIParent, "SecureActionButtonTemplate")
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

	button:SetAttribute("_onstate-md", SNIPPET)
	button:SetAttribute("state-md", "0")
end

local function Sync()
	local spell = MaxDps and MaxDps.Spell
	if type(spell) ~= "number" or spell <= 0 then
		spell = nil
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
end

local function Bind()
	ClearOverrideBindings(button)
	SetOverrideBindingClick(button, true, db.key, BUTTON_NAME, "LeftButton")
end

local function Enable()
	if not button then
		if InCombatLockdown() then
			Say("安全按钮只能脱战创建，脱战后再 /mdauto on")
			return
		end
		CreateButton()
	end

	button:Show()
	pushed = false
	Sync()

	if db.key then
		if not InCombatLockdown() then
			Bind()
		end
	else
		Say("脱战时用 /mdauto bind <按键> 指定一个键")
	end

	if not ticker then
		ticker = C_Timer.NewTicker(db.interval, Sync)
	end
	db.enabled = true
end

local function Disable()
	db.enabled = false

	if ticker then
		ticker:Cancel()
		ticker = nil
	end
	if not button then
		return
	end

	pushed = nil
	button:SetAttribute("state-md", "0")
	button:Hide()

	if InCombatLockdown() then
		Say("按键要脱战才解得掉，按钮已失效，按下去不会放技能")
	else
		ClearOverrideBindings(button)
	end
end

local function Status()
	Say(("%s | 按键 %s | 轮询 %ss"):format(db.enabled and "运行中" or "已停用",
		db.key or "未设置", tostring(db.interval)))

	if not MaxDps then
		Say("没找到 MaxDps")
		return
	end

	local spell = MaxDps.Spell
	if type(spell) == "number" and spell > 0 then
		Say(("当前推荐 %s (%d)"):format(tostring(SpellName(spell)), spell))
	else
		Say("当前没有推荐，进战斗打几下再看")
	end
end

local function Handle(message)
	local cmd, arg = strsplit(" ", strtrim(message or ""))

	if cmd == "on" then
		Enable()
	elseif cmd == "off" then
		Disable()
	elseif cmd == "bind" then
		db.key = (arg and arg ~= "") and arg:upper() or nil
		if not db.key then
			if button and not InCombatLockdown() then
				ClearOverrideBindings(button)
			end
			Say("按键已清除")
		elseif db.enabled then
			if InCombatLockdown() then
				Say("战斗锁定中，按键已记住，脱战生效")
			else
				Bind()
				Say("已绑定 " .. db.key)
			end
		else
			Say("按键已记住，/mdauto on 后生效")
		end
	elseif cmd == "interval" then
		local value = tonumber(arg)
		if not value or value < 0.01 or value > 1 then
			Say("范围 0.01 - 1，例如 /mdauto interval 0.05")
			return
		end
		db.interval = value
		if ticker then
			ticker:Cancel()
			ticker = nil
		end
		if db.enabled then
			ticker = C_Timer.NewTicker(db.interval, Sync)
		end
		Say("轮询间隔 " .. value .. "s")
	elseif cmd == "point" then
		local x, y = strsplit(" ", arg or "")
		x, y = tonumber(x), tonumber(y)
		if not x or not y or not button then
			Say("用法 /mdauto point <x> <y>，按钮需已创建")
			return
		end
		db.x, db.y = x, y
		button:ClearAllPoints()
		button:SetPoint("CENTER", UIParent, "CENTER", x, y)
		Say(("按钮位置 %d, %d"):format(x, y))
	else
		Status()
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
		MaxDpsAutoDB = MaxDpsAutoDB or {}
		db = MaxDpsAutoDB
		for key, value in pairs(defaults) do
			if db[key] == nil then
				db[key] = value
			end
		end
	elseif db and db.enabled and event ~= "ADDON_LOADED" then
		Enable()
	end
end)

SLASH_MAXDPSAUTO1 = "/mdauto"
SLASH_MAXDPSAUTO2 = "/mda"
SlashCmdList.MAXDPSAUTO = Handle
