# Patched Path of Building

An unofficial fork of [Path of Building Community](https://github.com/PathOfBuildingCommunity/PathOfBuilding) with some extra changes. Please don't report problems with this version to them.

## Changes

- "Increased Explicit Modifier magnitudes" from Heist enchants and Crucible is calculated and shown in tooltips
- Crucible window: sort by a stat, calculated for one node at a time when its list is opened
- Catalysts can be chosen on all amulets, rings and belts, and changing them doesn't alter crafted rolls
- Vestigial implicits: quivers are supported, uniques that can't be vestigial don't offer them, and for rare items they are in the Corrupt window
- Uniques that are crafted like rare items, such as That Which Was Taken, can get corrupted implicits
- Content added in patch 3.30 is labelled "(3.30)"
- "Add Implicit" has the synthesis implicits of each kind of equipment. Which kinds a modifier can be on is in `src/Data/SynthesisImplicits.lua`, and comes from the game data shown on [poedb](https://poedb.tw)
- Rings have a "Change Enchantment..." button with the Blight tower enchantments, and the oils that give them
- The Skills tab shows which skills an imbued support supports, or why it isn't used
- "Optimise Sockets" and the quality of matching socket colours no longer count skills granted by the item as socketed gems
- "Reflect..." for rare rings and amulets: use a Reflecting Mist, choose the multiplier (or a legacy one from before 3.29) and which modifiers are negative. "Undo Reflect" brings the original item back. Negative added damage, penetration and regeneration are calculated too
- "Infamous" modifiers, which only come from the gear of Mercenaries, are labelled "(Mercenary)" when crafting items
- "Patched Version" is shown in green at the bottom left, where the official version shows "PoB Community Fork"

## How it works

- `main` (this branch) has our changes as `patches/*.patch`, made for the official version in `patches/BASE`.
- `patched` has the finished program. It is generated, so don't edit it.
- Every 6 hours, and on every push to `main`, GitHub Actions applies the patches to the newest official release, runs the official tests and ours, and publishes the result to `patched`. If the patches don't fit any more or a test fails, nothing is published and the last working version stays.

## Using it

Close Path of Building, download `Switch-PoB.cmd` from the [latest release](https://github.com/penoli/PathOfBuilding/releases/latest) and double-click it. If you use the portable version, put it in that folder first.

After that, "Update Ready" in Path of Building installs the patched version, and later updates too. Run the file again to see which version is installed, or to go back to the official one. If you have more than one copy of Path of Building, it asks which one to switch.

When `Switch-PoB.cmd` or `RELEASE_NOTES.md` changes on `main`, GitHub Actions puts it in the latest release.

## Changing the patches

Check out the official commit in `patches/BASE`, apply the patches, make the changes, and write the new `git diff --binary` to `patches/`. After a conflict, do the same with the newest official release and put its commit in `patches/BASE`.
