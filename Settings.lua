local ADDON_NAME, ns = ...

-- 控件用 MaxDps 自带的 StdUi（## Dependencies: MaxDps 保证它先加载完）
local StdUi = LibStub and LibStub("StdUi", true)
if not StdUi then
	return
end

local IDLE_ICON = "Interface\\ICONS\\INV_Misc_PocketWatch_02"
local MODIFIERS = { LCTRL = "CTRL", RCTRL = "CTRL", LALT = "ALT", RALT = "ALT", LSHIFT = "SHIFT", RSHIFT = "SHIFT" }
local MOD_ORDER = { "CTRL", "ALT", "SHIFT" }

local win
local w
local mini
local capture
local held
local treeStatus
local syncing

local Refresh -- 定义在下面，捕获回调要先看到它

------------------------------------------------------------------------ 文案

local function Fields(plain)
	local db = ns.db
	local on = db.enabled and "运行中" or "已停用"
	local key = db.key or "未设置"
	if not plain then
		on = db.enabled and ("|cff33ff66" .. on .. "|r") or ("|cff808080" .. on .. "|r")
		key = db.key and key or "|cff808080" .. key .. "|r"
	end
	return on, key, db.interval
end

local function Summary()
	local on, key, interval = Fields(false)
	return ("%s | 按键 %s | 轮询 %ss%s"):format(on, key, tostring(interval),
		ns.IsUnlocked() and " | cffffc000位置解锁中|r" or "")
end

local function Plain()
	local on, key, interval = Fields(true)
	return ("%s | 按键 %s | 轮询 %ss"):format(on, key, tostring(interval))
end

local function Recommendation()
	if not MaxDps then
		return "|cffff5533没找到 MaxDps 插件|r"
	end
	local spell = ns.Spell()
	if not spell then
		return "|cff808080当前没有推荐，进战斗打几下再看|r"
	end
	return ("|T%s:18:18:0:1|t %s |cff808088(%d)|r"):format(
		ns.SpellTexture(spell) or IDLE_ICON, tostring(ns.SpellName(spell)), spell)
end

-- 覆盖绑定会抢掉这个键原本的功能，先查按键设置里它绑了什么
local function Conflict(key)
	if not key then
		return nil
	end
	local action = GetBindingKey(key)
	if not action then
		return nil
	end
	local text = GetBindingText and GetBindingText(action, "KEY", true) or action
	if not text or text == "" then
		text = action
	end
	return ("|cffffc000%s 在按键设置里是「%s」|r，覆盖绑定会抢走它（不改你的按键表，脱战生效）"):format(key, text)
end

------------------------------------------------------------------------ 捕获按键

local function StopCapture()
	if not capture then
		return
	end
	held = nil
	w.capturing = false
	capture:Hide()
	capture:EnableKeyboard(false)
	capture:EnableMouse(false)
	capture:EnableMouseWheel(false)
	capture:SetPropagateKeyboardInput(true)
	capture:SetScript("OnKeyDown", nil)
	capture:SetScript("OnKeyUp", nil)
	capture:SetScript("OnClick", nil)
	capture:SetScript("OnMouseWheel", nil)
	Refresh()
end

local function Prefix()
	local parts = {}
	for _, mod in ipairs(MOD_ORDER) do
		if held[mod] then
			parts[#parts + 1] = mod
		end
	end
	return table.concat(parts, "-") .. (#parts > 0 and "-" or "")
end

local function Capture(token)
	local key = Prefix() .. token
	ns.SetKey(key, true)
	ns.Say("已绑定 " .. key)
	StopCapture()
end

local function StartCapture()
	held = {}
	w.capturing = true
	capture:Show()
	capture:EnableKeyboard(true)
	capture:EnableMouse(true)
	capture:EnableMouseWheel(true)
	capture:SetPropagateKeyboardInput(false)
	capture:RegisterForClicks("AnyUp")
	capture:SetScript("OnKeyDown", function(_, key)
		local mod = MODIFIERS[key]
		if mod then
			held[mod] = true
		end
	end)
	capture:SetScript("OnKeyUp", function(_, key)
		local mod = MODIFIERS[key]
		if mod then
			held[mod] = nil
			return
		elseif key == "ESCAPE" then
			StopCapture()
			return
		end
		Capture(key)
	end)
	capture:SetScript("OnClick", function(_, button)
		-- 侧键可以直接当施法键，主副键点一下就当取消
		if button == "Button4" then
			Capture("MOUSE4")
		elseif button == "Button5" then
			Capture("MOUSE5")
		else
			StopCapture()
		end
	end)
	capture:SetScript("OnMouseWheel", function(_, delta)
		Capture(delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN")
	end)
	w.keyBtn.text:SetText("|cffffc000请按键…|r")
	w.hint:SetText("|cff808080按一个键（可带 Ctrl/Alt/Shift），滚轮和鼠标侧键也行；右键或 ESC 取消|r")
end

------------------------------------------------------------------------ 刷新

Refresh = function()
	if not w then
		return
	end
	local db = ns.db
	syncing = true

	w.rec:SetText(Recommendation())
	w.summary:SetText(Summary())
	w.enabled:SetChecked(db.enabled and true or false)
	w.minimap:SetChecked(db.minimap and true or false)
	-- 手正按在滑杆/输入框上时别抢回去
	if not MouseIsOver(w.interval) then
		w.interval:SetValue(db.interval)
	end
	if not MouseIsOver(w.x) then
		w.x:SetValue(db.x)
	end
	if not MouseIsOver(w.y) then
		w.y:SetValue(db.y)
	end

	if not w.capturing then
		w.keyBtn.text:SetText(db.key or "|cff808080未设置|r")
		w.hint:SetText(Conflict(db.key)
			or "|cff808080点按键框后按一个键即可绑定；组合键先按住修饰键再按主键|r")
	end

	if InCombatLockdown() then
		w.unlock:Disable()
		w.unlock:SetChecked(false)
	else
		w.unlock:Enable()
		w.unlock:SetChecked(ns.IsUnlocked() and true or false)
	end
	if treeStatus then
		treeStatus:SetText(Plain())
	end

	syncing = false
end

ns.OnSync = function(spell)
	if mini and mini:IsShown() then
		mini.icon:SetTexture(spell and (ns.SpellTexture(spell) or IDLE_ICON) or IDLE_ICON)
	end
	if w then
		w.rec:SetText(Recommendation())
	end
end

------------------------------------------------------------------------ 设置窗口

local function Row(bottom)
	return win:AddRow({ margin = { top = 0, bottom = bottom or 7, left = 0, right = 0 } })
end

local function Build()
	local db = ns.db
	win = StdUi:Window(nil, 486, 430, "|cff8ee5ffMaxDpsAuto|r 设置")
	win:SetFrameStrata("DIALOG")
	win:SetToplevel(true)
	win:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
	StdUi:EasyLayout(win, {
		padding = { top = 42, bottom = 10, left = 18, right = 18 },
		gutter = 9,
	})

	w = {}
	capture = CreateFrame("Frame", nil, win)
	capture:SetAllPoints(UIParent)
	capture:SetFrameStrata("FULLSCREEN_DIALOG")
	capture:Hide()

	w.rec = StdUi:Label(win, "", 13)
	w.summary = StdUi:Label(win, "", 11)
	w.enabled = StdUi:Checkbox(win, "启用一键施放", 220, 22)
	w.minimap = StdUi:Checkbox(win, "小地图图标", 200, 22)
	w.keyHead = StdUi:Header(win, "按键", 13)
	w.keyBtn = StdUi:Button(win, 150, 24, "未设置")
	w.clearKey = StdUi:Button(win, 80, 24, "清除")
	w.hint = StdUi:Label(win, "", 11)
	w.intervalHead = StdUi:Header(win, "轮询间隔（秒）", 13)
	w.interval = StdUi:SliderWithBox(win, 230, 44, db.interval, 0.01, 1)
	w.positionHead = StdUi:Header(win, "按钮位置（相对屏幕中心）", 13)
	w.x = StdUi:SliderWithBox(win, 200, 44, db.x, -1500, 1500)
	w.y = StdUi:SliderWithBox(win, 200, 44, db.y, -1500, 1500)
	w.unlock = StdUi:Checkbox(win, "解锁后可直接拖动按钮", 230, 22)
	w.center = StdUi:Button(win, 96, 22, "回到屏幕中心")
	w.reset = StdUi:Button(win, 90, 22, "恢复默认")

	w.enabled.OnValueChanged = function(_, flag)
		if syncing then
			return
		end
		if flag then
			ns.Enable()
		else
			ns.Disable()
		end
	end
	w.minimap.OnValueChanged = function(_, flag)
		if syncing then
			return
		end
		db.minimap = flag
		ns.RefreshMinimap()
	end
	w.keyBtn:SetScript("OnClick", StartCapture)
	w.clearKey:SetScript("OnClick", function()
		StopCapture()
		ns.SetKey(nil)
	end)
	w.interval.OnValueChanged = function(_, value)
		if not syncing then
			ns.SetInterval(value, true)
		end
	end
	w.x.OnValueChanged = function(_, value)
		if not syncing then
			ns.SetPosition(value, db.y, true)
		end
	end
	w.y.OnValueChanged = function(_, value)
		if not syncing then
			ns.SetPosition(db.x, value, true)
		end
	end
	w.unlock.OnValueChanged = function(_, flag)
		if not syncing then
			ns.SetUnlocked(flag)
		end
	end
	w.center:SetScript("OnClick", function()
		ns.SetPosition(0, 0, true)
	end)
	w.reset:SetScript("OnClick", function()
		ns.Reset()
	end)

	w.interval:SetPrecision(2)
	w.interval:SetValueStep(0.01)
	w.interval.leftLabel:SetText("0.01")
	w.interval.rightLabel:SetText("1")
	w.x.leftLabel:SetText("-1500")
	w.x.rightLabel:SetText("1500")
	w.y.leftLabel:SetText("-1500")
	w.y.rightLabel:SetText("1500")

	local dps = ns.MaxDpsInterval()
	w.note = StdUi:Label(win, dps
		and ("|cff808080MaxDps 每 %.2fs 刷新推荐，\n轮询比它更快只是空转|r"):format(dps)
		or "|cff808080没检测到 MaxDps 的刷新间隔，\n0.05s 够用|r", 11)

	Row():AddElement(w.rec, { column = 12 })
	Row(10):AddElement(w.summary, { column = 12 })
	Row(12):AddElements(w.enabled, w.minimap, { column = "even" })
	Row():AddElement(w.keyHead, { column = 12 })
	Row():AddElements(w.keyBtn, w.clearKey, { column = 6 })
	Row(12):AddElement(w.hint, { column = 12 })
	Row():AddElement(w.intervalHead, { column = 12 })
	Row(12):AddElements(w.interval, w.note, { column = "even" })
	Row():AddElement(w.positionHead, { column = 12 })
	Row():AddElements(w.x, w.y, { column = "even" })
	Row():AddElements(w.unlock, w.center, w.reset, { column = "even" })

	local elapsed = 0
	win:SetScript("OnShow", function(self)
		self:DoLayout()
		Refresh()
	end)
	-- 斜杠命令、小地图右键、拖动按钮都会改 db，轮询一下比到处挂回调省事
	win:SetScript("OnUpdate", function(_, elapsed2)
		elapsed = elapsed + elapsed2
		if elapsed >= 0.25 then
			elapsed = 0
			Refresh()
		end
	end)
	-- 关窗顺手锁回安全按钮，屏幕上不留一个可点可拖的施法位
	win:SetScript("OnHide", function()
		if capture:IsShown() then
			StopCapture()
		end
		if ns.IsUnlocked() then
			ns.SetUnlocked(false, true)
		end
	end)
end

function ns.OpenUI()
	if not win then
		Build()
	end
	win:Show()
	win:Raise()
end

function ns.ToggleUI()
	if win and win:IsShown() then
		win:Hide()
	else
		ns.OpenUI()
	end
end

------------------------------------------------------------------------ 小地图图标

local function MiniPlace()
	local angle = math.rad(ns.db.angle or 200)
	local radius = Minimap:GetWidth() / 2 + 5
	mini:ClearAllPoints()
	mini:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

-- 绕着圆心转，记一个角度就够（OpenMap 的 Launcher.lua 同一做法）
local function MiniSpin()
	local ox, oy = Minimap:GetCenter()
	local cx, cy = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	if ox and cx then
		ns.db.angle = math.deg(math.atan2(cy / scale - oy, cx / scale - ox))
		MiniPlace()
	end
end

local function MiniTip(owner)
	GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
	GameTooltip:SetText("MaxDpsAuto")
	GameTooltip:AddLine(Plain(), 1, 1, 1)
	local spell = ns.Spell()
	if spell then
		GameTooltip:AddLine("推荐 " .. tostring(ns.SpellName(spell)))
	end
	GameTooltip:AddLine("左键：设置窗口 | 右键：启用/停用", 0.6, 0.6, 0.6)
	GameTooltip:AddLine("按住拖动：绕小地图转", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

local function MiniMake()
	mini = CreateFrame("Button", "MaxDpsAutoMinimapButton", Minimap)
	mini:SetSize(31, 31)
	mini:SetFrameStrata("MEDIUM")
	mini:SetFrameLevel(8)
	mini:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	-- 暴雪自己的小地图按钮外观：底图 + 图标 + 追踪按钮的边框
	local bg = mini:CreateTexture(nil, "BACKGROUND")
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	bg:SetSize(20, 20)
	bg:SetPoint("TOPLEFT", 7, -5)

	mini.icon = mini:CreateTexture(nil, "ARTWORK")
	mini.icon:SetSize(17, 17)
	mini.icon:SetPoint("TOPLEFT", 7, -6)
	mini.icon:SetTexture(IDLE_ICON)

	local border = mini:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetSize(53, 53)
	border:SetPoint("TOPLEFT")

	mini:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	mini:RegisterForDrag("LeftButton")
	mini:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			ns.Toggle()
			ns.RefreshMinimap()
		else
			ns.ToggleUI()
		end
	end)
	mini:SetScript("OnEnter", MiniTip)
	mini:SetScript("OnLeave", GameTooltip_Hide)
	mini:SetScript("OnDragStart", function(self)
		GameTooltip:Hide()
		self:SetScript("OnUpdate", MiniSpin)
	end)
	mini:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		Refresh()
	end)
end

function ns.RefreshMinimap()
	if not Minimap then
		return
	end
	if not mini then
		MiniMake()
	end
	if not ns.db.minimap then
		mini:Hide()
		return
	end
	MiniPlace()
	local spell = ns.Spell()
	mini.icon:SetTexture(spell and (ns.SpellTexture(spell) or IDLE_ICON) or IDLE_ICON)
	mini:Show()
end

------------------------------------------------------------------------ 选项 → 插件

local function MakeTreePage()
	if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then
		return
	end
	local panel = CreateFrame("Frame")
	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("MaxDpsAuto")

	local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	note:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
	note:SetPoint("RIGHT", -16, 0)
	note:SetWordWrap(true)
	note:SetText("把 MaxDps 当前推荐的技能接到一个按键上，只用暴雪的安全按钮接口。\n"
		.. "可调项都在独立窗口里，边打边改不用退出选项：")

	treeStatus = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	treeStatus:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -12)
	treeStatus:SetText(Plain())
	panel:SetScript("OnShow", function() treeStatus:SetText(Plain()) end)

	local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	open:SetSize(160, 24)
	open:SetPoint("TOPLEFT", treeStatus, "BOTTOMLEFT", 0, -12)
	open:SetText("打开设置窗口")
	open:SetScript("OnClick", function()
		if SettingsPanel and SettingsPanel.Hide then
			SettingsPanel:Hide()
		end
		ns.OpenUI()
	end)

	-- 画布页，不用 Settings 的列表项：列表项被选项搜索读到会污染搜索
	Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, "MaxDpsAuto"))
end

------------------------------------------------------------------------ 暴雪插件背包

MaxDpsAuto_OnAddonCompartmentClick = ns.ToggleUI
MaxDpsAuto_OnAddonCompartmentEnter = function(owner)
	GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
	GameTooltip:SetText("MaxDpsAuto")
	GameTooltip:AddLine(Plain(), 1, 1, 1)
	GameTooltip:AddLine("点开设置窗口", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end
MaxDpsAuto_OnAddonCompartmentLeave = GameTooltip_Hide

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_LOGIN")
	ns.RefreshMinimap()
	MakeTreePage()
end)
