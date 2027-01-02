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

	describe("synthesis implicits", function()
		local addImplicit = require("Modules.AddImplicitPopup")

		local function openPopup(raw)
			itemsTab:SetDisplayItem(new("Item"):Item(raw))
			addImplicit.AddImplicitToDisplayItem(itemsTab, itemsTab.displayItem)
			return main.popups[1].controls
		end

		local function selectSource(controls, name)
			for index, source in ipairs(controls.source.list) do
				if source.label == name then
					controls.source:SetSel(index)
					return true
				end
			end
			return false
		end

		-- returns whether a synthesis implicit can be added, and the reason that is shown if not
		local function offersSynthesis(raw)
			local controls = openPopup(raw)
			assert.is_true(selectSource(controls, "Synthesis"))
			local offered = controls.save:IsEnabled()
			assert.are.equals(not offered, controls.blockReason:IsShown())
			local reason = not offered and controls.blockReason.label() or nil
			main:ClosePopup()
			return offered, reason
		end

		-- selects a modifier by the text of one of its tiers
		local function selectMod(controls, text)
			assert.is_true(selectSource(controls, "Synthesis"))
			for groupIndex, group in ipairs(controls.modGroupSelect.list) do
				controls.modGroupSelect:SetSel(groupIndex)
				for modIndex, listMod in ipairs(controls.modSelect.list) do
					if listMod.label == text then
						controls.modSelect:SetSel(modIndex)
						return
					end
				end
			end
			error("not found: " .. text)
		end

		local function addMod(raw, text)
			local controls = openPopup(raw)
			selectMod(controls, text)
			assert.is_true(controls.save:IsEnabled())
			controls.save.onClick()
			return itemsTab.displayItem
		end

		local function hasMod(baseName, text)
			for _, listMod in ipairs(addImplicit.GetSynthesisMods(new("Item"):Item("Rarity: RARE\nX\n" .. baseName))) do
				if listMod.label == text then
					return true
				end
			end
			return false
		end

		it("only uses modifiers and item classes that exist", function()
			local itemClasses = { ["Abyss Jewel"] = true }
			for _, base in pairs(data.itemBases) do
				itemClasses[base.type] = true
				itemClasses[base.subType or base.type] = true
			end
			for _, list in ipairs({ "synthesised", "corrupted" }) do
				for id, classes in pairs(data.synthesisImplicits[list]) do
					assert.is_truthy(data.itemMods.Synthesis[id], id)
					for _, itemClass in ipairs(classes) do
						assert.is_true(itemClasses[itemClass], itemClass)
					end
				end
			end
			for title in pairs(data.synthesisImplicits.uniques) do
				assert.is_truthy(main.uniqueDB.byTitle[title], title)
			end
		end)

		it("has modifiers for every kind of equipment, and only its own", function()
			for _, baseName in ipairs({ "Onyx Amulet", "Leather Belt", "Ruby Ring", "Spike-Point Arrow Quiver", "Assassin's Mitts",
				"Titan Greaves", "Lion Pelt", "Astral Plate", "Titanium Spirit Shield", "Thicket Bow", "Imbued Wand", "Maelstrom Staff",
				"Void Sceptre", "Cobalt Jewel", "Searching Eye Jewel" }) do
				assert.is_true(#addImplicit.GetSynthesisMods(new("Item"):Item("Rarity: RARE\nX\n" .. baseName)) > 100, baseName)
			end
			assert.is_true(hasMod("Titan Greaves", "(5-6)% increased Movement Speed"))
			assert.is_false(hasMod("Assassin's Mitts", "(5-6)% increased Movement Speed"))
			assert.is_true(hasMod("Titan Greaves", "+(8-10) to maximum Life"))
			assert.is_false(hasMod("Ruby Ring", "+(8-10) to maximum Life"))
			assert.is_true(hasMod("Cobalt Jewel", "+(3-4) to maximum Life"))
			assert.is_false(hasMod("Titan Greaves", "+(3-4) to maximum Life"))
			-- cluster jewels have the same ones as other jewels
			assert.are.same(addImplicit.GetSynthesisMods(new("Item"):Item("Rarity: RARE\nX\nCobalt Jewel")),
				addImplicit.GetSynthesisMods(new("Item"):Item("Rarity: RARE\nX\nLarge Cluster Jewel")))
		end)

		it("is only offered on items that can be synthesised", function()
			assert.is_true(offersSynthesis("Rarity: RARE\nX\nTitan Greaves"))
			for _, influence in ipairs({ "Shaper Item", "Searing Exarch Item" }) do
				local offered, reason = offersSynthesis("Rarity: RARE\nX\nTitan Greaves\n" .. influence)
				assert.is_false(offered)
				assert.is_truthy(reason:find("Influenced", 1, true))
			end
			assert.is_true(offersSynthesis(main.uniqueDB.byTitle["nebulis"]:BuildRaw()))
			assert.is_false(offersSynthesis(main.uniqueDB.byTitle["headhunter"]:BuildRaw()))
		end)

		it("can be added to fractured items", function()
			local item = addMod("Rarity: RARE\nX\nTitan Greaves\nImplicits: 0\n{fractured}+85 to maximum Life", "+(9-11) to Strength")
			item = new("Item"):Item(item:BuildRaw())
			assert.is_true(item.synthesised)
			assert.are.equals(1, #item.implicitModLines)
			assert.is_true(item.explicitModLines[1].fractured)
		end)

		it("replaces the implicit of the base, and allows three different modifiers", function()
			local item = addMod("Rarity: RARE\nX\nRuby Ring\nImplicits: 1\n+25% to Fire Resistance", "+(9-11) to Strength")
			assert.is_true(item.synthesised)
			assert.are.equals(1, #item.implicitModLines)
			-- another tier replaces the first one
			item = addMod(item:BuildRaw(), "+(12-14) to Strength")
			assert.are.equals(1, #item.implicitModLines)
			assert.is_truthy(item.implicitModLines[1].line:find("(12-14) to Strength", 1, true))
			item = addMod(item:BuildRaw(), "+(9-11) to Dexterity")
			item = addMod(item:BuildRaw(), "+(9-11) to Intelligence")
			assert.are.equals(3, #item.implicitModLines)
			local controls = openPopup(item:BuildRaw())
			selectMod(controls, "+(12-14) to Intelligence")
			assert.is_true(controls.save:IsEnabled())
			selectMod(controls, "(10-11)% increased Damage")
			assert.is_false(controls.save:IsEnabled())
			main:ClosePopup()
		end)

		it("keeps the enchantments of cluster jewels", function()
			for _, baseName in ipairs({ "Small Cluster Jewel", "Medium Cluster Jewel", "Large Cluster Jewel" }) do
				local jewel = data.clusterJewels.jewels[baseName]
				local skillId = next(jewel.skills)
				itemsTab:SetDisplayItem(new("Item"):Item("Rarity: RARE\nX\n" .. baseName .. "\nCrafted: true\nCluster Jewel Skill: " .. skillId
					.. "\nCluster Jewel Node Count: " .. jewel.maxNodes))
				local before = itemsTab.displayItem
				assert.is_true(#before.enchantModLines > 0, baseName)
				local item = addMod(before:BuildRaw(), "+(3-4) to maximum Life")
				item = addMod(item:BuildRaw(), "+(5-6) to maximum Life")
				item = new("Item"):Item(item:BuildRaw())
				assert.is_true(item.synthesised)
				assert.are.equals(1, #item.implicitModLines)
				assert.are.equals(#before.enchantModLines, #item.enchantModLines)
				for index, modLine in ipairs(before.enchantModLines) do
					assert.are.equals(modLine.line, item.enchantModLines[index].line)
				end
				assert.are.equals(skillId, item.clusterJewelSkill)
				assert.are.equals(jewel.maxNodes, item.clusterJewelNodeCount)
				assert.are.same(before.jewelData.clusterJewelSkill, item.jewelData.clusterJewelSkill)
				assert.is_truthy(item.jewelData.clusterJewelValid, baseName)
			end
		end)

		describe("sorting", function()
			local function sortBy(controls, stat)
				assert.is_true(selectSource(controls, "Synthesis"))
				for index, sort in ipairs(controls.sort.list) do
					if sort.stat == stat then
						controls.sort:SetSel(index)
						return controls.modGroupSelect.list, controls.modSelect.list
					end
				end
				error("not found: " .. stat)
			end

			local function equip(raw, slotName)
				local item = new("Item"):Item(raw)
				itemsTab:AddItem(item, true)
				itemsTab.slots[slotName]:SetSelItemId(item.id)
				build.buildFlag = true
				runCallback("OnFrame")
				return item
			end

			local function openEquipped(item)
				local copy = new("Item"):Item(item:BuildRaw())
				copy.id = item.id
				itemsTab:SetDisplayItem(copy)
				addImplicit.AddImplicitToDisplayItem(itemsTab, itemsTab.displayItem)
				return main.popups[1].controls
			end

			it("uses the slot the item is in", function()
				equip("Rarity: RARE\nA\nCoral Ring\nImplicits: 0\n+500 to maximum Life", "Ring 1")
				local ring = equip("Rarity: RARE\nB\nRuby Ring\nImplicits: 0\n+10 to maximum Mana", "Ring 2")
				local groups = sortBy(openEquipped(ring), "Life")
				-- the life of the other ring still counts
				assert.is_true(groups[1].sortValue > build.calcsTab.mainOutput.Life)
				main:ClosePopup()
			end)

			it("works for jewels, with and without an empty socket", function()
				local slot
				for _, jewelSlot in ipairs(itemsTab.orderedSlots) do
					local node = jewelSlot.nodeId and build.spec.nodes[jewelSlot.nodeId]
					if node and node.path and not node.expansionJewel and not node.charmSocket then
						build.spec:AllocNode(node)
						slot = jewelSlot
						break
					end
				end
				build.buildFlag = true
				runCallback("OnFrame")
				for _ = 1, 2 do
					local groups, mods = sortBy(openPopup("Rarity: RARE\nX\nCobalt Jewel"), "Life")
					assert.is_true(groups[1].sortValue > groups[#groups].sortValue)
					assert.are.equals("+(5-6) to maximum Life", mods[1].label)
					main:ClosePopup()
					equip("Rarity: RARE\nY\nCrimson Jewel", slot.slotName)
				end
			end)

			it("lists the highest tier first if the tiers are worth the same", function()
				local controls = openPopup("Rarity: RARE\nX\nTitan Greaves")
				sortBy(controls, "Life")
				for index, group in ipairs(controls.modGroupSelect.list) do
					if group.label == "+# to maximum Mana" then
						controls.modGroupSelect:SetSel(index)
						assert.are.equals("+(25-30) to maximum Mana", controls.modSelect.list[1].label)
						main:ClosePopup()
						return
					end
				end
				error("not found")
			end)
		end)

		describe("removing", function()
			-- returns how many lines have a remove button
			local function countRemovable()
				local count = 0
				while itemsTab.controls["displayItemCustomModifierRemove" .. count + 1] and itemsTab.controls["displayItemCustomModifierRemove" .. count + 1]:IsShown() do
					count = count + 1
				end
				return count
			end

			it("has a button for each implicit, and gives back the implicit of the base after the last", function()
				addMod("Rarity: RARE\nX\nCoral Ring\nImplicits: 1\n+(20-30) to maximum Life\n{crafted}+20 to Strength", "+(9-11) to Strength")
				addMod(itemsTab.displayItem:BuildRaw(), "+(9-11) to Dexterity")
				itemsTab.displayItem.id = 7
				assert.are.equals(3, countRemovable())

				itemsTab.controls.displayItemCustomModifierRemove1.onClick()
				local item = itemsTab.displayItem
				assert.are.equals(1, #item.implicitModLines)
				assert.is_truthy(item.implicitModLines[1].line:find("to Dexterity", 1, true))
				assert.is_true(item.synthesised)
				assert.are.equals(7, item.id)
				assert.are.equals(2, countRemovable())

				itemsTab.controls.displayItemCustomModifierRemove1.onClick()
				item = itemsTab.displayItem
				assert.is_falsy(item.synthesised)
				assert.are.equals(1, #item.implicitModLines)
				assert.are.equals("+(20-30) to maximum Life", item.implicitModLines[1].line)
				assert.is_truthy(item.implicitModLines[1].range)
				-- the crafted modifier is still there, and can still be removed
				assert.are.equals(1, countRemovable())
				itemsTab.controls.displayItemCustomModifierRemove1.onClick()
				assert.are.equals(0, #itemsTab.displayItem.explicitModLines)
			end)

			it("works for items from the game, uniques and cluster jewels", function()
				itemsTab:SetDisplayItem(new("Item"):Item("Rarity: RARE\nX\nTitan Greaves\nSynthesised Item\nImplicits: 1\n+10 to Strength\n+20 to maximum Life"))
				assert.are.equals(1, countRemovable())
				itemsTab.controls.displayItemCustomModifierRemove1.onClick()
				assert.are.equals(0, #itemsTab.displayItem.implicitModLines)
				assert.are.equals(1, #itemsTab.displayItem.explicitModLines)

				addMod(main.uniqueDB.byTitle["storm's gift"]:BuildRaw(), "+(9-11) to Strength")
				local explicitCount = #itemsTab.displayItem.explicitModLines
				assert.are.equals(1, countRemovable())
				assert.is_true(itemsTab.controls.displayItemSectionCustom:GetProperty("height") >= 22)
				itemsTab.controls.displayItemCustomModifierRemove1.onClick()
				assert.are.equals(0, countRemovable())
				assert.are.equals(explicitCount, #itemsTab.displayItem.explicitModLines)

				local jewel = data.clusterJewels.jewels["Large Cluster Jewel"]
				itemsTab:SetDisplayItem(new("Item"):Item("Rarity: RARE\nX\nLarge Cluster Jewel\nCrafted: true\nCluster Jewel Skill: "
					.. next(jewel.skills) .. "\nCluster Jewel Node Count: 8"))
				local before = itemsTab.displayItem:BuildRaw()
				addMod(before, "+(3-4) to maximum Life")
				itemsTab.controls.displayItemCustomModifierRemove1.onClick()
				assert.are.equals(before, itemsTab.displayItem:BuildRaw())
			end)

			it("isn't there for the implicits of other items", function()
				itemsTab:SetDisplayItem(new("Item"):Item("Rarity: RARE\nX\nCoral Ring\nImplicits: 1\n+25 to maximum Life"))
				assert.are.equals(0, countRemovable())
			end)
		end)

		it("keeps items synthesised when they are saved", function()
			local item = new("Item"):Item(new("Item"):Item("Rarity: RARE\nX\nRuby Ring\nSynthesised Item"):BuildRaw())
			assert.is_true(item.synthesised)
		end)
	end)

	describe("ring enchantments", function()
		local ring = "Rarity: RARE\nX\nCoral Ring\nImplicits: 1\n+25 to maximum Life\n{crafted}+20 to Strength"

		local function openPopup(raw)
			itemsTab:SetDisplayItem(new("Item"):Item(raw))
			assert.is_truthy(itemsTab.controls.displayItemEnchant:IsShown())
			itemsTab.controls.displayItemEnchant.onClick()
			return main.popups[1].controls
		end

		local function select(controls, text)
			for index, entry in ipairs(controls.enchantment.list) do
				if entry.line == text then
					controls.enchantment:SetSel(index)
					return entry
				end
			end
			error("not found: " .. text)
		end

		it("has one for every pair of oils", function()
			local seen = {}
			local count = 0
			for _, line in ipairs(data.enchantments.Ring.BLIGHT) do
				local oils = copyTable(data.ringEnchantmentOils[line])
				table.sort(oils)
				local pair = table.concat(oils, " ")
				assert.is_nil(seen[pair], pair)
				seen[pair] = true
				count = count + 1
			end
			-- 13 oils
			assert.are.equals(13 * 14 / 2, count)
		end)

		it("can be added, replaced and removed without changing the rest of the ring", function()
			local before = new("Item"):Item(ring):BuildRaw()
			local controls = openPopup(ring)
			assert.is_false(controls.sort:IsShown())
			local entry = select(controls, "Your Meteor Towers always Stun")
			assert.is_truthy(entry.label:find("Crimson + Crimson", 1, true))
			controls.save.onClick()
			assert.are.equals("Your Meteor Towers always Stun", itemsTab.displayItem.enchantModLines[1].line)

			-- one with two lines
			controls = openPopup(itemsTab.displayItem:BuildRaw())
			select(controls, "Your Fireball Towers fire an additional 8 Projectiles/Your Fireball Towers Projectiles fire in a circle")
			controls.save.onClick()
			assert.are.equals(2, #itemsTab.displayItem.enchantModLines)

			controls = openPopup(itemsTab.displayItem:BuildRaw())
			select(controls, "Your Chilling Towers deal 25% increased Damage")
			controls.save.onClick()
			local item = new("Item"):Item(itemsTab.displayItem:BuildRaw())
			assert.are.equals(1, #item.enchantModLines)
			assert.are.equals("+25 to maximum Life", item.implicitModLines[1].line)
			assert.are.equals("+20 to Strength", item.explicitModLines[1].line)

			controls = openPopup(item:BuildRaw())
			controls.remove.onClick()
			assert.are.equals(before, itemsTab.displayItem:BuildRaw())
		end)

		it("doesn't change the character or their minions", function()
			local count = #new("Item"):Item(ring).slotModList[1]
			assert.is_true(count >= 2)
			for _, line in ipairs(data.enchantments.Ring.BLIGHT) do
				local lines = {}
				for part in line:gmatch("[^/]+") do
					table.insert(lines, "{crafted}" .. part)
				end
				local item = new("Item"):Item("Rarity: RARE\nX\nCoral Ring\nImplicits: " .. #lines + 1 .. "\n" .. table.concat(lines, "\n")
					.. "\n+25 to maximum Life\n{crafted}+20 to Strength")
				assert.are.equals(#lines, #item.enchantModLines)
				assert.are.equals(count, #item.slotModList[1], line)
			end
		end)
	end)

	describe("imbued support", function()
		local function setup(gems, imbuedSupport, slot, item)
			itemsTab:CreateDisplayItemFromRaw(item or "Test Subject\nImbued Wand\nSockets: B-B-B")
			itemsTab:AddDisplayItem()
			build.skillsTab:PasteSocketGroup(gems)
			local group = build.skillsTab.socketGroupList[1]
			group.slot = slot ~= false and "Weapon 1" or nil
			group.imbuedSupport = imbuedSupport
			build.skillsTab:RebuildImbuedSupportBySlot()
			build.skillsTab:SetDisplayGroup(group)
			build.buildFlag = true
			runCallback("OnFrame")
			local tooltip = new("Tooltip"):Tooltip()
			build.skillsTab:AddSocketGroupTooltip(tooltip, group)
			local lines = {}
			for _, line in ipairs(tooltip.lines) do
				table.insert(lines, line.text and StripEscapes(line.text) or "")
			end
			return StripEscapes(build.skillsTab.controls.imbuedSupportStatus:GetProperty("label")), group, table.concat(lines, "\n")
		end

		it("shows the skills that get it", function()
			local status, group, tooltip = setup("Fireball 20/0  1\nMolten Shell 20/0  1\nArc 20/0  1", "Spell Echo")
			assert.are.equals("Supports: Fireball, Arc", status)
			local _, gems = build.skillsTab:GetImbuedSupportedSkills(group)
			assert.is_true(gems[group.gemList[1]])
			assert.is_nil(gems[group.gemList[2]])
			assert.is_true(gems[group.gemList[3]])
			local _, count = tooltip:gsub("Spell Echo 1/0 %(Imbued%)", "")
			assert.are.equals(2, count)
			-- drawing highlights the gems, and must not fail
			build.viewMode = "SKILLS"
			runCallback("OnFrame")
		end)

		it("shows why no skill gets it", function()
			local status, group, tooltip = setup("Fireball 20/0  1", "Melee Physical Damage")
			assert.are.equals("Can't support any skill in this group", status)
			assert.is_truthy(tooltip:find("Can't support any skill in this group", 1, true))
			group.enabled = false
			build.skillsTab:PasteSocketGroup("Arc 20/0  1")
			build.mainSocketGroup = 2
			build.buildFlag = true
			runCallback("OnFrame")
			assert.is_truthy(build.skillsTab:GetImbuedSupportStatus(group):find("disabled", 1, true))
		end)

		it("shows if a linked support replaces it", function()
			assert.is_truthy(setup("Fireball 20/0  1\nSpell Echo 20/0  1", "Spell Echo"):find("replaced by the linked Spell Echo", 1, true))
		end)

		it("shows nothing without one", function()
			assert.are.equals("", (setup("Fireball 20/0  1")))
		end)
	end)

	it("doesn't count skills granted by the item as socketed gems", function()
		-- a skill that only items grant, and one that is also a gem
		for _, skillName in ipairs({ "Summon Bestial Rhoa", "Fireball" }) do
			newBuild()
			itemsTab = build.itemsTab
			itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nX\nAstral Plate\nSockets: R-R-R-R-R-R\nImplicits: 0\nGrants Level 20 " .. skillName .. " Skill")
			itemsTab:AddDisplayItem()
			runCallback("OnFrame")
			build.skillsTab:PasteSocketGroup("Slot: Body Armour\nFireball 20/0  1\nSpell Echo 20/0  1\nControlled Destruction 20/0  1\nAdded Fire Damage 20/0  1\nInspiration 20/0  1\nFaster Casting 20/0  1")
			local groups = build.skillsTab.socketGroupList
			assert.is_truthy(groups[1].source)
			local group = groups[2]
			build.mainSocketGroup = 2
			build.skillsTab:SetDisplayGroup(group)
			build.skillsTab.controls.optimiseSockets.onClick()
			runCallback("OnFrame")

			local sockets = itemsTab.items[itemsTab.slots["Body Armour"].selItemId].sockets
			local colours = ""
			for _, socket in ipairs(sockets) do
				colours = colours .. socket.color
				assert.are.equals(sockets[1].group, socket.group)
			end
			assert.are.equals("BBBRRB", colours)
			for _, gem in ipairs(group.gemList) do
				assert.is_true(gem.matchesSocket)
			end
			assert.is_false(build.skillsTab.controls.optimiseSockets:IsEnabled())
			-- the quality for the matching colour is in the calculation as well
			for _, skillEffect in ipairs(build.calcsTab.mainEnv.player.mainSkill.effectList) do
				assert.are.equals(10, skillEffect.socketQuality, skillEffect.grantedEffect.name)
			end
		end
	end)
end)
