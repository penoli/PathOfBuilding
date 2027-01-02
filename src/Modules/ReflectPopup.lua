-- Path of Building
--
-- Module: Reflect Popup
-- Popup for using a Reflecting Mist on a rare ring or amulet.
--
local ipairs = ipairs
local t_insert = table.insert
local s_format = string.format

local M = {
	-- One multiplier is rolled for the whole item
	multipliers = { min = 1.3, max = 1.6, step = 0.01, format = "%.2fx" },
	-- Before 3.29.0
	legacyMultipliers = { min = 1.5, max = 2.1, step = 0.025, format = "%.3fx" },
}

---@param item Item
---@return boolean
function M.IsReflectableType(item)
	return item.rarity == "RARE" and (item.type == "Ring" or item.type == "Amulet")
end

-- Returns the explicit lines that a Reflecting Mist changes, as indexes into item.explicitModLines
---@param item Item
---@return number[]
function M.GetReflectableLines(item)
	local indexes = { }
	for i, modLine in ipairs(item.explicitModLines) do
		if not modLine.disabled and itemLib.canReflectModLine(modLine) then
			t_insert(indexes, i)
		end
	end
	return indexes
end

-- Returns why the item can't be reflected, or nil if it can
---@param item Item
---@return string?
function M.GetBlockReason(item)
	if item.mirrored then
		return "Mirrored items can't be reflected"
	elseif item.corrupted then
		return "Corrupted items can't be reflected"
	elseif item.synthesised then
		return "Synthesised items can't be reflected"
	elseif item.veiled then
		return "Veiled items can't be reflected"
	end
	for _, influence in ipairs(itemLib.influenceInfo.default) do
		if item[influence.key] then
			return "Influenced items can't be reflected"
		end
	end
	if not M.GetReflectableLines(item)[1] then
		return "This item has no modifiers with values to reflect"
	end
end

-- Returns one half of the reflected item
---@param sourceItem Item
---@param multiplier number
---@param negated table<number, boolean> indexes into explicitModLines of the modifiers that are negative
---@return Item
function M.ReflectItem(sourceItem, multiplier, negated)
	local sourceRaw = sourceItem:BuildRaw()
	local item = new("Item"):Item(sourceRaw)
	item.id = sourceItem.id
	local canReflect = { }
	for _, i in ipairs(M.GetReflectableLines(item)) do
		canReflect[i] = true
	end
	for i, modLine in ipairs(item.explicitModLines) do
		-- The new values include catalysts and modifier magnitudes, and a mirrored item can't be changed
		-- anymore, so nothing else may scale them
		modLine.line = canReflect[i] and itemLib.reflectModLine(modLine, multiplier, negated[i])
			or itemLib.reflectModLine(modLine, 1)
		modLine.range = nil
		modLine.corruptedRange = nil
		modLine.unscalable = true
	end
	-- The affixes would otherwise replace the reflected lines
	item.crafted = false
	item.mirrored = true
	item.reflectSource = sourceRaw
	item:BuildAndParseRaw()
	return item
end

-- Returns the item as it was before it was reflected, or nil if that isn't known
---@param item Item
---@return Item?
function M.UndoReflect(item)
	if not item.reflectSource then
		return
	end
	local sourceItem = new("Item"):Item(item.reflectSource)
	if not sourceItem.base then
		return
	end
	sourceItem.id = item.id
	return sourceItem
end

-- Opens the popup for reflecting the item
---@param itemsTab ItemsTab
---@param displayItem Item
function M.OpenPopup(itemsTab, displayItem)
	local controls = { }
	local multipliers = M.multipliers
	local multiplier
	local negated = { }
	local lineIndexes = M.GetReflectableLines(displayItem)

	local function setMultiplier(val)
		local steps = round((multipliers.max - multipliers.min) * val / multipliers.step)
		multiplier = round(multipliers.min + steps * multipliers.step, 3)
	end
	local function setNegated(index, state)
		-- The lines of one modifier are always negated together
		local modGroup = displayItem.explicitModLines[index].modGroup
		for row, otherIndex in ipairs(lineIndexes) do
			if otherIndex == index or modGroup and displayItem.explicitModLines[otherIndex].modGroup == modGroup then
				negated[otherIndex] = state
				controls["negative" .. row].state = state
			end
		end
	end

	controls.multiplierLabel = new("LabelControl"):LabelControl({ "TOPLEFT", nil, "TOPLEFT" }, { 10, 22, 0, 16 }, function()
		return "^7Multiplier: " .. s_format(multipliers.format, multiplier)
	end)
	controls.multiplier = new("SliderControl"):SliderControl({ "TOPLEFT", nil, "TOPLEFT" }, { 140, 20, 200, 20 }, setMultiplier)
	controls.multiplier.val = 0.5
	controls.multiplier.tooltipText = function()
		return s_format("A Reflecting Mist rolls one multiplier from %.1fx to %.1fx for all explicit modifiers", multipliers.min, multipliers.max)
	end
	setMultiplier(0.5)
	controls.swap = new("ButtonControl"):ButtonControl({ "TOPLEFT", nil, "TOPLEFT" }, { 350, 20, 150, 20 }, "Show Other Half", function()
		for row, index in ipairs(lineIndexes) do
			negated[index] = not negated[index]
			controls["negative" .. row].state = negated[index]
		end
	end)
	controls.legacy = new("CheckBoxControl"):CheckBoxControl({ "TOPLEFT", nil, "TOPLEFT" }, { 600, 20, 20 }, "^7Legacy:", function(state)
		multipliers = state and M.legacyMultipliers or M.multipliers
		setMultiplier(controls.multiplier.val)
	end, s_format("Use the multipliers from before 3.29.0, which were %.1fx to %.1fx", M.legacyMultipliers.min, M.legacyMultipliers.max), false)
	controls.swap.tooltipText = "Modifiers that are negative on one half are positive on the other"
	controls.negativeLabel = new("LabelControl"):LabelControl({ "TOPLEFT", nil, "TOPLEFT" }, { 10, 48, 0, 14 }, "^7Tick the modifiers that are negative:")
	for row, index in ipairs(lineIndexes) do
		local modLine = displayItem.explicitModLines[index]
		negated[index] = false
		local checkBox = new("CheckBoxControl"):CheckBoxControl({ "TOPLEFT", nil, "TOPLEFT" }, { 10, 46 + row * 22, 18 }, nil, function(state)
			setNegated(index, state)
		end, nil, false)
		controls["negative" .. row] = checkBox
		controls["line" .. row] = new("LabelControl"):LabelControl({ "LEFT", checkBox, "RIGHT" }, { 6, 0, 0, 16 }, function()
			local line = itemLib.reflectModLine(modLine, multiplier, negated[index])
			return (negated[index] and colorCodes.NEGATIVE or colorCodes.MAGIC) .. line:gsub("\n", " ")
		end)
	end
	controls.save = new("ButtonControl"):ButtonControl({ "BOTTOMRIGHT", nil, "BOTTOM" }, { -4, -8, 80, 20 }, "Reflect", function()
		itemsTab:SetDisplayItem(M.ReflectItem(displayItem, multiplier, negated))
		main:ClosePopup()
	end)
	controls.save.tooltipFunc = function(tooltip)
		tooltip:Clear()
		itemsTab:AddItemTooltip(tooltip, M.ReflectItem(displayItem, multiplier, negated))
	end
	controls.close = new("ButtonControl"):ButtonControl({ "BOTTOMLEFT", nil, "BOTTOM" }, { 4, -8, 80, 20 }, "Cancel", function()
		main:ClosePopup()
	end)
	main:OpenPopup(640, 106 + #lineIndexes * 22, "Use Reflecting Mist", controls, "save")
end

return M
