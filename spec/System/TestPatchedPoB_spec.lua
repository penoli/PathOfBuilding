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

	describe("Reflecting Mist", function()
		local reflect = require("Modules.ReflectPopup")

		local function newItem(raw)
			return new("Item"):Item(raw)
		end
		local function lines(item)
			local list = { }
			for _, modLine in ipairs(item.explicitModLines) do
				table.insert(list, modLine.line)
				assert.is_nil(modLine.extra, modLine.line)
			end
			return list
		end

		local ring = "Rarity: RARE\nX\nTwo-Stone Ring (Fire/Cold)\nImplicits: 1\n{range:0.5}+(12-16)% to Fire and Cold Resistances\n"
			.. "+45 to maximum Life\nAdds 3 to 10 Cold Damage to Attacks\n10% increased Cast Speed\n-7 to Total Mana Cost of Skills\nGain 3 Life per Enemy Hit with Attacks\nRegenerate 10 Life per second\nDamage Penetrates 6% Fire Resistance"

		it("scales the modifiers, and negates the chosen ones", function()
			local half = reflect.ReflectItem(newItem(ring), 1.4, { })
			assert.are.same({ "+63 to maximum Life", "Adds 4 to 14 Cold Damage to Attacks", "14% increased Cast Speed", "-9 to Total Mana Cost of Skills", "Gain 4 Life per Enemy Hit with Attacks", "Regenerate 14 Life per second", "Damage Penetrates 8% Fire Resistance" }, lines(half))
			assert.is_true(half.mirrored)
			assert.are.equals("+14% to Fire and Cold Resistances", (itemLib.formatModLine(half.implicitModLines[1]):gsub("%^%x+", ""):gsub("%^x%x%x%x%x%x%x", "")))

			local other = reflect.ReflectItem(newItem(ring), 1.4, { true, true, true, true, true, true, true })
			assert.are.same({ "-63 to maximum Life", "Adds -4 to -14 Cold Damage to Attacks", "14% reduced Cast Speed", "+9 to Total Mana Cost of Skills", "Lose 4 Life per Enemy Hit with Attacks", "Regenerate -14 Life per second", "Your Hits treat Fire Resistance as 8% higher than actual value" }, lines(other))
			-- both halves have the same modifiers with opposite values
			for i, modLine in ipairs(half.explicitModLines) do
				assert.are.equals(#modLine.modList, #other.explicitModLines[i].modList)
				for j, mod in ipairs(modLine.modList) do
					local otherMod = other.explicitModLines[i].modList[j]
					assert.are.equals(mod.name, otherMod.name)
					assert.are.equals(mod.type, otherMod.type)
					assert.are.equals(mod.flags, otherMod.flags)
					-- the wording for negative penetration says that it's only for hits
					assert.are.equals(mod.name == "FirePenetration" and KeywordFlag.Hit or mod.keywordFlags, otherMod.keywordFlags)
					assert.are.equals(-mod.value, otherMod.value)
				end
			end
			-- and are kept when the build is saved
			assert.are.same(lines(other), lines(newItem(other:BuildRaw())))
		end)

		it("reads negative modifiers", function()
			for line, expected in pairs({
				["Adds -10 to -20 Fire Damage"] = { FireMin = -10, FireMax = -20 },
				["While a Unique Enemy is in your Presence, Damage Penetrates -12% Lightning Resistance"] = { LightningPenetration = -12 },
				["Damage Penetrates -6% Elemental Resistances"] = { ElementalPenetration = -6 },
				["Your Hits treat Chaos Resistance as 10% higher than actual value"] = { ChaosPenetration = -10 },
				["Regenerate -3.6 Mana per second"] = { ManaRegen = -3.6 },
				["Lose 12 Life for each Ignited Enemy hit with Attacks"] = { LifeOnHit = -12 },
			}) do
				local modList, extra = modLib.parseMod(line)
				local values = { }
				for _, mod in ipairs(modList or { }) do
					values[mod.name] = mod.value
				end
				assert.is_nil(extra, line)
				assert.are.same(expected, values)
			end
		end)

		it("keeps the values of items made from affixes, with a catalyst", function()
			local item = newItem("Rarity: RARE\nX\nOnyx Amulet\nCrafted: true\nPrefix: {range:0.5}IncreasedLife5\nPrefix: None\nPrefix: None\nSuffix: {range:0.5}FireResist4\nSuffix: None\nSuffix: None\nCatalyst: Fertile\nCatalystQuality: 20\nImplicits: 1\n{range:0.5}+(10-16) to all Attributes")
			item:Craft()
			local life, fire = unpack(item.explicitModLines)
			local lifeValue, fireValue = tonumber(life.line:match("%d+")), tonumber(fire.line:match("%d+"))
			assert.are.equals(1.2, life.valueScalar)
			local half = reflect.ReflectItem(item, 1.5, { [2] = true })
			assert.is_falsy(half.crafted)
			assert.are.same({ "+" .. math.floor(lifeValue * 1.8 + 1e-6) .. " to maximum Life", "-" .. math.floor(fireValue * 1.5) .. "% to Fire Resistance" }, lines(half))
			assert.are.equals(math.floor(lifeValue * 1.8 + 1e-6), half.explicitModLines[1].modList[1].value)
			assert.are.same(lines(half), lines(newItem(half:BuildRaw())))
		end)

		it("can be undone, also after saving the build", function()
			newBuild()
			itemsTab = build.itemsTab
			itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nX\nOnyx Amulet\nCrafted: true\nPrefix: {range:0.5}IncreasedLife5\nPrefix: None\nPrefix: None\nSuffix: {range:0.5}FireResist4\nSuffix: None\nSuffix: None\nCatalyst: Fertile\nCatalystQuality: 20\nImplicits: 1\n{range:0.5}+(10-16) to all Attributes")
			itemsTab.displayItem:Craft()
			itemsTab:SetDisplayItem(itemsTab.displayItem)
			local sourceRaw = itemsTab.displayItem:BuildRaw()
			local button = itemsTab.controls.displayItemReflect
			assert.are.equals("Reflect...", button.label())
			itemsTab:SetDisplayItem(reflect.ReflectItem(itemsTab.displayItem, 1.5, { true }))
			local reflectedLines = lines(itemsTab.displayItem)
			itemsTab:AddDisplayItem()

			local xml = build:SaveDB("code")
			assert.is_truthy(xml)
			loadBuildFromXML(xml, "test")
			itemsTab = build.itemsTab
			local item = itemsTab.items[itemsTab.slots["Amulet"].selItemId]
			assert.are.same(reflectedLines, lines(item))
			assert.are.equals(1, #item.implicitModLines)
			local id = item.id
			itemsTab:SetDisplayItem(newItem(item:BuildRaw()))
			itemsTab.displayItem.id = id

			button = itemsTab.controls.displayItemReflect
			assert.are.equals("Undo Reflect", button.label())
			assert.is_truthy(button:IsEnabled())
			button.tooltipFunc(new("Tooltip"):Tooltip())
			button.onClick()
			item = itemsTab.displayItem
			assert.are.equals(sourceRaw, item:BuildRaw())
			assert.are.equals(id, item.id)
			assert.is_truthy(item.crafted)
			assert.is_falsy(item.mirrored)
			assert.are.equals("Reflect...", button.label())
			assert.is_truthy(button:IsEnabled())
		end)

		it("leaves modifiers without values alone", function()
			local item = newItem("Rarity: RARE\nX\nCoral Ring\nImplicits: 0\n+30 to maximum Life\nYou can apply an additional Curse")
			assert.are.same({ 1 }, reflect.GetReflectableLines(item))
			assert.are.equals("You can apply an additional Curse", reflect.ReflectItem(item, 1.5, { true, true }).explicitModLines[2].line)
		end)

		it("is only possible for some items", function()
			local function reason(extra)
				return reflect.GetBlockReason(newItem("Rarity: RARE\nX\nCoral Ring\n" .. extra))
			end
			assert.is_nil(reason("Implicits: 0\n+30 to maximum Life"))
			assert.is_nil(reason("Implicits: 0\n{fractured}+30 to maximum Life\nFractured Item"))
			assert.is_truthy(reason("Implicits: 0\n+30 to maximum Life\nMirrored"):find("Mirrored", 1, true))
			assert.is_truthy(reason("Implicits: 0\n+30 to maximum Life\nCorrupted"):find("Corrupted", 1, true))
			assert.is_truthy(reason("Implicits: 0\n+30 to maximum Life\nSynthesised Item"):find("Synthesised", 1, true))
			assert.is_truthy(reason("Shaper Item\nImplicits: 0\n+30 to maximum Life"):find("Influenced", 1, true))
			assert.is_truthy(reason("Implicits: 0"):find("no modifiers", 1, true))
			assert.is_false(reflect.IsReflectableType(newItem("Rarity: MAGIC\nCoral Ring")))
			assert.is_false(reflect.IsReflectableType(newItem("Rarity: RARE\nX\nLeather Belt")))
		end)

		it("works from the popup", function()
			newBuild()
			itemsTab = build.itemsTab
			itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nX\nCoral Ring\nImplicits: 0\n+40 to maximum Life\n+20 to maximum Mana")
			local button = itemsTab.controls.displayItemReflect
			assert.is_truthy(button:IsShown())
			assert.is_truthy(button:IsEnabled())
			local popupCount = #main.popups
			button.onClick()
			local controls = main.popups[1].controls
			controls.multiplier.changeFunc(1)
			controls.negative2.changeFunc(true)
			assert.is_truthy(controls.line1.label():find("+64 to maximum Life", 1, true))
			assert.is_truthy(controls.line2.label():find("-32 to maximum Mana", 1, true))
			-- the multipliers from before 3.29.0
			controls.multiplier.val = 1
			controls.legacy.changeFunc(true)
			assert.is_truthy(controls.multiplierLabel.label():find("2.100x", 1, true))
			assert.is_truthy(controls.line1.label():find("+84 to maximum Life", 1, true))
			controls.multiplier.changeFunc(0)
			assert.is_truthy(controls.multiplierLabel.label():find("1.500x", 1, true))
			controls.multiplier.changeFunc(0.05)
			assert.is_truthy(controls.multiplierLabel.label():find("1.525x", 1, true))
			assert.is_truthy(controls.line1.label():find("+61 to maximum Life", 1, true))
			controls.legacy.changeFunc(false)
			assert.is_truthy(controls.multiplierLabel.label():find("1.60x", 1, true))
			controls.swap.onClick()
			assert.is_true(controls.negative1.state)
			assert.is_false(controls.negative2.state)
			controls.save.tooltipFunc(new("Tooltip"):Tooltip())
			controls.save.onClick()
			assert.are.equals(popupCount, #main.popups)
			assert.are.same({ "-64 to maximum Life", "+32 to maximum Mana" }, lines(itemsTab.displayItem))
			assert.are.equals("Undo Reflect", button.label())
			itemsTab:AddDisplayItem()
			runCallback("OnFrame")
			local modDB = build.calcsTab.mainEnv.player.modDB
			local ringId = itemsTab.slots["Ring 1"].selItemId
			local fromRing = { }
			for _, entry in ipairs(modDB:Tabulate("BASE", nil, "Life", "Mana")) do
				if entry.mod.source:find("^Item:" .. ringId .. ":") then
					fromRing[entry.mod.name] = entry.value
				end
			end
			assert.are.same({ Life = -64, Mana = 32 }, fromRing)

			-- there's nothing to go back to for mirrored items from the game
			itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nX\nCoral Ring\nImplicits: 0\n+40 to maximum Life\nMirrored")
			assert.is_truthy(button:IsShown())
			assert.are.equals("Reflect...", button.label())
			assert.is_falsy(button:IsEnabled())
			button.tooltipFunc(new("Tooltip"):Tooltip())
		end)

		it("doesn't let negative added damage go below zero", function()
			local function averageDamage(line)
				newBuild()
				build.skillsTab:PasteSocketGroup("Cleave 20/0  1")
				runCallback("OnFrame")
				build.itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nY\nRusted Hatchet\nImplicits: 0")
				build.itemsTab:AddDisplayItem()
				build.itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nX\nCoral Ring\nImplicits: 0\n" .. line)
				build.itemsTab:AddDisplayItem()
				runCallback("OnFrame")
				return build.calcsTab.mainOutput.MainHand.AverageHit
			end
			local base = averageDamage("+1 to maximum Mana")
			assert.is_true(base > 0)
			assert.are.equals(base, averageDamage("Adds -10 to -20 Cold Damage to Attacks"))
			assert.is_true(averageDamage("Adds -1 to -2 Physical Damage to Attacks") < base)
		end)
	end)
end)
