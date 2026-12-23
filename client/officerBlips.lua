local data = lib.load('data.officerBlips')

-- blips for on-duty EMS, only used if ambulance_job is running
local emsData = {
    sprites = { foot = 1, car = 56, bike = 225, heli = 64 },
    color = 8, -- pink
    shortRange = true, -- mirrors the other job's data file
}

-- A snapshot only arrives every data.interval seconds, so moving the blip once per
-- snapshot left it standing still and then jumping, by up to a whole interval of travel at
-- a time, and always showing where the unit was rather than where it is. Blips are now
-- drawn every frame from a position worked out two ways:
--   * the unit's ped is streamed in locally -- read its coords (and its vehicle) directly,
--     which has no delay at all. This is the case for anything close enough to show on the
--     minimap, which is where the stepping was visible.
--   * it is not -- walk the blip from where it already was towards the coords the newest
--     snapshot carries, over the gap the last two snapshots were apart, so it arrives just
--     as the next one lands. Smooth instead of teleporting; still one interval behind, but
--     at that distance the blip only exists on the pause-menu map.
-- Each tracker holds its blip settings plus a unit per server id carrying the leg it is
-- currently walking: from -> to, started at startedAt, over duration ms.
local police = { data = data, units = {}, defaultGap = data.interval * 1000 }
-- ambulance_job sets its own interval; the measured gap replaces this on its second
-- snapshot, so police's interval is only ever a first guess here.
local ems = { data = emsData, units = {}, defaultGap = data.interval * 1000 }

-- The most recent snapshot from each side, kept so both can be redrawn together whenever
-- either arrives. A player can be on duty in both jobs at once -- group.management is in
-- policeGroups here and in ambulanceGroups there, and /policeduty and /emsduty are
-- independent -- which puts them in both snapshots. Drawing each snapshot on its own as
-- it came in gave such a player two blips, one from each, and because the two server
-- threads tick independently the pair disagreed about where they were and whether they
-- were in a vehicle: on foot the two sat close enough to look like one blip, but driving,
-- a stale foot blip trailed the car blip by up to data.interval seconds of travel.
local lastOfficers = {}
local lastMedics = {}

local function removeUnit(tracker, id)
    local unit = tracker.units[id]
    if not unit then
        return
    end

    if unit.blip and DoesBlipExist(unit.blip) then
        RemoveBlip(unit.blip)
    end

    tracker.units[id] = nil
end

local function removeAllUnits(tracker)
    for id in pairs(tracker.units) do
        removeUnit(tracker, id)
    end
end

--- Records how far apart this tracker's snapshots are arriving, which is how long the
--- blips get to walk their next leg. Measured rather than taken from the data file so a
--- hitching server (or the other job's own interval) does not desync the interpolation.
--- Only called from the matching snapshot event -- render() re-applies the snapshot it
--- already has whenever the other job's lands, and that must not count as an arrival.
local function markSnapshot(tracker)
    local now = GetGameTimer()
    local gap = tracker.receivedAt and now - tracker.receivedAt or tracker.defaultGap

    tracker.gap = math.min(math.max(gap, 100), 10000)
    tracker.receivedAt = now
end

--- Points each unit in the snapshot at its new coords. Nothing is drawn here; the draw
--- thread samples the leg.
local function applySnapshot(tracker, snapshot, skip)
    local now = GetGameTimer()
    local seen = {}

    for i = 1, #snapshot do
        local info = snapshot[i]
        local id = info.id
        local coords = info.coords

        if coords and id ~= cache.serverId and not (skip and skip[id]) then
            seen[id] = true

            local unit = tracker.units[id]

            if not unit then
                unit = {
                    x = coords.x,
                    y = coords.y,
                    z = coords.z,
                    fromX = coords.x,
                    fromY = coords.y,
                    fromZ = coords.z,
                    toX = coords.x,
                    toY = coords.y,
                    toZ = coords.z,
                    startedAt = now,
                    duration = 0,
                }

                tracker.units[id] = unit
            elseif unit.toX ~= coords.x or unit.toY ~= coords.y or unit.toZ ~= coords.z then
                -- start the new leg from wherever the blip is right now, not from the last
                -- snapshot's coords, or it would jump back before setting off. Coords that
                -- have not moved fall through: that is a stationary unit, or this same
                -- snapshot being re-applied for the precedence pass below, and either way
                -- restarting the leg would stall the blip.
                unit.fromX, unit.fromY, unit.fromZ = unit.x, unit.y, unit.z
                unit.toX, unit.toY, unit.toZ = coords.x, coords.y, coords.z
                unit.startedAt = now
                unit.duration = tracker.gap or tracker.defaultGap
            end

            unit.label = info.label
            unit.category = info.category
        end
    end

    return seen
end

local function pedForUnit(id)
    local player = GetPlayerFromServerId(id)
    if player == -1 then
        return nil
    end

    local ped = GetPlayerPed(player)
    if ped == 0 or not DoesEntityExist(ped) then
        return nil
    end

    return ped
end

--- The same categories the server's getVehicleCategory produces, from the client-only
--- GetVehicleClass: 8 Motorcycles, 13 Cycles (both "bike" server-side), 15 Helicopters.
--- Worked out locally so the sprite changes the moment a unit gets in or out of a vehicle
--- rather than at the next snapshot.
local function pedCategory(ped)
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 then
        return 'foot'
    end

    local class = GetVehicleClass(veh)
    if class == 8 or class == 13 then
        return 'bike'
    end
    if class == 15 then
        return 'heli'
    end

    return 'car'
end

--- Draws one tracker's units at their position for this frame. Returns whether it had any.
local function drawUnits(tracker, now)
    local blipData = tracker.data
    local drew = false

    for id, unit in pairs(tracker.units) do
        drew = true

        local ped = pedForUnit(id)
        local category = unit.category

        if ped then
            local coords = GetEntityCoords(ped)

            -- Collapse the leg onto the live position as well as drawing there: if the ped
            -- streams out before the next snapshot arrives, the blip then carries on from
            -- here instead of snapping back to a snapshot target it has long passed.
            unit.x, unit.y, unit.z = coords.x, coords.y, coords.z
            unit.fromX, unit.fromY, unit.fromZ = coords.x, coords.y, coords.z
            unit.toX, unit.toY, unit.toZ = coords.x, coords.y, coords.z
            unit.duration = 0

            category = pedCategory(ped)
        elseif unit.duration > 0 then
            local t = (now - unit.startedAt) / unit.duration
            if t < 0 then
                t = 0
            elseif t > 1 then
                t = 1
            end

            unit.x = unit.fromX + (unit.toX - unit.fromX) * t
            unit.y = unit.fromY + (unit.toY - unit.fromY) * t
            unit.z = unit.fromZ + (unit.toZ - unit.fromZ) * t
        else
            unit.x, unit.y, unit.z = unit.toX, unit.toY, unit.toZ
        end

        local blip = unit.blip

        -- recreate the blip if the handle is gone
        if not blip or not DoesBlipExist(blip) then
            blip = AddBlipForCoord(unit.x, unit.y, unit.z)
            SetBlipAsShortRange(blip, blipData.shortRange)
            unit.blip = blip
            unit.sprite = nil
            unit.name = nil
        end

        SetBlipCoords(blip, unit.x, unit.y, unit.z)

        local sprite = blipData.sprites[category] or blipData.sprites.foot

        -- SetBlipSprite resets the blip's colour and scale to that sprite's defaults, so
        -- both have to be applied after it, never before. Only when the sprite actually
        -- changes: this runs every frame now, and re-setting all three every frame is
        -- wasted work.
        if unit.sprite ~= sprite then
            SetBlipSprite(blip, sprite)
            SetBlipColour(blip, blipData.color)
            SetBlipScale(blip, blipData.scale or 0.8)
            unit.sprite = sprite
        end

        local label = unit.label or ''

        -- set the name again in case the callsign changed
        if unit.name ~= label then
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentString(label)
            EndTextCommandSetBlipName(blip)
            unit.name = label
        end
    end

    return drew
end

--- Takes both snapshots on. Anyone in both of them is tracked once, as an officer, so a
--- player on duty in both jobs gets a single blip. ambulance_job/client/ambulanceBlips.lua
--- uses the same precedence, so it does not matter which of the two resources ends up
--- drawing. Swap the two calls below to let the EMS blip win instead.
local function render()
    if not Bridge.isOnDuty() then
        removeAllUnits(police)
        removeAllUnits(ems)
        return
    end

    local seenOfficers = applySnapshot(police, lastOfficers)
    -- medics with an officer blip from the line above are skipped
    local seenMedics = applySnapshot(ems, lastMedics, seenOfficers)

    for id in pairs(police.units) do
        if not seenOfficers[id] then
            removeUnit(police, id)
        end
    end

    for id in pairs(ems.units) do
        if not seenMedics[id] then
            removeUnit(ems, id)
        end
    end
end

CreateThread(function()
    while true do
        local now = GetGameTimer()
        local drew = drawUnits(police, now)

        if drawUnits(ems, now) then
            drew = true
        end

        -- idle cheaply while there is nothing on the map
        Wait(drew and 0 or 500)
    end
end)

RegisterNetEvent('police_job:officerBlips', function(snapshot)
    lastOfficers = type(snapshot) == 'table' and snapshot or {}
    markSnapshot(police)
    render()
end)

-- EMS blips
RegisterNetEvent('ambulance_job:emsBlips', function(snapshot)
    lastMedics = type(snapshot) == 'table' and snapshot or {}
    markSnapshot(ems)
    render()
end)

--- Drops an officer as soon as they go off duty instead of waiting for the next snapshot
--- to prune them. Taken out of the cached snapshot too, or the next render would put the
--- blip straight back.
RegisterNetEvent('police_job:officerBlipRemove', function(id)
    for i = 1, #lastOfficers do
        if lastOfficers[i].id == id then
            table.remove(lastOfficers, i)
            break
        end
    end

    removeUnit(police, id)
end)

-- redraw when going on or off duty, and clear the blips when going off
AddStateBagChangeHandler('onDuty', ('player:%s'):format(cache.serverId), function(_, _, value)
    if not value then
        removeAllUnits(police)
        removeAllUnits(ems)
        return
    end

    render()
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource then
        return
    end
    removeAllUnits(police)
    removeAllUnits(ems)
end)
