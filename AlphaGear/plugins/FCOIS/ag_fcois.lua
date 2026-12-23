------------------------------------------------------------------------------------------------------------------------
-- Global AlphaGear variable
------------------------------------------------------------------------------------------------------------------------
AG = AG or {}
AG.plugins = AG.plugins or {}
local AGD = AG.Database

-- TODO use Custom Events
-- CALLBACK_MANAGER:RegisterCallback("uniqueCustomEventName", functionWithCustomSignature)
-- CALLBACK_MANAGER:FireCallbacks("uniqueCustomEventName", customParam1, customParam2,  ...)

------------------------------------------------------------------------------------------------------------------------
-- Description
------------------------------------------------------------------------------------------------------------------------
--Integration/Plugin coding for FCOItemSaver addon.
--> Download the addon here: https://www.esoui.com/downloads/info630-FCOItemSaver.html
--> Author of this code here: Baertram
---> API functions of FCOIS, check /AddOns/FCOItemSaver/FCOIS_API.lua
---> Used function to mark an item in the inventory of the currently logged in character:
-----> FCOIS.MarkItem(bag, slot, iconId, showIcon, updateInventories)
------------------------------------------------------------------------------------------------------------------------

------------------------------------------------------------------------------------------------------------------------
-- Global variables
------------------------------------------------------------------------------------------------------------------------
AG.plugins.FCOIS = AG.plugins.FCOIS or {}

-- FCOIS_CON_ICON_LOCK = 1 -- defined as global constant in FCOIS
local FCOIS_CON_ICON_NONE = 0

------------------------------------------------------------------------------------------------------------------------
-- Local variables
------------------------------------------------------------------------------------------------------------------------
--Local "speed up" variables
local AGplugFCOIS = AG.plugins.FCOIS
local isAddonReady = AGplugFCOIS.isAddonReady

------------------------------------------------------------------------------------------------------------------------
-- Functions
------------------------------------------------------------------------------------------------------------------------

--- Writes trace messages to the console
-- fmt with %d, %s,
local function trace(fmt, ...)
	if AG.isDebug then
		d(string.format(fmt, ...))
	end
end

local function IsNonEmpty(val)
    return val ~= nil and val ~= 0 and val ~= false
end

--Check if the addon FCOItemSaver is enabled and if the functions to mark items in the inventory are given
function AGplugFCOIS.isAddonReady()
	return (FCOIS ~= nil and FCOIS.MarkItem ~= nil) or false
end

--Check if the setting to mark inventory set parts with the FCOIS marker icons is enabled
function AGplugFCOIS.isFCOISMarkerIconsEnabled()
	return AG.account.Integrations.Inventory.UseFCOIS
end

--Update the shown items in the inventory list so that the marker icons will be shown/hidden properly
function AGplugFCOIS.updateInventoryList()
	if not AGplugFCOIS.isAddonReady() then
		return
	end
	FCOIS.FilterBasics(false)
	FCOIS.CountAndUpdateEquippedArmorTypes(true)
end

-- returns the FCOIS icon id of the set or 0 if it isn't assinged
function AGplugFCOIS.getFCOISIconId(build)
	-- initialize structure
	build.FCOIS = build.FCOIS or {}
	return build.FCOIS.icon or 0
end

-- sets the new FCOIS icon id to the set
function AGplugFCOIS.setFCOISIconId(build, newIconId)
	-- initialize structure
	build.FCOIS = build.FCOIS or {}
	build.FCOIS.icon = newIconId
end



--Get the list of marker icons defined as gear sets (5 static ones + n dyanmic ones) from FCOIS.
--Parameter: String "listType" specifies the type of list to build:
--> ListType can be one of the following one:
---> standard: A list with the marker icons, using the name from the settings, including the icon as texture (if "withIcons" = true) and disabled icons are marked red.
---> standardNonDisabled: A list with the marker icons, using the name from the settings, including the icon as texture (if "withIcons" = true) and disabled icons are not marked in any other way then enabled ones.
---> keybinds: A list with the marker icons, using the fixed name from the translations, including the icon as texture (if "withIcons" = true) and disabled icons are marked red.
---> gearSets: A list with only the gear set marker icons, using the name from the settings, including the icon as texture (if "withIcons" = true) and disabled icons are marked red.
-->Returns a table with the FCOIS marker icon ID as key and a String "name + small icon (depending on parameter "listType") as value
-- and a 2nd table with the marker icon ID as key and their marker icon ID as value as well.
--> The two tables are used for a LAM dropdown box normally.
function AGplugFCOIS.getFCOISGearSetMarkerIconsList()
	local gearMarkerIconsList, gearMarkerIconsValuesList = FCOIS.GetLAMMarkerIconsDropdown("gearSets", true)
	return gearMarkerIconsList, gearMarkerIconsValuesList
end

--- called when a gear set will be modifyed. 
-- removes all icons for all affected builds for all items in the set
-- icons form other build remain assigned
function AGplugFCOIS.onPreChangeGearSet(usageMap, affectedBuildIds)
	-- perform changes for all affected builds
	for i = 1, #affectedBuildIds do
		local buildId = affectedBuildIds[i]
		AGplugFCOIS.computeChanges(usageMap, buildId, FCOIS_CON_ICON_NONE, true, affectedBuildIds)
	end
end

--- called when a gear set has been modifyed. 
-- adds all icons to all affected builds for all items in the set
function AGplugFCOIS.onPostChangeGearSet(usageMap, affectedBuildIds)
	-- perform changes for all affected builds
	for i = 1, #affectedBuildIds do
		local buildId = affectedBuildIds[i]
		AGplugFCOIS.computeChanges(usageMap, buildId, FCOIS_CON_ICON_NONE, false, affectedBuildIds)
	end
end

-- called when a gear set is assigned to a build
--  * all items get the icon of the build
--  * same effect as if the icon of the build was switched to a new value
function AGplugFCOIS.onAssignGearSetToBuild(usageMap, currentBuildId)
	AGplugFCOIS.computeChanges(usageMap, currentBuildId, FCOIS_CON_ICON_NONE, false, {currentBuildId})
end

-- called when a gear set is unassigned from a build
--  * all items loose the icon of the build
--  * same effect as if the icon of the build was switched to FCOIS_CON_ICON_NONE
function AGplugFCOIS.onRemoveGearSetFromBuild(usageMap, currentBuildId)
	AGplugFCOIS.computeChanges(usageMap, currentBuildId, FCOIS_CON_ICON_NONE, true, {currentBuildId})
end

-- called when the icon for a build was changed
-- set data still contains the old IconId
function AGplugFCOIS.onChangeBuildIcon(usageMap, currentBuildId, newIconId)
	trace("AGplugFCOIS.onChangeBuildIcon()")
	AGplugFCOIS.computeChanges(usageMap, currentBuildId, newIconId, true, {currentBuildId})
end


function AGplugFCOIS.computeChanges(usageMap, currentBuildId, iconId, useIconIdAsNew, buildIdsToIgnore)
	-- gather items from build
	local build = AGD.GetProfile().builds[currentBuildId]
	local gearSetId = build.gear
	if gearSetId == 0 then
		return
	end
	local gearSet = AGD.GetProfile().gear[gearSetId]

	local newIconId = iconId
	local oldIconId = AGplugFCOIS.getFCOISIconId(build)

	if not useIconIdAsNew then
		newIconId = oldIconId
		oldIconId = iconId
	end

	trace("AGplugFCOIS.onChangeBcomputeChanges() - old: %d, new: %d", oldIconId, newIconId)



	local changeSet = {}

	-- ignore poison slots
	local firstSlot = 1
	local lastSlot = 14

	for slot = firstSlot, lastSlot do
		local item = gearSet[slot]

		if (item and IsNonEmpty(item.id)) then
			AGplugFCOIS.computeChangeCore(usageMap, buildIdsToIgnore, oldIconId, newIconId, item, changeSet)
		end
	end

	AGplugFCOIS.applyChangeSet(changeSet)
end

function AGplugFCOIS.computeSingleChange(usageMap, currentBuildId, oldIconId, newIconId, item)
	local changeSet = {}

	if (item and IsNonEmpty(item.id)) then
		AGplugFCOIS.computeChangeCore(usageMap, {currentBuildId}, oldIconId, newIconId, item, changeSet)
	end

	AGplugFCOIS.applyChangeSet(changeSet)
end

--- computes the changes to apply 
-- usagemap: item-Id -> {pid = profileid, bid = buildid}
function AGplugFCOIS.computeChangeCore(usageMap, buildIdsToIgnore, oldIconId, newIconId, item, changeSet)

	-- TODO: add profiles in usagemap -- kyzTODO: what does this mean? usageMap already contains all AG profiles, or is this FCO profiles or something?

	local currentProfileId = AGD.GetCharacter().currentProfileId

	local function ignore(buildInfo) 
		for _, v in pairs(buildIdsToIgnore) do 
			if v == buildInfo.bid and currentProfileId == buildInfo.pid then 
				return true 
			end 
		end
		return false		
	end


	-- must be at least in this build
	local buildInfos = usageMap[item.id]
	local removeOldIcon = oldIconId ~= FCOIS_CON_ICON_NONE
	local addNewIcon = newIconId ~= FCOIS_CON_ICON_NONE

	-- if the item was in more than one build, it might be that old and new icon aren't affected
	if #buildInfos > 1 then
		local agModel

		for _, buildInfo in pairs(buildInfos) do
			if not ignore(buildInfo) then
				-- get iconid from other build.

				local agModel = AGD.GetProfile(buildInfo.pid)
			
				local otherBuild = agModel.builds[buildInfo.bid]

				if otherBuild["FCOIS"] ~= nil and otherBuild["FCOIS"]["icon"] ~= nil then
					local otherIconId = otherBuild["FCOIS"]["icon"]

					-- if the other icon is the same as the old icon, it must remain
					if otherIconId == oldIconId then
						removeOldIcon = false
					end

					-- removed to make sure that icon is set even if AG and FCOIS aren't synchronized
					-- if the other icon is the same as the new icon, it must not be added
					-- if otherIconId == newIconId then
					--   addNewIcon = false
					-- end
				end
			end

			-- if both options are false, nothing will be done
			if not addNewIcon and not removeOldIcon then
				-- shortcut
				break
			end
		end
	end

	if removeOldIcon or addNewIcon then
		-- AlphaGear saves gear items by unique ID (see: GetIdTypeAndLink())
		-- But when FCOIS is set to "Use unique item IDs OFF" (the default), it appears to no longer work for unique IDs, even when using UseTemporaryUniqueIds()

		local uniqueIdOrBagId
		local slotIndex -- not used if just using uniqueId
		if (FCOIS.settingsVars.settings.useUniqueIds and FCOIS.settingsVars.settings.uniqueItemIdType == FCOIS_CON_UNIQUE_ITEMID_TYPE_REALLY_UNIQUE) then
			-- Use unique item IDs ON && ZOs unique ID
			uniqueIdOrBagId = item.id
		else
			-- Use unique item IDs OFF || FCOIS unique ID
			local bagId, slot = AG.GetItemFromBag(item.id)
			if (bagId) then
				uniqueIdOrBagId = bagId
				slotIndex = slot
			end
		end

		if (uniqueIdOrBagId) then
			if removeOldIcon then
				table.insert(changeSet, {uniqueIdOrBagId, oldIconId, false, item.link, slotIndex})
			end

			if addNewIcon then
				table.insert(changeSet, {uniqueIdOrBagId, newIconId, true, item.link, slotIndex})
			end
		end
	end
end

--- Applies changes in bulk mode
function AGplugFCOIS.applyChangeSet(changeSet)
	trace("AGplugFCOIS.applyChangeSet() - changes: %d", #changeSet)
	if #changeSet == 0 then
		return
	end

	for i, changeRow in ipairs(changeSet) do
		if (#changeRow == 5) then -- not unique item IDs, or FCOIS unique ID
			FCOIS.MarkItem(changeRow[1], changeRow[5], changeRow[2], changeRow[3])
		else -- ZOs unique ID
			FCOIS.MarkItemByItemInstanceId(changeRow[1], changeRow[2], changeRow[3], changeRow[4], nil, nil)
		end
	end

	AGplugFCOIS.updateInventoryList()
end
