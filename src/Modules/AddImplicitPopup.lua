local m_max = math.max
local t_insert = table.insert

local M = {}

local function buildModSortList()
	local sortList = { { label = "Default", stat = nil } }
	local sortStats = {}
	for _, entry in ipairs(data.powerStatList) do
		if entry.stat and not entry.ignoreForNodes then
			t_insert(sortList, { label = entry.label, stat = entry.stat })
			sortStats[entry.stat] = entry
		end
	end
	return sortList, sortStats
end

-- Lists the vestigial implicits that can be on the given item
---@param displayItem Item
function M.GetVestigialMods(displayItem)
	local isUnique = displayItem.rarity == "UNIQUE" or displayItem.rarity == "RELIC"
	local titleLower = isUnique and displayItem.title and displayItem.title:lower():gsub("^foulborn ", "")
	local list = {}
	for id, uniqueTitle in pairs(data.vestigialModMappings) do
		local sourceTitleLower = uniqueTitle:lower()
		local altSource = data.vestigialAltSources[id]
		local unique = main.uniqueDB.byTitle[sourceTitleLower]
		if unique
			-- vestigial implicits can only end up on the same item type
			and unique.base.type == displayItem.type
			-- avoid adding the item's own mods as vestigial
			and (titleLower ~= sourceTitleLower or altSource) then
			local mod = copyTable(data.itemMods.Vestigial[id])
			-- quivers can only be vestigial since 3.30
			local isNew = displayItem.type == "Quiver" or data.patch330.uniques[sourceTitleLower]
			t_insert(list, {
				label = data.patch330.GetLabel(isNew) .. colorCodes.VESTIGIAL .. table.concat(mod, "/"),
				mod = mod,
				type = "vestigial",
				uniqueTitle = altSource and uniqueTitle .. ", " .. altSource or uniqueTitle,
				id = id,
			})
		end
	end
	table.sort(list, function(a, b)
		if a.mod.group == b.mod.group then
			return a.id < b.id
		end
		return a.mod.group < b.mod.group
	end)
	return list
end

-- an item can have at most this many synthesis implicits
local maxSynthesisImplicits = 3

-- Returns the line without its values, which is the same for all tiers of a modifier
local function getLineWithoutValues(line)
	return (line:gsub("%(%-?[%d%.]+%-%-?[%d%.]+%)", "#"):gsub("%d+%.?%d*", "#"))
end

-- Returns why the item can't have synthesis implicits, or nil if it can.
-- Fractured items can have them, as synthesised items can be fractured
---@param item Item
---@return string?
function M.GetSynthesisBlockReason(item)
	if item.synthesised then
		return
	end
	if item.rarity == "UNIQUE" or item.rarity == "RELIC" then
		if not data.synthesisImplicits.uniques[item.title and item.title:lower() or ""] then
			return "This unique can't be synthesised"
		end
	end
	for _, influence in ipairs(itemLib.influenceInfo.all) do
		if item[influence.key] then
			return "Influenced items can't be synthesised"
		end
	end
end

-- Removes a synthesis implicit from the item. Without any left it is a normal item again, with the implicits of its base
---@param item Item
---@param index integer index in item.implicitModLines
function M.RemoveSynthesisImplicit(item, index)
	table.remove(item.implicitModLines, index)
	if item.implicitModLines[1] then
		return
	end
	item.synthesised = nil
	local implicitIndex = 1
	for line in (item.base.implicit or ""):gmatch("[^\n]+") do
		t_insert(item.implicitModLines, { line = line, modTags = item.base.implicitModTypes and item.base.implicitModTypes[implicitIndex] or { } })
		implicitIndex = implicitIndex + 1
	end
end

-- Lists the synthesis implicits that can be on the given item, from the lowest to the highest tier
---@param item Item
function M.GetSynthesisMods(item)
	local itemClass = item.base.type
	local subType = item.base.subType
	if itemClass == "Jewel" and (subType == "Charm" or subType == "Timeless") then
		return {}
	elseif itemClass == "Jewel" and subType == "Abyss" then
		itemClass = "Abyss Jewel"
	elseif subType == "Rune Dagger" or subType == "Warstaff" then
		itemClass = subType
	end
	local list = {}
	local seen = {}
	local function addMods(classesByMod, corrupted)
		for id, classes in pairs(classesByMod) do
			if isValueInArray(classes, itemClass) then
				local mod = data.itemMods.Synthesis[id]
				t_insert(list, {
					label = (corrupted and "(Corrupted) " or "") .. table.concat(mod, "/"),
					mod = mod,
					type = "synthesis",
					corrupted = corrupted,
					id = id,
				})
			end
		end
	end
	addMods(data.synthesisImplicits.synthesised, false)
	addMods(data.synthesisImplicits.corrupted, true)
	table.sort(list, function(a, b)
		if a.corrupted ~= b.corrupted then
			return b.corrupted
		elseif a.mod.statOrder[1] ~= b.mod.statOrder[1] then
			return a.mod.statOrder[1] < b.mod.statOrder[1]
		elseif a.mod.level ~= b.mod.level then
			return a.mod.level < b.mod.level
		end
		return a.id < b.id
	end)
	-- some modifiers are in the game more than once, or can come from both synthesising and corrupting
	local result = {}
	for _, listMod in ipairs(list) do
		local text = table.concat(listMod.mod, "/")
		if not seen[text] then
			seen[text] = true
			t_insert(result, listMod)
		end
	end
	return result
end

-- Returns the index of the implicit that is another tier of the given one, if the item is synthesised
local function getSameSynthesisImplicit(item, listMod)
	local text = getLineWithoutValues(listMod.mod[1])
	for index, modLine in ipairs(item.implicitModLines) do
		if getLineWithoutValues(modLine.line) == text then
			return index
		end
	end
end

-- Whether the implicit can be added without having more than the item can have
local function canAddSynthesisImplicit(item, listMod)
	return not item.synthesised or #item.implicitModLines < maxSynthesisImplicits
		or getSameSynthesisImplicit(item, listMod) ~= nil
end

-- Opens the custom Implicit popup
---@param itemsTab ItemsTab
---@param displayItem Item
function M.AddImplicitToDisplayItem(itemsTab, displayItem)
	local controls = {}
	local sourceList = {}
	local modList = {}
	local modGroups = {}
	local sortList, sortStats = buildModSortList()
	if not displayItem then return end
	local titleLower = displayItem.title and displayItem.title:lower():gsub("^foulborn ", "")
	-- these closures should probably be refactored to be outside this function
	-- at some point
	local function setDefaultSortOrder()
		for groupIndex, group in ipairs(modGroups) do
			group.defaultSortOrder = groupIndex
			group.sortValue = nil
		end
		for _, listMods in ipairs(modList) do
			for index, listMod in ipairs(listMods) do
				listMod.defaultSortOrder = index
				listMod.sortValue = nil
				listMod.sortValues = nil
			end
		end
	end
	---Mutates modList to contain mods from the specified source
	---@param sourceId string @The crafting source id to build the list of mods for
	local function buildMods(sourceId)
		wipeTable(modList)
		wipeTable(modGroups)
		local groupIndexes = {}
		if sourceId == "EXARCH" or sourceId == "EATER" then
			for i, mod in pairs(displayItem.affixes) do
				if displayItem:GetModSpawnWeight(mod) > 0 and sourceId:lower() == mod.type:lower() then
					local modLabel = table.concat(mod, "/")
					local group = mod.group:gsub("PinnaclePresence", ""):gsub("UniquePresence", "")
					if not groupIndexes[group] then
						t_insert(modList, {})
						t_insert(modGroups, {
							label = modLabel,
							mod = mod,
							modListIndex = #modList,
							defaultOrder = i,
						})
						groupIndexes[group] = #modGroups
					end
					t_insert(modList[groupIndexes[group]], {
						label = modLabel,
						mod = mod,
						affixType = mod.type,
						type = sourceId:lower(),
						defaultOrder = i,
					})
				end
			end
			table.sort(modGroups, function(a, b)
				local modA = a.mod
				local modB = b.mod
				for i = 1, m_max(#modA, #modB) do
					if not modA[i] then
						return true
					elseif not modB[i] then
						return false
					elseif modA.statOrder[i] ~= modB.statOrder[i] then
						return modA.statOrder[i] < modB.statOrder[i]
					end
				end
				return modA.level > modB.level
			end)
			for i, _ in pairs(modList) do
				table.sort(modList[i], function(a, b)
					local modA = a.mod
					local modB = b.mod
					if modA.group ~= modB.group then
						if modA.group:match("PinnaclePresence") then
							return false
						elseif modB.group:match("PinnaclePresence") then
							return true
						elseif modA.group:match("UniquePresence") then
							return false
						else
							return true
						end
					end
					for j = 1, m_max(#modA, #modB) do
						if not modA[j] then
							return true
						elseif not modB[j] then
							return false
						elseif modA.statOrder[j] ~= modB.statOrder[j] then
							return modA.statOrder[j] < modB.statOrder[j]
						else
							local modAVal = tonumber(a.defaultOrder:match("%d+$"))
							local modBVal = tonumber(b.defaultOrder:match("%d+$"))
							return modAVal < modBVal
						end
					end
					return modA.level > modB.level
				end)
			end
			for i, _ in pairs(modGroups) do
				modGroups[i].label = modList[modGroups[i].modListIndex][1].label:gsub("%([%d%.]+%-[%d%.]+%)", "#"):gsub("[%d%.]+", "#")
			end
		elseif sourceId == "VESTIGIAL" then
			for i, listMod in ipairs(M.GetVestigialMods(displayItem)) do
				listMod.modListIndex = i
				t_insert(modList, { listMod })
				t_insert(modGroups, listMod)
			end
		elseif sourceId == "SYNTHESIS" then
			for _, listMod in ipairs(M.GetSynthesisMods(displayItem)) do
				local groupLabel = getLineWithoutValues(listMod.label)
				local group = groupIndexes[groupLabel]
				if not group then
					t_insert(modList, {})
					group = { label = groupLabel, mod = listMod.mod, type = listMod.type, modListIndex = #modList }
					t_insert(modGroups, group)
					groupIndexes[groupLabel] = group
				end
				t_insert(modList[group.modListIndex], listMod)
			end
		end
		setDefaultSortOrder()
	end
	if (displayItem.rarity ~= "UNIQUE" and displayItem.rarity ~= "RELIC") and (displayItem.type == "Helmet" or displayItem.type == "Body Armour" or displayItem.type == "Gloves" or displayItem.type == "Boots") then
		if displayItem.cleansing then
			t_insert(sourceList, { label = "Searing Exarch", sourceId = "EXARCH" })
		end
		if displayItem.tangle then
			t_insert(sourceList, { label = "Eater of Worlds", sourceId = "EATER" })
		end
	end
	local isUnique = displayItem.rarity == "UNIQUE" or displayItem.rarity == "RELIC"
	-- rare items can only have a vestigial implicit if they are corrupted, so for those it is in the corrupt popup
	if isUnique and data.vestigialUniqueBaseTypes[displayItem.base.type] then
		local displayDBUnique = titleLower and main.uniqueDB.byTitle[titleLower]
		-- the source field should mean that the item comes from a specific
		-- mechanic (e.g. a boss), which usually means it is not in the core drop
		-- pool and so can't be the result of breaking out an enshrouded item
		local canBeVestigial = data.vestigialDropOverrides[titleLower]
		if canBeVestigial == nil then
			canBeVestigial = not (displayDBUnique and displayDBUnique.source)
		end
		if canBeVestigial and not displayItem.foulborn then
			buildMods("VESTIGIAL")
			if modGroups[1] then
				t_insert(sourceList, { label = "Vestigial", sourceId = "VESTIGIAL" })
			end
		end
	end
	t_insert(sourceList, { label = "Custom", sourceId = "CUSTOM" })
	local hasSynthesisMods = M.GetSynthesisMods(displayItem)[1] ~= nil
	local synthesisBlockReason = M.GetSynthesisBlockReason(displayItem)
	if hasSynthesisMods then
		-- always listed, but only the default if the item can have them
		t_insert(sourceList, #sourceList + (synthesisBlockReason and 1 or 0), { label = "Synthesis", sourceId = "SYNTHESIS" })
	end
	buildMods(sourceList[1].sourceId)
	---Applies a candidate listMod to the item, mirroring the mutation addModifier()
	---performs at click-time. Eldritch (exarch/eater) sources replace an existing
	---implicit of the same type when present; other sources append.
	local function applyCandidateMod(item, listMod)
		if listMod.type == "exarch" or listMod.type == "eater" then
			local index
			for i, implicitMod in ipairs(item.implicitModLines) do
				if implicitMod[listMod.type] then
					index = i
					break
				end
			end
			if index then
				for i, line in ipairs(listMod.mod) do
					item.implicitModLines[index + i - 1] = { line = line, modTags = listMod.mod.modTags, [listMod.type] = true }
				end
				return
			end
		elseif listMod.type == "vestigial" then
			item.implicitModLines = {}
		elseif listMod.type == "synthesis" then
			if not item.synthesised then
				-- synthesising an item replaces the implicits of the base
				item.implicitModLines = {}
				item.synthesised = true
			end
			if listMod.corrupted then
				item.corrupted = true
			end
			local index = getSameSynthesisImplicit(item, listMod)
			if index then
				table.remove(item.implicitModLines, index)
			end
		end
		for _, line in ipairs(listMod.mod) do
			local modLine = { line = line, modTags = listMod.mod.modTags }
			if listMod.type then
				modLine[listMod.type] = true
			end
			t_insert(item.implicitModLines, modLine)
		end
	end
	local function getSortValue(listMod, stat, calcFunc, slotName, useFullDPS)
		listMod.sortValues = listMod.sortValues or {}
		if listMod.sortValues[stat] ~= nil then
			return listMod.sortValues[stat]
		end
		local item = new("Item"):Item(displayItem:BuildRaw())
		item.id = displayItem.id
		applyCandidateMod(item, listMod)
		item:BuildAndParseRaw()
		local output = calcFunc({ repSlotName = slotName, repItem = item }, useFullDPS)
		local value = data.powerStatList.GetFromOutput(output, sortStats[stat])
		listMod.sortValues[stat] = value
		return value
	end
	local function applySort(stat, selectFirst)
		if not controls.modSelect or not controls.modGroupSelect or not controls.modGroupSelect:IsShown() then
			return
		end
		local selectedGroup = not selectFirst and modGroups[controls.modGroupSelect.selIndex] or nil
		local selectedMod = not selectFirst and controls.modSelect.list and controls.modSelect.list[controls.modSelect.selIndex] or nil
		if stat then
			-- the slot the item is in, which the tooltips use as well
			local slotName = itemsTab:GetComparisonSlotNameForItem(displayItem, true)
			local calcFunc = itemsTab.build.calcsTab:GetMiscCalculator()
			local useFullDPS = stat == "FullDPS"
			for _, listMods in ipairs(modList) do
				for _, listMod in ipairs(listMods) do
					listMod.sortValue = getSortValue(listMod, stat, calcFunc, slotName, useFullDPS)
				end
				table.sort(listMods, function(a, b)
					if a.sortValue ~= b.sortValue then
						return a.sortValue > b.sortValue
					end
					if a.type == "synthesis" then
						-- the default order has the lowest tier first
						return a.defaultSortOrder > b.defaultSortOrder
					end
					return (a.defaultSortOrder or 0) < (b.defaultSortOrder or 0)
				end)
			end
			for _, group in ipairs(modGroups) do
				local best
				for _, listMod in ipairs(modList[group.modListIndex] or {}) do
					if not best or listMod.sortValue > best then
						best = listMod.sortValue
					end
				end
				group.sortValue = best or 0
			end
			table.sort(modGroups, function(a, b)
				if a.sortValue ~= b.sortValue then
					return a.sortValue > b.sortValue
				end
				return (a.defaultSortOrder or 0) < (b.defaultSortOrder or 0)
			end)
		else
			for _, listMods in ipairs(modList) do
				table.sort(listMods, function(a, b)
					return (a.defaultSortOrder or 0) < (b.defaultSortOrder or 0)
				end)
			end
			table.sort(modGroups, function(a, b)
				return (a.defaultSortOrder or 0) < (b.defaultSortOrder or 0)
			end)
		end
		controls.modGroupSelect:UpdateSearch()
		if selectedGroup then
			for index, group in ipairs(modGroups) do
				if group == selectedGroup then
					controls.modGroupSelect.selIndex = index
					break
				end
			end
		else
			controls.modGroupSelect:SetSel(1, true)
		end
		controls.modSelect.list = modList[modGroups[controls.modGroupSelect.selIndex].modListIndex]
		controls.modSelect:UpdateSearch()
		if selectedMod then
			for index, listMod in ipairs(controls.modSelect.list) do
				if listMod == selectedMod then
					controls.modSelect.selIndex = index
					break
				end
			end
		else
			controls.modSelect:SetSel(1, true)
		end
	end
	local function addModifier()
		local item = new("Item"):Item(displayItem:BuildRaw())
		item.id = displayItem.id
		local sourceId = sourceList[controls.source.selIndex].sourceId
		if sourceId == "CUSTOM" then
			if controls.custom.buf:match("%S") then
				t_insert(item.implicitModLines, { line = controls.custom.buf, custom = true })
			end
		else
			applyCandidateMod(item, modList[modGroups[controls.modGroupSelect.selIndex].modListIndex][controls.modSelect.selIndex])
		end
		item:BuildAndParseRaw()
		return item
	end
	local function getSelectedMod()
		return modList[modGroups[controls.modGroupSelect.selIndex].modListIndex][controls.modSelect.selIndex]
	end
	-- Shows what the item gains from the synthesis implicit, compared to its current implicits
	local function addSynthesisComparison(tooltip, listMod)
		if synthesisBlockReason or not canAddSynthesisImplicit(displayItem, listMod) then
			return
		end
		local item = new("Item"):Item(displayItem:BuildRaw())
		item.id = displayItem.id
		applyCandidateMod(item, listMod)
		item:BuildAndParseRaw()
		local slotName = itemsTab:GetComparisonSlotNameForItem(displayItem, true)
		local calcFunc = itemsTab.build.calcsTab:GetMiscCalculator()
		local outputBase = calcFunc({ repSlotName = slotName, repItem = displayItem })
		local outputNew = calcFunc({ repSlotName = slotName, repItem = item })
		itemsTab.build:AddStatComparesToTooltip(tooltip, outputBase, outputNew, "\nAdding this mod will give: ")
	end
	controls.sourceLabel = new("LabelControl"):LabelControl({ "TOPRIGHT", nil, "TOPLEFT" }, { 95, 20, 0, 16 }, "^7Source:")
	controls.source = new("DropDownControl"):DropDownControl({ "TOPLEFT", nil, "TOPLEFT" }, { 100, 20, 150, 18 }, sourceList, function(index, value)
		if value.sourceId ~= "CUSTOM" then
			controls.modSelectLabel.y = 70
			buildMods(value.sourceId)
			controls.modGroupSelect:SetSel(1)
			controls.modSelect.list = modList[modGroups[1].modListIndex]
			controls.modSelect:SetSel(1)
			if controls.sort then
				applySort(controls.sort.list[controls.sort.selIndex].stat, true)
			end
		else
			controls.modSelectLabel.y = 45
		end
	end)
	controls.source.enabled = #sourceList > 1
	controls.sortLabel = new("LabelControl"):LabelControl({ "TOPRIGHT", nil, "TOPLEFT" }, { 350, 20, 0, 16 }, "^7Sort by:")
	controls.sortLabel.shown = function()
		return sourceList[controls.source.selIndex].sourceId ~= "CUSTOM"
	end
	controls.sort = new("DropDownControl"):DropDownControl({ "TOPLEFT", nil, "TOPLEFT" }, { 355, 20, 240, 18 }, sortList, function(index, value)
		applySort(value.stat, true)
	end)
	controls.sort.shown = function()
		return sourceList[controls.source.selIndex].sourceId ~= "CUSTOM"
	end
	controls.modGroupSelectLabel = new("LabelControl"):LabelControl({ "TOPRIGHT", nil, "TOPLEFT" }, { 95, 45, 0, 16 }, function()
		if controls.modSelect:IsShown() then
			return "^7Type:"
		else
			return "^7Modifier:"
		end
	end)
	controls.modGroupSelect = new("DropDownControl"):DropDownControl({ "TOPLEFT", nil, "TOPLEFT" }, { 100, 45, 600, 18 }, modGroups, function(index, value)
		controls.modSelect.list = modList[value.modListIndex]
		controls.modSelect:SetSel(1)
	end)
	controls.modGroupSelectLabel.shown = function()
		if sourceList[controls.source.selIndex].sourceId == "CUSTOM" then
			controls.modSelectLabel.y = 45
		end
		return sourceList[controls.source.selIndex].sourceId ~= "CUSTOM"
	end
	controls.modGroupSelect.shown = function()
		return sourceList[controls.source.selIndex].sourceId ~= "CUSTOM"
	end
	controls.modGroupSelect.tooltipFunc = function(tooltip, mode, index, value)
		tooltip:Clear()
		if mode ~= "OUT" and value then
			for _, line in ipairs(value.mod) do
				tooltip:AddLine(16, "^7" .. line)
			end
			if value.uniqueTitle then
				tooltip:AddLine(16, "^7Source: " .. colorCodes.UNIQUE .. value.uniqueTitle .. "^7")
			end
			if value.type == "synthesis" then
				addSynthesisComparison(tooltip, modList[value.modListIndex][1])
			else
				itemsTab:AddModComparisonTooltip(tooltip, value.mod, value.type == "vestigial")
			end
		end
	end
	controls.modSelectLabel = new("LabelControl"):LabelControl({ "TOPRIGHT", nil, "TOPLEFT" }, { 95, 70, 0, 16 }, "^7Modifier:")
	controls.modSelect = new("DropDownControl"):DropDownControl({ "TOPLEFT", nil, "TOPLEFT" }, { 100, 70, 600, 18 }, sourceList[controls.source.selIndex].sourceId ~= "CUSTOM" and modList[modGroups[1].modListIndex] or {})
	local modSelectHidden = {
		CUSTOM = true,
		-- vestigial implicits aren't grouped together, and the type selector
		-- will act as the mod selector
		VESTIGIAL = true
	}
	controls.modSelect.shown = function()
		return not modSelectHidden[sourceList[controls.source.selIndex].sourceId]
	end
	controls.modSelectLabel.shown = controls.modSelect.shown
	controls.modSelect.tooltipFunc = function(tooltip, mode, index, value)
		tooltip:Clear()
		if mode ~= "OUT" and value then
			for _, line in ipairs(value.mod) do
				tooltip:AddLine(16, "^7" .. line)
			end
			if value.uniqueTitle then
				tooltip:AddLine(16, "^7Source: " .. colorCodes.UNIQUE .. value.uniqueTitle .. "^7")
			end
			if value.type == "synthesis" then
				addSynthesisComparison(tooltip, value)
			else
				itemsTab:AddModComparisonTooltip(tooltip, value.mod)
			end
		end
	end
	controls.custom = new("EditControl"):EditControl({ "TOPLEFT", nil, "TOPLEFT" }, { 100, 45, 440, 18 })
	controls.custom.shown = function()
		return sourceList[controls.source.selIndex].sourceId == "CUSTOM"
	end
	controls.save = new("ButtonControl"):ButtonControl({ "BOTTOMRIGHT", nil, "BOTTOM" }, { -4, -8, 80, 20 }, "Add", function()
		itemsTab:SetDisplayItem(addModifier())
		main:ClosePopup()
	end)
	controls.save.enabled = function()
		return sourceList[controls.source.selIndex].sourceId ~= "SYNTHESIS"
			or not synthesisBlockReason and canAddSynthesisImplicit(displayItem, getSelectedMod())
	end
	-- Says why the button is disabled
	controls.blockReason = new("LabelControl"):LabelControl({ "BOTTOMLEFT", nil, "BOTTOMLEFT" }, { 10, -10, 0, 14 }, function()
		return colorCodes.NEGATIVE .. (synthesisBlockReason or "Already has " .. maxSynthesisImplicits .. " synthesis implicits")
	end)
	controls.blockReason.shown = function()
		return not controls.save:IsEnabled()
	end
	controls.save.tooltipFunc = function(tooltip)
		tooltip:Clear()
		if not controls.save:IsEnabled() then
			return
		end
		itemsTab:AddItemTooltip(tooltip, addModifier())
	end
	controls.close = new("ButtonControl"):ButtonControl({ "BOTTOMLEFT", nil, "BOTTOM" }, { 4, -8, 80, 20 }, "Cancel", function()
		main:ClosePopup()
	end)
	local popupHeight = 130
	if not controls.modSelect.shown() and not hasSynthesisMods then
		popupHeight = popupHeight - 20
	end
	main:OpenPopup(710, popupHeight, "Add Implicit to Item", controls, "save", sourceList[controls.source.selIndex].sourceId == "CUSTOM" and "custom")
end

return M
