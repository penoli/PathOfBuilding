-- Tests for the changes this patched version makes to Path of Building
describe("TestPatchedPoB", function()
	local itemsTab
	before_each(function()
		newBuild()
		for _ = 1, 5000 do
			if not main.uniqueDB.loading then
				break
			end
			runCallback("OnFrame")
		end
		itemsTab = build.itemsTab
	end)

	local function hasSource(control, name)
		for _, source in ipairs(control.list) do
			if (type(source) == "table" and source.label or source) == name then
				return true
			end
		end
		return false
	end

	local function implicitPopupHasVestigial(raw)
		itemsTab:SetDisplayItem(new("Item"):Item(raw))
		require("Modules.AddImplicitPopup").AddImplicitToDisplayItem(itemsTab, itemsTab.displayItem)
		local result = hasSource(main.popups[1].controls.source, "Vestigial")
		main:ClosePopup()
		return result
	end

	it("only offers vestigial implicits on uniques that can drop anywhere", function()
		assert.is_true(implicitPopupHasVestigial(main.uniqueDB.byTitle["maligaro's virtuosity"]:BuildRaw()))
		assert.is_false(implicitPopupHasVestigial(main.uniqueDB.byTitle["shaper's touch"]:BuildRaw()))
		assert.is_false(implicitPopupHasVestigial("Rarity: RARE\nX\nCrusader Gloves\n+79 to maximum Life"))
	end)

	it("corrupts rare items that are given a vestigial implicit", function()
		itemsTab:SetDisplayItem(new("Item"):Item("Rarity: RARE\nX\nCrusader Gloves\n+79 to maximum Life"))
		itemsTab:CorruptDisplayItem()
		local controls = main.popups[1].controls
		for index, source in ipairs(controls.source.list) do
			if source == "Vestigial" then
				controls.source:SetSel(index)
			end
		end
		controls.implicit1:SetSel(2)
		controls.save.onClick()
		local item = new("Item"):Item(itemsTab.displayItem:BuildRaw())
		assert.is_true(item.corrupted)
		assert.is_true(item.vestigial)
	end)

	it("labels 3.30 content without changing its name", function()
		local item = main.uniqueDB.byTitle["veil of flesh"]
		assert.are.equals("(3.30) ", data.patch330.GetItemLabel(item))
		assert.is_nil(item:BuildRaw():find("3.30", 1, true))
	end)

	it("shows that this is the patched version", function()
		assert.is_truthy(main.controls.forkLabel.label():find("Patched", 1, true))
	end)

	it("keeps updating from the patched branch after saving the options", function()
		local devMode, setManifestBranch, saveSettings = launch.devMode, main.SetManifestBranch, main.SaveSettings
		local branch
		launch.devMode = false
		main.SetManifestBranch = function(_, name) branch = name end
		main.SaveSettings = function() end
		main:OpenOptionsPopup()
		local ok, err = pcall(main.popups[1].controls.save.onClick)
		launch.devMode, main.SetManifestBranch, main.SaveSettings = devMode, setManifestBranch, saveSettings
		assert.is_true(ok, err)
		assert.are.equals("patched", branch)
	end)

	it("offers the corrupted implicits of the base on uniques that are crafted like rare items", function()
		for title in pairs(data.rareLikeUniques) do
			local unique = main.uniqueDB.byTitle[title]
			local function getImplicits(raw, source)
				itemsTab:SetDisplayItem(new("Item"):Item(raw))
				itemsTab:CorruptDisplayItem()
				local controls = main.popups[1].controls
				for index, name in ipairs(controls.source.list) do
					if name == source then
						controls.source:SetSel(index)
					end
				end
				local labels = {}
				for _, entry in ipairs(controls.implicit1.list) do
					table.insert(labels, entry.label)
				end
				main:ClosePopup()
				return labels
			end
			for _, source in ipairs({ "Corrupted", "Scourge" }) do
				local expected = getImplicits("Rarity: RARE\nX\n" .. unique.baseName, source)
				assert.are.same(expected, getImplicits(unique:BuildRaw(), source), title .. " " .. source)
				assert.is_true(source == "Scourge" or #expected > 1, title)
			end
		end
	end)

	it("keeps the crafted modifiers of That Which Was Taken when it is corrupted", function()
		itemsTab:SetDisplayItem(new("Item"):Item(main.uniqueDB.byTitle["that which was taken"]:BuildRaw()))
		local item = itemsTab.displayItem
		local modId = next(item.affixes)
		item.prefixes[1].modId = modId
		item:Craft()
		itemsTab:CorruptDisplayItem()
		local controls = main.popups[1].controls
		controls.implicit1:SetSel(2)
		controls.save.onClick()
		item = new("Item"):Item(itemsTab.displayItem:BuildRaw())
		assert.is_true(item.corrupted)
		assert.are.equals(1, #item.implicitModLines)
		assert.are.equals(modId, item.prefixes[1].modId)
		assert.is_true(#item.explicitModLines > 0)
	end)

	it("labels the modifiers of mercenaries, and only those, in the affix lists", function()
		local bases = { "Titan Greaves", "Assassin's Mitts", "Lion Pelt", "Astral Plate", "Leather Belt", "Ruby Ring",
			"Onyx Amulet", "Spike-Point Arrow Quiver", "Thicket Bow", "Imbued Wand", "Maelstrom Staff" }
		local found = {}
		for _, baseName in ipairs(bases) do
			itemsTab:SetDisplayItem(new("Item"):Item("Rarity: RARE\nX\n" .. baseName .. "\nCrafted: true"))
			assert.is_truthy(itemsTab.displayItem.base, baseName)
			for i = 1, itemsTab.displayItem.affixLimit do
				for _, entry in ipairs(itemsTab.controls["displayItemAffix" .. i].list) do
					for _, modId in ipairs(entry.modList or {}) do
						local isMercenary = data.itemMods.Mercenary[modId] ~= nil
						assert.are.equals(isMercenary, entry.label:find("(Mercenary) ", 1, true) == 1, modId)
						found[modId] = isMercenary or nil
					end
				end
			end
		end
		for modId in pairs(data.itemMods.Mercenary) do
			assert.is_true(found[modId], modId)
		end
	end)

	it("doesn't put the mercenary label on the item itself", function()
		itemsTab:SetDisplayItem(new("Item"):Item("Rarity: RARE\nX\nTitan Greaves\nCrafted: true"))
		local control = itemsTab.controls.displayItemAffix1
		for index, entry in ipairs(control.list) do
			if entry.modList and entry.modList[1] == "MercenaryModTravelSkillCrit" then
				control:SetSel(index)
				break
			end
		end
		local raw = itemsTab.displayItem:BuildRaw()
		assert.is_truthy(raw:find("Your Travel Skills Critically Strike once every 3 uses", 1, true))
		assert.is_nil(raw:find("(Mercenary)", 1, true))
	end)
end)
