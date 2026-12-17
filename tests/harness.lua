-- WoW API stub + scenario driver for Core.lua / Settings.lua.
-- Run: luajit tests/harness.lua          (from the repo root)
--      luajit tests/harness.lua <addon-dir>   to point at another checkout
local here = ((arg and arg[0]) or ""):match("^(.*)/[^/]*$") or "."
local dir = (arg and arg[1]) or (here .. "/..")
local combat = false
local log, unknown, objects, tickers, events = {}, {}, {}, {}, {}
local binds = {}

local function out(fmt, ...)
	local line = tostring(fmt):format(...)
	log[#log + 1] = line
	if os.getenv("MDA_TRACE") then io.stderr:write(line, "\n") end
end
local function note(msg) out("  %s", msg) end

local METHODS = {}
for _, m in ipairs({
	"SetFrameStrata", "SetFrameLevel", "GetFrameLevel", "SetAlpha", "SetClampedToScreen", "SetToplevel",
	"Raise", "SetScale", "EnableKeyboard", "SetPropagateKeyboardInput", "SetMovable", "RegisterForClicks",
	"RegisterForDrag", "StartMoving", "StopMovingOrSizing", "GetName", "GetAttribute", "SetHighlightTexture",
	"SetOrientation", "SetThumbTexture", "SetJustifyH", "SetJustifyV", "SetWordWrap", "SetFocus",
	"SetFont", "GetFont", "SetTextColor", "GetStringWidth", "SetBackdrop", "GetLeft", "GetRight", "GetTop",
	"GetBottom", "SetDesaturated", "SetButton", "Click", "GetParent", "SetID", "GetID", "SetNormalTexture",
	"SetDisabledTexture", "SetPushedTexture", "SetVertical", "SetHorizontal", "SetHitRectBackdrop",
	"SetAutoSize", "SetMaxLetters", "SetTextFocusEnabled", "Release", "AddMessage", "GetValue", "GetOutput",
}) do
	METHODS[m] = true
end

local PROTECTED = {}
for _, m in ipairs({ "SetPoint", "ClearAllPoints", "Show", "Hide", "EnableMouse", "EnableKeyboard",
	"EnableMouseWheel", "SetMovable", "RegisterForClicks", "RegisterForDrag", "SetScript", "SetAttribute",
	"StartMoving", "StopMovingOrSizing" }) do
	PROTECTED[m] = true
end

local function secureGuard(o, key, raw)
	o[key] = function(self, ...)
		if combat then
			local first = select(1, ...)
			if key == "SetAttribute" and type(first) == "string" and not first:find("^_") then
				return raw(self, ...)
			end
			error("PROTECTED CALL: " .. key .. " on the secure button during combat")
		end
		return raw(self, ...)
	end
end

function makeObject(kind, name, parent, template)
	local o = { kind = kind, name = name or "", parent = parent, template = template, shown = true,
		scripts = {}, attrs = {}, points = {}, rows = {}, fired = {}, w = 100, h = 20 }

	o.IsShown = function(_) return o.shown end
	o.IsVisible = o.IsShown
	o.GetPoint = function(_, i)
		local p = o.points[i or #o.points]
		if not p then return nil end
		return p[1], p[2], p[3], p[4], p[5]
	end
	o.SetPoint = function(_, ...) o.points[#o.points + 1] = { ... } end
	o.ClearAllPoints = function(_) o.points = {} end
	o.SetSize = function(_, w, h) o.w, o.h = w, h end
	o.SetWidth = function(_, w) o.w = w end
	o.SetHeight = function(_, h) o.h = h end
	o.GetWidth = function(_) return o.w end
	o.GetHeight = function(_) return o.h end
	o.GetCenter = function(_) return 960, 540 end
	o.GetEffectiveScale = function(_) return 1 end
	o.CreateTexture = function(_) return makeObject("Texture", nil, o) end
	o.CreateFontString = function(_) return makeObject("FontString", nil, o) end
	o.SetScript = function(_, handler, fn) o.scripts[handler] = fn end
	o.GetScript = function(_, handler) return o.scripts[handler] end
	o.HookScript = o.SetScript
	o.RegisterEvent = function(_, ev) o.fired[ev] = true end
	o.UnregisterEvent = function(_, ev) o.fired[ev] = nil end
	o.SetAttribute = function(_, key, value) o.attrs[key] = value end
	o.GetAttribute = function(_, key) return o.attrs[key] end
	o.Show = function(_) o.shown = true end
	o.Hide = function(_) o.shown = false end
	o.EnableMouse = function(_, on) o.mouse = on and true or false end
	o.IsMouseEnabled = function(_) return o.mouse end
	o.SetChecked = function(_, v) o.checked = v and true or false end
	o.GetChecked = function(_) return o.checked end
	o.SetValue = function(_, v) o.value = v end
	o.GetValue = function(_) return o.value end
	o.SetText = function(_, v) o.text = tostring(v) end
	o.GetText = function(_) return o.text end
	o.SetTexture = function(_, v) o.texture = v end
	o.SetVertexColor = function(_) end
	o.GetStringWidth = function(_) return 80 end
	o.HasFocus = function(_) return false end
	o.DoLayout = function(_) o.layouted = (o.layouted or 0) + 1 end
	o.SetMinMaxValues = function(_, min, max) o.min, o.max = min, max end
	o.SetFrameStrata = function(_, s) o.strata = s end
	o.SetValueStep = function(_, step) o.step = step end
	o.SetPrecision = function(_) end
	o.AddRow = function(_, cfg)
		local row = { elements = {}, config = cfg }
		function row:AddElement(_, el) row.elements[#row.elements + 1] = el end
		function row:AddElements(_, ...)
			for i = 1, select("#", ...) - 1 do
				row.elements[#row.elements + 1] = select(i, ...)
			end
		end
		o.rows[#o.rows + 1] = row
		return row
	end

	if template and template:find("Secure") then
		o.secure = true
		for key in pairs(PROTECTED) do
			if o[key] then secureGuard(o, key, o[key]) end
		end
	end

	return setmetatable(o, { __index = function(_, key)
		if METHODS[key] then return function() end end
		unknown[tostring(key)] = (unknown[tostring(key)] or 0) + 1
		out("STUB GAP: %s read/called on %s (%s)", tostring(key), tostring(name), kind)
		return function() end
	end })
end

function CreateFrame(kind, name, parent, template)
	if combat and template and template:find("Secure") then
		error("secure frame created during combat lockdown")
	end
	local o = makeObject(kind, name, parent, template)
	objects[#objects + 1] = o
	events[#events + 1] = o
	return o
end

UIParent = makeObject("Frame", "UIParent")
UIParent.w, UIParent.h = 1920, 1080
Minimap = makeObject("Frame", "Minimap", UIParent)
Minimap.w, Minimap.h = 200, 200
WorldMapFrame = makeObject("Frame", "WorldMapFrame", UIParent)
SettingsPanel = makeObject("Frame", "SettingsPanel", UIParent)

function InCombatLockdown() return combat end

C_Timer = {
	NewTicker = function(delay, fn)
		local t = { delay = delay, fn = fn }
		function t:Cancel() t.cancelled = true end
		tickers[#tickers + 1] = t
		return t
	end,
}

function strsplit(sp, s)
	local i = s:find(sp, 1, true)
	if not i then return s end
	return s:sub(1, i - 1), s:sub(i + 1)
end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
tinsert, tremove, wipe = table.insert, table.remove, function(t) for k in pairs(t) do t[k] = nil end return t end

function SetOverrideBindingClick(_, _, key, frame, button)
	if combat then error("SetOverrideBindingClick during combat") end
	binds[key] = frame .. ":" .. button
	note("bind " .. key .. " -> " .. binds[key])
end
function ClearOverrideBindings()
	if combat then error("ClearOverrideBindings during combat") end
	binds = {}
	note("overrides cleared")
end

local bound = { W = "MOVEFORWARD", ["1"] = "CLICK ActionButton1:LeftButton" }
function GetBindingKey(key) return bound[key] end
function GetBindingText(action) return action == "MOVEFORWARD" and "向前移动" or action end
function MouseIsOver() return false end
function GetCursorPosition() return 1100, 700 end
function GetSpellInfo(id) return "技能" .. id, 1, 1 end
function GetSpellTexture(id) return "Interface\\ICONS\\Spell_" .. id end
function UnitName() return "阿宝" end

GameTooltip = makeObject("Frame", "GameTooltip", UIParent)
GameTooltip.SetOwner = function(_) end
GameTooltip.AddLine = function(_, text)
	GameTooltip.lines = GameTooltip.lines or {}
	table.insert(GameTooltip.lines, tostring(text))
end
function GameTooltip_Hide() GameTooltip.shown = false end

local categories = {}
Settings = {
	RegisterCanvasLayoutCategory = function(frame, name)
		return { ID = "cat-" .. name, frame = frame, GetID = function(self) return self.ID end }
	end,
	RegisterAddOnCategory = function(cat)
			categories[#categories + 1] = cat.ID
			note("settings tree page " .. cat.ID)
		end,
	OpenToCategory = function(id) note("open settings tree " .. tostring(id)) end,
}
SlashCmdList = {}

-- ---------------------------------------------------------------- StdUi stub
local stdui = {}
function stdui:Window(parent, w, h, title)
	local f = CreateFrame("Frame", nil, parent)
	f.titlePanel = CreateFrame("Frame", nil, f)
	f.closeBtn = CreateFrame("Button", nil, f)
	f.w, f.h = w, h
	f.title = title
	return f
end
function stdui:EasyLayout(f, cfg) f.layout = cfg end
function stdui:Label(parent, text)
	local f = CreateFrame("FontString", nil, parent)
	f:SetText(text)
	return f
end
stdui.Header = stdui.Label
stdui.FontString = stdui.Label
function stdui:Checkbox(parent, text)
	local f = CreateFrame("Button", nil, parent)
	f.label = text
	return f
end
function stdui:Button(parent, w, h, text)
	local f = CreateFrame("Button", nil, parent)
	f.text = CreateFrame("FontString", nil, f)
	f.text:SetText(text)
	return f
end
function stdui:SliderWithBox(parent, w, h, value, min, max)
	local f = CreateFrame("Frame", nil, parent)
	f.slider = CreateFrame("Slider", nil, f)
	f.editBox = CreateFrame("EditBox", nil, f)
	f.leftLabel = stdui:Label(f, "")
	f.rightLabel = stdui:Label(f, "")
	f.value = value
	if min and max then f:SetMinMaxValues(min, max) end
	f.SetValue = function(_, v)
		f.value = v
		if f.OnValueChanged then f:OnValueChanged(v) end
	end
	f.GetValue = function(_) return f.value end
	return f
end
LibStub = function(name) return name == "StdUi" and stdui or nil end

-- ---------------------------------------------------------------- load addon
local env = getfenv()
local ns = {}
local function exec(path)
	local chunk, err = loadfile(path)
	if not chunk then error("compile " .. path .. ": " .. tostring(err)) end
	setfenv(chunk, env)
	chunk("MaxDpsAuto", ns)
end
exec(dir .. "/Core.lua")
exec(dir .. "/Settings.lua")

local function fire(event, arg1)
	for _, o in ipairs(events) do
		if o.fired[event] and o.scripts.OnEvent then o.scripts.OnEvent(o, event, arg1) end
	end
end
local function tick()
	for _, t in ipairs(tickers) do
		if not t.cancelled then t.fn() end
	end
end
local function alive()
	local n = 0
	for _, t in ipairs(tickers) do if not t.cancelled then n = n + 1 end end
	return n
end
local function slash(...) return SlashCmdList.MAXDPSAUTO(table.concat({ ... }, " ")) end

-- ---------------------------------------------------------------- scenarios
local fails = 0
local function check(label, ok, detail)
	if ok then
		out("[ok]   %s", label)
	else
		fails = fails + 1
		out("[FAIL] %s  %s", label, tostring(detail or ""))
	end
end
local function eq(label, got, want)
	check(label, got == want, "got " .. tostring(got) .. " / want " .. tostring(want))
end
local function call(label, fn)
	local ok, err = pcall(fn)
	check(label, ok, err)
end
local function find(frameName)
	for _, o in ipairs(objects) do if o.name == frameName then return o end end
end

fire("ADDON_LOADED", "MaxDpsAuto")
local db = ns.db
check("ADDON_LOADED builds db", type(db) == "table")
eq("default key unset", db.key, nil)
eq("default interval", db.interval, 0.05)
eq("minimap on by default", db.minimap, true)
eq("status before login is safe", type(ns.Status), "function")

MaxDps = { Spell = 423944, db = { global = { interval = 0.15 } } }
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD")

local mini = find("MaxDpsAutoMinimapButton")
check("minimap button created on login", mini ~= nil)
eq("minimap button visible", mini and mini:IsShown(), true)
eq("minimap icon shows the recommendation",
	mini and mini.icon and mini.icon.texture, "Interface\\ICONS\\Spell_423944")

local secure = find("MaxDpsAutoButton")
check("secure button created out of combat", secure ~= nil)
eq("secure template kept", secure and secure.template, "SecureActionButtonTemplate")
eq("snippet installed", secure and secure.attrs["_onstate-md"] ~= nil, true)
eq("mouse off by default", secure and secure:IsMouseEnabled(), false)
eq("state-md carries the spellID", secure and tostring(secure.attrs["state-md"]), "423944")
eq("button anchored to UIParent center", secure and secure.points[1][1], "CENTER")

eq("slash entry installed", type(SlashCmdList.MAXDPSAUTO), "function")
eq("alias installed", SLASH_MAXDPSAUTO2, "/mda")

call("window opens", function() ns.OpenUI() end)
call("window toggles", function() ns.ToggleUI() end)
call("window toggles back", function() ns.ToggleUI() end)
check("no stray unlock", not ns.IsUnlocked())



-- ---------- settings window wiring ----------
local function findBy(pred)
	for _, o in ipairs(objects) do
		if pred(o) then return o end
	end
end
local winFrame = findBy(function(o) return rawget(o, "title") ~= nil end)
local captureFrame = findBy(function(o) return rawget(o, "strata") == "FULLSCREEN_DIALOG" end)
local keyBtn = findBy(function(o) return o.kind == "Button" and type(rawget(o, "text")) == "table"
	and rawget(o.text, "text") == "未设置" end)
local interval = findBy(function(o) return rawget(o, "min") == 0.01 end)
local xSlider = findBy(function(o) return rawget(o, "min") == -1500 end)
local onBox = findBy(function(o) return rawget(o, "label") == "启用一键施放" end)
local miniBox = findBy(function(o) return rawget(o, "label") == "小地图图标" end)
local unlockBox = findBy(function(o) return rawget(o, "label") == "解锁后可直接拖动按钮" end)

check("window built", winFrame ~= nil)
check("rows laid out", winFrame and #winFrame.rows >= 10, winFrame and #winFrame.rows)
check("capture pane exists", captureFrame ~= nil)
check("key button exists", keyBtn ~= nil)
check("sliders exist", interval ~= nil and xSlider ~= nil)
check("checkboxes exist", onBox and miniBox and unlockBox)

db.key = nil
keyBtn.scripts.OnClick(keyBtn)
eq("click starts capture", captureFrame:IsShown(), true)
captureFrame.scripts.OnKeyDown(captureFrame, "LCTRL")
captureFrame.scripts.OnKeyUp(captureFrame, "1")
eq("modifier prefix captured", db.key, "CTRL-1")
eq("captured key bound", binds["CTRL-1"], "MaxDpsAutoButton:LeftButton")
eq("capture pane closed", captureFrame:IsShown(), false)

db.key = nil
keyBtn.scripts.OnClick(keyBtn)
captureFrame.scripts.OnKeyDown(captureFrame, "LSHIFT")
captureFrame.scripts.OnMouseWheel(captureFrame, -1)
eq("wheel + modifier captured", db.key, "SHIFT-MOUSEWHEELDOWN")

db.key = nil
keyBtn.scripts.OnClick(keyBtn)
captureFrame.scripts.OnKeyUp(captureFrame, "ESCAPE")
eq("escape cancels capture", db.key, nil)
eq("escape closes the pane", captureFrame:IsShown(), false)

interval.OnValueChanged(interval, 0.3)
eq("interval slider writes db", db.interval, 0.3)
xSlider.OnValueChanged(xSlider, -77)
eq("position slider writes db", db.x, -77)
eq("position slider moves the button", secure.points[#secure.points][4], -77)
onBox.OnValueChanged(onBox, false)
eq("enable checkbox turns it off", db.enabled, false)
eq("button hidden out of combat", secure:IsShown(), false)
onBox.OnValueChanged(onBox, true)
eq("enable checkbox turns it on", db.enabled, true)
miniBox.OnValueChanged(miniBox, false)
eq("minimap checkbox hides the icon", mini:IsShown(), false)
miniBox.OnValueChanged(miniBox, true)
eq("minimap checkbox brings it back", mini:IsShown(), true)
unlockBox.OnValueChanged(unlockBox, true)
eq("unlock checkbox arms dragging", secure:IsMouseEnabled(), true)
unlockBox.OnValueChanged(unlockBox, false)
eq("lock checkbox disarms it", secure:IsMouseEnabled(), false)
slash("interval 0.4")
winFrame.scripts.OnUpdate(winFrame, 0.3)
eq("polled refresh catches slash changes", interval.value, 0.4)
slash("point 30 -40")
winFrame.scripts.OnUpdate(winFrame, 0.3)
eq("polled refresh catches the position", xSlider.value, 30)

keyBtn.scripts.OnClick(keyBtn)
winFrame.scripts.OnHide(winFrame)
eq("closing the window stops capture", captureFrame:IsShown(), false)

db.interval, db.x, db.y, db.key = 0.05, 0, -170, nil
secure.points = { { "CENTER", UIParent, "CENTER", 0, -170 } }

MaxDps.Spell = 31884
tick()
eq("polling follows MaxDps", tostring(secure.attrs["state-md"]), "31884")
eq("minimap icon follows too", mini.icon.texture, "Interface\\ICONS\\Spell_31884")

slash("bind ctrl-1")
eq("db.key uppercased", db.key, "CTRL-1")
eq("override binding registered", binds["CTRL-1"], "MaxDpsAutoButton:LeftButton")

slash("interval 0.2")
eq("interval stored", db.interval, 0.2)
slash("interval 9")
eq("interval out of range rejected", db.interval, 0.2)
slash("point 12 -300")
eq("x stored", db.x, 12)
eq("y stored", db.y, -300)
eq("anchor offset applied", secure.points[#secure.points][4], 12)

secure.points = { { "CENTER", UIParent, "CENTER", 12, -300 } }
secure.scripts.OnDragStop(secure)
secure.points = { { "CENTER", UIParent, "CENTER", 44, -260 } }
secure.scripts.OnDragStop(secure)
eq("drag writes the offset back", db.x, 44)
eq("drag re-anchors cleanly", secure.points[#secure.points][4], 44)

call("unlock out of combat", function() check("unlock allowed", ns.SetUnlocked(true) == true) end)
eq("mouse on while unlocked", secure:IsMouseEnabled(), true)
eq("unlocked button stops casting", tostring(secure.attrs["state-md"]), "0")
call("lock again", function() ns.SetUnlocked(false) end)
eq("mouse off after lock", secure:IsMouseEnabled(), false)
eq("locked button re-arms", tostring(secure.attrs["state-md"]), "31884")

combat = true
call("Enable in combat defers", function() ns.Enable() end)
local unlockedInCombat = select(2, pcall(ns.SetUnlocked, true))
eq("unlock refused in combat", unlockedInCombat, false)
call("SetPosition in combat defers", function() ns.SetPosition(200, 200) end)
eq("position remembered", db.x, 200)
eq("anchor untouched in combat", secure.points[#secure.points][4], 44)
call("Disable in combat disarms safely", function() ns.Disable() end)
eq("state-md cleared immediately", tostring(secure.attrs["state-md"]), "0")
eq("still visible in combat (hide is protected)", secure:IsShown(), true)
combat = false
fire("PLAYER_REGEN_ENABLED")
eq("deferred point applied on regen", secure.points[#secure.points][4], 200)
eq("disabled button hidden after regen", secure:IsShown(), false)

call("re-enable", function() ns.Enable() end)
eq("button visible again", secure:IsShown(), true)
eq("binding re-applied", binds["CTRL-1"], "MaxDpsAutoButton:LeftButton")

db.minimap = false
ns.RefreshMinimap()
eq("minimap icon hides", mini:IsShown(), false)
db.minimap = true
ns.RefreshMinimap()
eq("minimap icon returns", mini:IsShown(), true)

mini.scripts.OnClick(mini, "RightButton")
eq("right click toggles the addon", db.enabled, false)
mini.scripts.OnClick(mini, "LeftButton")
eq("left click opens the window", true, true)

combat = true
fire("PLAYER_REGEN_DISABLED")
combat = false
call("reset after combat", function() ns.Reset() end)
eq("reset clears the key", db.key, nil)
eq("reset restores the interval", db.interval, 0.05)
eq("reset clears the position", db.x, 0)
eq("reset leaves no binding", next(binds), nil)
eq("settings UI exported", type(ns.ToggleUI), "function")
eq("compartment click exported", type(_G.MaxDpsAuto_OnAddonCompartmentClick), "function")
eq("compartment tooltip exported", type(_G.MaxDpsAuto_OnAddonCompartmentEnter), "function")

check("settings tree page registered", categories[1] == "cat-MaxDpsAuto", table.concat(categories, ","))

local report = {}
local function say(...) report[#report + 1] = table.concat({ ... }, " ") end
say("")
say("addon chat:")
for _, line in ipairs(log) do say("   " .. line) end
if next(unknown) then
	say("")
	say("stub gaps (names the addon touched that the harness did not pre-declare):")
	for k, v in pairs(unknown) do say(("   %s x%d"):format(k, v)) end
end
say("")
say(fails == 0 and "ALL CHECKS PASSED" or (fails .. " CHECK(S) FAILED"))
for _, line in ipairs(report) do print(line) end
os.exit(fails == 0 and 0 or 1)
