local ADDON_NAME, ns = ...

ns.BUTTON_NAME = "MaxDpsAutoButton"

-- 最后一条合规路子：属性 handler 监听普通自定义属性 md-spell，在安全环境里翻译成 type/spell。
-- snippet 参数是 (self, name, value)。
local SNIPPET = [[
local id = tonumber(tostring(value))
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

	-- 先试直写（脱战时必定生效），再写自定义属性交给 snippet 翻译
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
	button:SetAttribute("md-spell", spell and tostring(spell) or "0")
	ns.Record(spell)
	if ns.OnSync then
		ns.OnSync(spell)
	end
end
-- 留最近 24 条状态变化，事后能从 SavedVariables 直接看战斗中到底有没有接上
local function Stamp(text)
	if not db then
		return
	end
	local trace = db.trace or {}
	db.trace = trace
	trace[#trace + 1] = ("%s %s | type=%s spell=%s md=%s 战斗=%s")
		:format(date("%H:%M:%S"), text, tostring(button and button:GetAttribute("type")),
			tostring(button and button:GetAttribute("spell")),
			tostring(button and button:GetAttribute("md-spell")), tostring(InCombatLockdown()))
	while #trace > 24 do
		table.remove(trace, 1)
	end
end

function ns.Record(spell)
	if not db then
		return
	end
	Stamp("推入 " .. tostring(spell or 0))
	-- 同一帧回读可能拿不到最终值，隔 0.5s 再看一次
	C_Timer.After(0.5, function() Stamp("复核") end)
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
	button = CreateFrame("Button", ns.BUTTON_NAME, UIParent,
		"SecureActionButtonTemplate,SecureHandlerAttributeTemplate")
	button:SetSize(44, 44)
	button:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)
	ns.strata = SetStrata(button, "MEDIUM", Enum and Enum.FrameStrata and Enum.FrameStrata.Medium)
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

	-- 安全帧永远不吃鼠标：定位由下面的 proxy 负责，这里只负责施法

	-- 绑定发来的 click 会走到这里，能证明按键是否真的落到按钮上
	button:SetScript("OnClick", function()
		Stamp("收到按键")
	end)

	button:SetAttribute("type", nil)
	button:SetAttribute("spell", nil)
	button:SetAttribute("_onattribute-md-spell", SNIPPET)
	button:SetAttribute("md-spell", "0")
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
	ns.proxyStrata = SetStrata(proxy, "OVERLAY", Enum and Enum.FrameStrata and Enum.FrameStrata.Overlay,
		"DIALOG", "HIGH")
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
	-- 合法：战斗中也能把按钮拆空，按下去放不出技能
	pushed = nil
	button:SetAttribute("type", nil)
	button:SetAttribute("spell", nil)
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
	elseif cmd == "debug" then
		ns.Debug()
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

-- 报告同时进聊天和 db.debug：db 是账号级 SavedVariables，/reload 落盘后能离线读
local function FrameInfo(f)
	if not f then
		return "nil"
	end
	local l, b, w, h = f:GetRect()
	return ("shown=%s mouse=%s movable=%s strata=%s level=%s rect=%s,%s %sx%s")
		:format(tostring(f:IsShown()), tostring(f:IsMouseEnabled()), tostring(f:IsMovable()),
			tostring(f:GetFrameStrata()), tostring(f:GetFrameLevel()),
			tostring(l), tostring(b), tostring(w), tostring(h))
end

-- 无限服没有 GetMouseFocus，11.0 起是 GetMouseFoci 返回列表（QuestieCompat 同做法）
local function FocusNameRaw()
	local f
	if GetMouseFoci then
		f = GetMouseFoci()[1]
	elseif GetMouseFocus then
		f = GetMouseFocus()
	end
	if not f then
		return "无（鼠标不在任何帧上）"
	end
	local name = (f.GetName and f:GetName()) or ""
	if name == "" and f.GetDebugRegion then
		name = f:GetDebugRegion() or ""
	end
	if name == "" then
		name = "未命名"
	end
	return name .. "@" .. tostring(f:GetFrameStrata())
end

local function FocusName()
	local ok, text = pcall(FocusNameRaw)
	if ok then
		return text
	end
	return "取焦点失败：" .. tostring(text)
end


-- 逐个精确调用把手初始化里用到的方法，把原始错误文本带回来
local function Probe()
	local out = {}
	local probe = CreateFrame("Button", nil, UIParent)
	local function Try(label, fn)
		local ok, err = pcall(fn)
		if ok then
			out[#out + 1] = label .. "=ok"
		else
			out[#out + 1] = label .. "=" .. tostring(err):gsub("^.*Core.lua:%d+: ", "")
		end
	end
	Try("SetSize", function() probe:SetSize(46, 46) end)
	Try("SetFrameStrata", function() probe:SetFrameStrata("OVERLAY") end)
	Try("SetClampedToScreen", function() probe:SetClampedToScreen(true) end)
	Try("EnableMouse", function() probe:EnableMouse(true) end)
	Try("SetMovable", function() probe:SetMovable(true) end)
	Try("RegisterForDrag", function() probe:RegisterForDrag("LeftButton") end)
	Try("SetPoint", function() probe:SetPoint("CENTER", button or UIParent, "CENTER", 0, 0) end)
	Try("CreateTexture", function() probe:CreateTexture(nil, "BACKGROUND") end)
	Try("CreateFontString", function() probe:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall") end)
	Try("GetRect", function() probe:GetRect() end)
	probe:Hide()
	return table.concat(out, " | ")
end

-- 现场把把手拆掉重建，再读回状态：能建好就说明只是当初没建，建不好错误文本会说话
local function Rebuild()
	proxy = nil
	CreateProxy()
	ShowProxy(true)
	return FrameInfo(proxy)
end

function ns.Debug()
	local report = {}
	local function Log(fmt, ...)
		local line = fmt:format(...)
		report[#report + 1] = line
		Say(line)
	end
	db.debug = report
	Log("按钮 %s", FrameInfo(button))
	Log("把手 %s", FrameInfo(proxy))
	Log("db 位置 %s, %s | 启用 %s | 战斗 %s", tostring(db.x), tostring(db.y),
		tostring(db.enabled), tostring(InCombatLockdown()))
	Log("属性 type=%s spell=%s", tostring(button and button:GetAttribute("type")),
		tostring(button and button:GetAttribute("spell")))
	Log("按键 %s | 覆盖绑定 %s | MaxDps.Spell %s(%s) | KeyDown CVar %s",
		tostring(db.key), tostring(db.key and GetOverrideBindingAction and GetOverrideBindingAction(db.key, true)),
		tostring(MaxDps and MaxDps.Spell), type(MaxDps and MaxDps.Spell),
		tostring(GetCVar and GetCVar("ActionButtonUseKeyDown")))
	Log("探测 %s", Probe())
	Log("重建后 %s", select(2, pcall(Rebuild)) or "重建抛错")
	if not proxy then
		Log("把手没建出来：插件多半停用了，/mdauto on 之后再 debug")
		return
	end
	Log("接下来 4 秒把鼠标压在方块上别动")
	local n = 0
	local timer
	timer = C_Timer.NewTicker(0.5, function()
		n = n + 1
		Log("%d 落在 %s | 把手 IsMouseOver=%s", n, FocusName(),
			tostring(proxy.IsMouseOver and proxy:IsMouseOver()))
		if n >= 8 then
			timer:Cancel()
		end
	end)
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
		Stamp("进入战斗")
		-- 战斗中挪不动安全帧，把手直接收起来
		if proxy then
			proxy:Hide()
		end
	elseif event == "PLAYER_REGEN_ENABLED" then
		Stamp("脱离战斗")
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
