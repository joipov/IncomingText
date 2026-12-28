local _, ns = ...

-- Settings panel. The parent page sets all four lists at once. Each list still
-- has its own page. Rows are registered from Blizzard's delegate so the settings
-- search stays secure. Crit size stays on damage, healing, and status.

local Settings = Settings
local ColorPickerFrame = ColorPickerFrame
local CreateSettingsButtonInitializer = CreateSettingsButtonInitializer

local ALIGNS = {
	{ "LEFT", "Left" },
	{ "CENTER", "Center" },
	{ "RIGHT", "Right" },
}
local GROWS = {
	{ "DOWN", "Down" },
	{ "UP", "Up" },
}
local DAMAGE_COLORS = {
	{ "physical", "Physical hits", "Physical damage you take. White by default." },
	{ "crit", "Critical hits", "A critical hit uses this color instead of the school color." },
	{ "holy", "Holy", "Holy damage you take." },
	{ "fire", "Fire", "Fire damage you take." },
	{ "nature", "Nature", "Nature damage you take." },
	{ "frost", "Frost", "Frost damage you take." },
	{ "shadow", "Shadow", "Shadow damage you take." },
	{ "arcane", "Arcane", "Arcane damage you take." },
	{ "miss", "Misses", "Miss, dodge, parry, block, and similar lines." },
}
local HEAL_COLORS = {
	{ "heal", "Healing", "Healing that lands on you and is not a critical hit." },
	{ "crit", "Critical hits", "A critical heal uses a lighter green than a normal heal." },
}
local STATUS_COLORS = {
	{ "combatIn", "Entering combat", "The +Combat line. Red by default." },
	{ "combatOut", "Leaving combat", "The -Combat line. Green by default." },
}
local POWER_COLORS = {
	{ "mana", "Mana", "Mana a spell costs. Blue by default." },
	{ "rage", "Rage", "Rage a spell costs. Red by default." },
	{ "energy", "Energy", "Energy a spell costs. Yellow by default." },
	{ "focus", "Focus", "Focus a spell costs. Orange by default." },
}
local ENABLE = {
	damage = { "Enable damage", "Damage and misses that land on you." },
	heal = { "Enable healing", "Healing that lands on you." },
	status = { "Enable status", "Entering and leaving combat." },
	power = { "Enable power", "Mana, rage, energy, or focus a completed cast spends." },
}

local function Clamp(value, lo, hi, fallback)
	value = tonumber(value)
	if not value then
		return fallback
	end
	if value < lo then
		return lo
	elseif value > hi then
		return hi
	end
	return value
end

local function Clamp01(value, fallback)
	value = tonumber(value)
	if not value then
		return fallback
	end
	if value < 0 then
		return 0
	elseif value > 1 then
		return 1
	end
	return value
end

-- Rows other than the enable switch grey out while that list is off.
local function Gate(initializer, storage, varName)
	initializer:AddModifyPredicate(function()
		if not storage or not storage.enabled then
			return false
		end
		return true
	end)
	initializer:AddEvaluateStateCVar(varName)
end

function ns.OpenSettings()
	if not ns.settingsCategory then
		ns.InitOptions()
	end
	if not ns.settingsCategory then
		ns.Print("Couldn't open settings.")
		return
	end
	Settings.OpenToCategory(ns.settingsCategory:GetID())
end

-- Number boxes by settings row. Blizzard shares its row frames between addons,
-- so the box is not stored on the frame.
local pixelBoxes = {}

function ns.InitOptions()
	if ns.settingsCategory then
		return
	end
	local category = Settings.RegisterVerticalLayoutCategory("Incoming Text")
	ns.settingsCategory = category

	-- Set while a main-page change is being copied onto every list, so a list
	-- checkbox does not write that change back and lock the other lists too.
	local applying = false
	local bothLock
	local shared
	local SyncBothLock
	local listSettingRows = {}
	local sharedSettings = {}

	local function TrackListSetting(setting, listDefaults, key)
		listSettingRows[#listSettingRows + 1] = {
			setting = setting,
			defaults = listDefaults,
			key = key,
		}
	end

	local function BuildPage(page, prefix, storage, listDefaults, listObj, colorRows, kind)
		local enableVar = prefix .. "_ENABLED"
		local vars = {}

		local function AddCheckbox(var, key, label, tooltip, onChanged, gated)
			vars[key] = var
			local setting = Settings.RegisterAddOnSetting(
				page,
				var,
				key,
				storage,
				Settings.VarType.Boolean,
				label,
				listDefaults[key]
			)
			if onChanged then
				Settings.SetOnValueChangedCallback(var, onChanged)
			end
			TrackListSetting(setting, listDefaults, key)
			local initializer = Settings.CreateCheckboxInitializer(setting, nil, tooltip)
			if gated then
				Gate(initializer, storage, enableVar)
			end
			Settings.RegisterInitializer(page, initializer)
			return setting
		end

		local function AddSlider(var, key, label, tooltip, lo, hi, step)
			vars[key] = var
			local setting = Settings.RegisterAddOnSetting(
				page,
				var,
				key,
				storage,
				Settings.VarType.Number,
				label,
				listDefaults[key]
			)
			Settings.SetOnValueChangedCallback(var, function()
				storage[key] = math.floor(Clamp(storage[key], lo, hi, listDefaults[key]) + 0.5)
				listObj:Refresh()
			end)
			TrackListSetting(setting, listDefaults, key)
			local options = Settings.CreateSliderOptions(lo, hi, step)
			options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
				return string.format("%.0f", value)
			end)
			local initializer = Settings.CreateSliderInitializer(setting, options, tooltip)
			Gate(initializer, storage, enableVar)
			Settings.RegisterInitializer(page, initializer)
			return setting
		end

		local function AddPixelBox(var, key, label, tooltip, lo, hi)
			vars[key] = var
			local setting = Settings.RegisterAddOnSetting(
				page,
				var,
				key,
				storage,
				Settings.VarType.Number,
				label,
				listDefaults[key]
			)
			Settings.SetOnValueChangedCallback(var, function()
				storage[key] = math.floor(Clamp(storage[key], lo, hi, listDefaults[key]) + 0.5)
				if listObj.ApplyPosition then
					listObj:ApplyPosition()
				end
			end)
			TrackListSetting(setting, listDefaults, key)
			local initializer
			if Settings.CreateElementInitializer then
				initializer = Settings.CreateElementInitializer("SettingsListElementTemplate", {
					name = label,
					tooltipText = tooltip,
				})
			end
			if initializer and initializer.InitFrame then
				local origInit = initializer.InitFrame
				function initializer:InitFrame(frame)
					if not frame.cbrHandles and Settings.CreateCallbackHandleContainer then
						frame.cbrHandles = Settings.CreateCallbackHandleContainer()
					end
					origInit(self, frame)
					local box = pixelBoxes[frame]
					if not box then
						box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
						box:SetAutoFocus(false)
						box:SetSize(70, 20)
						box:SetMaxLetters(7)
						box:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
						box:SetFontObject(GameFontHighlightSmall)
						box:SetJustifyH("CENTER")
						pixelBoxes[frame] = box
					end
					-- The settings list reuses row frames, so bind this row every time.
					local function Commit()
						local n = tonumber(box:GetText())
						if type(n) == "number" and n == n then
							setting:SetValue(math.floor(Clamp(n, lo, hi, listDefaults[key]) + 0.5))
						else
							box:SetText(tostring(storage[key]))
						end
					end
					box:SetScript("OnEnterPressed", function()
						Commit()
						box:ClearFocus()
					end)
					box:SetScript("OnEscapePressed", function()
						box.reverting = true
						box:SetText(tostring(storage[key]))
						box:ClearFocus()
						box.reverting = false
					end)
					box:SetScript("OnEditFocusLost", function()
						if box.reverting then
							return
						end
						Commit()
					end)
					box:Show()
					if not box:HasFocus() then
						box:SetText(tostring(storage[key]))
					end
				end
				function initializer:Resetter(frame)
					if frame.cbrHandles then
						frame.cbrHandles:Unregister()
					end
					if pixelBoxes[frame] then
						pixelBoxes[frame]:Hide()
					end
				end
				Gate(initializer, storage, enableVar)
				Settings.RegisterInitializer(page, initializer)
			else
				local options = Settings.CreateSliderOptions(lo, hi, 1)
				options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
					return string.format("%.0f", value)
				end)
				initializer = Settings.CreateSliderInitializer(setting, options, tooltip)
				Gate(initializer, storage, enableVar)
				Settings.RegisterInitializer(page, initializer)
			end
			return setting
		end

		local function AddDropdown(var, key, label, tooltip, choices)
			vars[key] = var
			local setting = Settings.RegisterAddOnSetting(
				page,
				var,
				key,
				storage,
				Settings.VarType.String,
				label,
				listDefaults[key]
			)
			Settings.SetOnValueChangedCallback(var, function()
				listObj:Refresh()
			end)
			TrackListSetting(setting, listDefaults, key)
			local initializer = Settings.CreateDropdownInitializer(setting, function()
				local rows = choices
				if type(choices) == "function" then
					rows = choices()
				end
				local container = Settings.CreateControlTextContainer()
				for i = 1, #rows do
					container:Add(rows[i][1], rows[i][2])
				end
				return container:GetData()
			end, tooltip)
			Gate(initializer, storage, enableVar)
			Settings.RegisterInitializer(page, initializer)
			return setting
		end

		local function AddColor(key, label, tooltip)
			local function SetColor(r, g, b)
				local row = storage.colors and storage.colors[key]
				if type(row) ~= "table" then
					row = {}
					storage.colors[key] = row
				end
				row.r = Clamp01(r, 1)
				row.g = Clamp01(g, 1)
				row.b = Clamp01(b, 1)
				listObj:Refresh()
			end
			local function Open()
				local row = storage.colors and storage.colors[key]
				local r = row and row.r or 1
				local g = row and row.g or 1
				local b = row and row.b or 1
				ColorPickerFrame:SetupColorPickerAndShow({
					r = r,
					g = g,
					b = b,
					hasOpacity = false,
					swatchFunc = function()
						SetColor(ColorPickerFrame:GetColorRGB())
					end,
					cancelFunc = function()
						SetColor(r, g, b)
					end,
				})
			end
			local initializer = CreateSettingsButtonInitializer(label, "Choose color", Open, tooltip, true)
			Gate(initializer, storage, enableVar)
			Settings.RegisterInitializer(page, initializer)
		end

		local function OnWatch()
			ns.ApplyWatching()
		end

		local controls = {}
		local enable = ENABLE[kind]
		controls.enabled = AddCheckbox(prefix .. "_ENABLED", "enabled", enable[1], enable[2], OnWatch, false)
		controls.lockPosition = AddCheckbox(prefix .. "_LOCK", "lockPosition", "Lock position", "Drag the area or an edge while this is off. Sample lines show where the text will sit. Type X and Y on the mover or here. Right-click it to lock.", function()
			listObj:ApplyLock()
			if SyncBothLock then
				SyncBothLock()
			end
		end, true)
		listObj.lockSetting = controls.lockPosition
		controls.x = AddPixelBox(prefix .. "_X", "x", "X", "Horizontal offset in pixels. You can also type this on the unlocked mover.", -4000, 4000)
		controls.y = AddPixelBox(prefix .. "_Y", "y", "Y", "Vertical offset in pixels. You can also type this on the unlocked mover.", -4000, 4000)
		listObj.xSetting = controls.x
		listObj.ySetting = controls.y
		if kind == "damage" then
			controls.showMisses = AddCheckbox(prefix .. "_MISSES", "showMisses", "Show misses", "Miss, dodge, parry, block, and similar lines.", OnWatch, true)
		elseif kind == "status" then
			controls.showCombat = AddCheckbox(prefix .. "_COMBAT", "showCombat", "Show combat", "Entering and leaving combat.", OnWatch, true)
		elseif kind == "power" then
			local percentTip = "Percent of your maximum. Off shows the cost itself."
			controls.percentMana = AddCheckbox(prefix .. "_PCT_MANA", "percentMana", "Mana as a percent", percentTip, nil, true)
			controls.percentRage = AddCheckbox(prefix .. "_PCT_RAGE", "percentRage", "Rage as a percent", percentTip, nil, true)
			controls.percentEnergy = AddCheckbox(prefix .. "_PCT_ENERGY", "percentEnergy", "Energy as a percent", percentTip, nil, true)
			controls.percentFocus = AddCheckbox(prefix .. "_PCT_FOCUS", "percentFocus", "Focus as a percent", percentTip, nil, true)
		end
		controls.font = AddDropdown(prefix .. "_FONT", "font", "Font", "The face used for the list. Fonts from other addons appear here when the shared media library is installed.", ns.FontChoices)
		controls.fontSize = AddSlider(prefix .. "_FONT_SIZE", "fontSize", "Font size", "Size of a normal line.", 10, 32, 1)
		if kind ~= "power" then
			controls.critSize = AddSlider(prefix .. "_CRIT_SIZE", "critSize", "Crit size", "Size of a critical line.", 10, 48, 1)
		end
		controls.opacity = AddSlider(prefix .. "_OPACITY", "opacity", "Opacity", "How solid the text is. Lines fade out from this level.", 10, 100, 1)
		controls.fadeTime = AddSlider(prefix .. "_FADE", "fadeTime", "Fade time", "How long a line takes to fade out, in seconds.", 0, 10, 1)
		controls.lines = AddSlider(prefix .. "_LINES", "lines", "Lines shown", "How many lines stay on screen.", 4, 24, 1)
		controls.align = AddDropdown(prefix .. "_ALIGN", "align", "Text align", "Left, center, or right.", ALIGNS)
		controls.grow = AddDropdown(prefix .. "_GROW", "grow", "Grow", "Down puts the newest line at the top. Up puts it at the bottom.", GROWS)
		controls.animate = AddCheckbox(prefix .. "_ANIMATE", "animate", "Animate entry", "A new line fades and slides into place.", function()
			listObj:Refresh()
		end, true)

		for i = 1, #colorRows do
			local row = colorRows[i]
			AddColor(row[1], row[2], row[3])
		end
		return controls, vars
	end

	local damagePage = Settings.RegisterVerticalLayoutSubcategory(category, "Damage")
	local healPage = Settings.RegisterVerticalLayoutSubcategory(category, "Healing")
	local statusPage = Settings.RegisterVerticalLayoutSubcategory(category, "Status")
	local powerPage = Settings.RegisterVerticalLayoutSubcategory(category, "Power")
	local damageControls, damageVars = BuildPage(damagePage, "IT_DMG", ns.db.damage, ns.damageDefaults, ns.damageList, DAMAGE_COLORS, "damage")
	local healControls, healVars = BuildPage(healPage, "IT_HEAL", ns.db.heal, ns.healDefaults, ns.healList, HEAL_COLORS, "heal")
	local statusControls, statusVars = BuildPage(statusPage, "IT_STATUS", ns.db.status, ns.statusDefaults, ns.statusList, STATUS_COLORS, "status")
	local powerControls, powerVars = BuildPage(powerPage, "IT_POWER", ns.db.power, ns.powerDefaults, ns.powerList, POWER_COLORS, "power")

	-- Not saved. A change here sets every list's own copy.
	local damage = ns.db.damage
	local heal = ns.db.heal
	local status = ns.db.status
	local power = ns.db.power
	shared = {
		lockPosition = damage.lockPosition and heal.lockPosition and status.lockPosition and power.lockPosition,
		font = damage.font,
		fontSize = damage.fontSize,
		critSize = damage.critSize,
		opacity = damage.opacity,
		fadeTime = damage.fadeTime,
		lines = damage.lines,
		align = damage.align,
		grow = damage.grow,
		animate = damage.animate,
	}

	-- SetValue writes the saved copy. NotifyUpdate moves a control that is already on screen.
	local function Assign(controls, vars, key)
		local control = controls[key]
		if not control then
			return
		end
		control:SetValue(shared[key])
		Settings.NotifyUpdate(vars[key])
	end

	local function Push(key)
		if applying then
			return
		end
		applying = true
		Assign(damageControls, damageVars, key)
		Assign(healControls, healVars, key)
		Assign(statusControls, statusVars, key)
		Assign(powerControls, powerVars, key)
		applying = false
	end

	SyncBothLock = function()
		if applying or not bothLock then
			return
		end
		applying = true
		shared.lockPosition = ns.db.damage.lockPosition and ns.db.heal.lockPosition and ns.db.status.lockPosition and ns.db.power.lockPosition
		bothLock:SetValue(shared.lockPosition)
		Settings.NotifyUpdate("IT_BOTH_LOCK")
		applying = false
	end

	local function AddSharedSlider(var, key, label, tooltip, lo, hi, step)
		local setting = Settings.RegisterAddOnSetting(
			category,
			var,
			key,
			shared,
			Settings.VarType.Number,
			label,
			ns.damageDefaults[key]
		)
		sharedSettings[key] = setting
		Settings.SetOnValueChangedCallback(var, function()
			shared[key] = math.floor(Clamp(shared[key], lo, hi, ns.damageDefaults[key]) + 0.5)
			Push(key)
		end)
		local options = Settings.CreateSliderOptions(lo, hi, step)
		options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
			return string.format("%.0f", value)
		end)
		Settings.RegisterInitializer(category, Settings.CreateSliderInitializer(setting, options, tooltip))
	end

	local function AddSharedDropdown(var, key, label, tooltip, choices)
		local setting = Settings.RegisterAddOnSetting(
			category,
			var,
			key,
			shared,
			Settings.VarType.String,
			label,
			ns.damageDefaults[key]
		)
		sharedSettings[key] = setting
		Settings.SetOnValueChangedCallback(var, function()
			Push(key)
		end)
		local initializer = Settings.CreateDropdownInitializer(setting, function()
			local rows = choices
			if type(choices) == "function" then
				rows = choices()
			end
			local container = Settings.CreateControlTextContainer()
			for i = 1, #rows do
				container:Add(rows[i][1], rows[i][2])
			end
			return container:GetData()
		end, tooltip)
		Settings.RegisterInitializer(category, initializer)
	end

	local function AddSharedCheckbox(var, key, label, tooltip)
		local setting = Settings.RegisterAddOnSetting(
			category,
			var,
			key,
			shared,
			Settings.VarType.Boolean,
			label,
			ns.damageDefaults[key]
		)
		sharedSettings[key] = setting
		Settings.SetOnValueChangedCallback(var, function()
			Push(key)
		end)
		Settings.RegisterInitializer(category, Settings.CreateCheckboxInitializer(setting, nil, tooltip))
		return setting
	end

	bothLock = AddSharedCheckbox("IT_BOTH_LOCK", "lockPosition", "Lock position", "Locks or unlocks all four lists. Drag any area while this is off. Type X and Y on a list page or on that mover. Right-click an area to lock it.")
	ns.bothLockSetting = bothLock

	AddSharedDropdown("IT_BOTH_FONT", "font", "Font", "Sets the font on all four lists. Fonts from other addons appear here when the shared media library is installed.", ns.FontChoices)
	AddSharedSlider("IT_BOTH_FONT_SIZE", "fontSize", "Font size", "Sets the normal line size on all four lists.", 10, 32, 1)
	AddSharedSlider("IT_BOTH_CRIT_SIZE", "critSize", "Crit size", "Sets the critical line size on the damage, healing, and status lists.", 10, 48, 1)
	AddSharedSlider("IT_BOTH_OPACITY", "opacity", "Opacity", "Sets how solid the text is on all four lists.", 10, 100, 1)
	AddSharedSlider("IT_BOTH_FADE", "fadeTime", "Fade time", "Sets how long a line takes to fade out on all four lists, in seconds.", 0, 10, 1)
	AddSharedSlider("IT_BOTH_LINES", "lines", "Lines shown", "Sets how many lines stay on screen for all four lists.", 4, 24, 1)
	AddSharedDropdown("IT_BOTH_ALIGN", "align", "Text align", "Sets left, center, or right on all four lists.", ALIGNS)
	AddSharedDropdown("IT_BOTH_GROW", "grow", "Grow", "Sets the grow direction on all four lists. Down puts the newest line at the top. Up puts it at the bottom.", GROWS)
	AddSharedCheckbox("IT_BOTH_ANIMATE", "animate", "Animate entry", "A new line fades and slides into place on all four lists.")

	local minimap = Settings.RegisterAddOnSetting(
		category,
		"IT_SHOW_MINIMAP",
		"showMinimapButton",
		ns.db,
		Settings.VarType.Boolean,
		"Minimap button",
		ns.defaults.showMinimapButton
	)
	-- Beside the control's own listener, which is what redraws the row.
	Settings.SetOnValueChangedCallback("IT_SHOW_MINIMAP", function()
		ns.UpdateMinimapButton()
	end)
	Settings.RegisterInitializer(category, Settings.CreateCheckboxInitializer(
		minimap,
		nil,
		"Button on the minimap. Opens settings."
	))

	Settings.RegisterInitializer(category, CreateSettingsButtonInitializer(
		"Reset settings",
		"Reset",
		function()
			ns.ResetAllSettings()
		end,
		"Restore Incoming Text settings to their defaults, including all four lists.",
		true
	))

	ns.AddProfileShareButtons(category)

	Settings.RegisterAddOnCategory(category)

	function ns.ResetAllSettings()
		local db = ns.db
		if not db then
			return
		end
		applying = true
		ns.ResetSettings(db)
		for i = 1, #listSettingRows do
			local row = listSettingRows[i]
			local value = row.defaults[row.key]
			if value ~= nil then
				row.setting:SetValue(value)
			end
		end
		minimap:SetValue(ns.defaults.showMinimapButton)
		for key, setting in pairs(sharedSettings) do
			local value = ns.damageDefaults[key]
			if value ~= nil then
				setting:SetValue(value)
			end
		end
		applying = false
		if ns.ApplyWatching then
			ns.ApplyWatching()
		end
		local lists = { ns.damageList, ns.healList, ns.statusList, ns.powerList }
		for i = 1, #lists do
			local list = lists[i]
			if list and list.Refresh then
				list:Refresh()
			end
		end
		if ns.UpdateMinimapButton then
			ns.UpdateMinimapButton()
		end
		ns.Print("Settings reset.")
	end
end

-- Addon compartment, named by the TOC.
function _G.IncomingText_OnAddonCompartmentClick()
	ns.OpenSettings()
end

function _G.IncomingText_OnAddonCompartmentEnter(_, menuButton)
	GameTooltip:SetOwner(menuButton, "ANCHOR_LEFT")
	GameTooltip:AddLine("Incoming Text")
	GameTooltip:AddLine("Click for settings.", 1, 1, 1)
	GameTooltip:Show()
end

function _G.IncomingText_OnAddonCompartmentLeave()
	GameTooltip:Hide()
end

local function SlashCommand(msg)
	msg = (msg and msg:match("^%s*(.-)%s*$") or ""):lower()
	if msg == "test" then
		ns.ShowTest()
		return
	end
	if msg == "unlock" then
		if not ns.db then
			return
		end
		local locked = ns.db.damage.lockPosition and ns.db.heal.lockPosition and ns.db.status.lockPosition and ns.db.power.lockPosition
		local nextValue = not locked
		if ns.bothLockSetting then
			ns.bothLockSetting:SetValue(nextValue)
		else
			ns.db.damage.lockPosition = nextValue
			ns.db.heal.lockPosition = nextValue
			ns.db.status.lockPosition = nextValue
			ns.db.power.lockPosition = nextValue
			local lists = { ns.damageList, ns.healList, ns.statusList, ns.powerList }
			for i = 1, #lists do
				if lists[i] and lists[i].ApplyLock then
					lists[i]:ApplyLock()
				end
			end
		end
		if nextValue then
			ns.Print("Position locked.")
		else
			ns.Print("Position unlocked. Drag any list or type X and Y. Right-click a mover to lock.")
		end
		return
	end
	if msg == "reset" then
		ns.InitOptions()
		if ns.ResetAllSettings then
			ns.ResetAllSettings()
		end
		return
	end
	if msg == "help" then
		ns.Print("Type /it to open settings. /it unlock toggles the drag areas. /it reset restores defaults. /it test shows sample lines.")
		return
	end
	ns.OpenSettings()
end

_G.SLASH_INCOMINGTEXT1 = "/it"
_G.SLASH_INCOMINGTEXT2 = "/incoming"
_G.SlashCmdList.INCOMINGTEXT = SlashCommand
