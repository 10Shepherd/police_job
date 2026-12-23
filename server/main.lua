local config = lib.load('data.config')

RegisterServerEvent('police_job:setPlayerEscort', function(target, state, setIntoVeh, setIntoSeat, exitVeh)
    local src = source
    if not Bridge.isOnDuty(src) then
        return
    end

    target = tonumber(target)
    if not target or target == 0 or not DoesPlayerExist(target) then
        return
    end

    if not Player(target).state.isCuffed then
        return
    end

    local playerCoords = GetEntityCoords(GetPlayerPed(src))
    local targetPed = GetPlayerPed(target)
    local targetCoords = GetEntityCoords(targetPed)
    if not playerCoords or not targetCoords or #(playerCoords - targetCoords) > 10 then
        return
    end

    if exitVeh then
        SetEntityCoords(targetPed, playerCoords.x, playerCoords.y, playerCoords.z)
    end

    target = Player(target)?.state

    if not target then
        return
    end
    target:set('isEscorted', state and src, true)

    if not setIntoVeh or not setIntoSeat then
        return
    end
    Wait(500)

    -- The net id and the seat both come from the officer's client and neither used to be
    -- checked: any networked entity id was accepted (not just a vehicle), the vehicle
    -- could be anywhere on the map, and the seat index was passed straight to the native.
    -- So an on-duty officer could post a cuffed player into a car across the city.
    -- 2 = vehicle.
    if math.type(setIntoVeh) ~= 'integer' then
        return
    end

    local veh = NetworkGetEntityFromNetworkId(setIntoVeh)
    if veh == 0 or not DoesEntityExist(veh) or GetEntityType(veh) ~= 2 then
        return
    end

    -- Same 10m the escort itself is bounded by above.
    if #(GetEntityCoords(veh) - GetEntityCoords(targetPed)) > 10 then
        return
    end

    -- -1 is the driver, 0 upwards the passengers. There is no seat-count native in the
    -- server runtime, so this is bounded to the widest seat range the game has rather
    -- than to this vehicle's own; SetPedIntoVehicle ignores a seat the vehicle lacks.
    local seat = tonumber(setIntoSeat)
    if not seat or seat % 1 ~= 0 or seat < -1 or seat > 15 then
        return
    end

    SetPedIntoVehicle(targetPed, veh, seat)
end)

-- GSR: a client reports that it just fired. state.shot drives the GSR test and
-- state.lastShot its decay; both are read back on the client by client/gsr.lua.
-- Plain assignment on a server state bag replicates, which is what lets it.
RegisterNetEvent('police_job:markShot', function()
    local state = Player(source).state

    state.lastShot = os.time()

    if not state.shot then
        state.shot = true
    end
end)

RegisterNetEvent('police_job:gsrTest', function(target)
    local src = source

    if not Bridge.isOnDuty(src) then
        return
    end

    target = tonumber(target)
    if not target or not DoesPlayerExist(target) then
        return
    end

    local distance = #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(GetPlayerPed(target)))
    if distance > 5.0 then
        return
    end

    local state = Player(target).state

    -- Name the subject in the result, so an officer testing several people can tell the
    -- notifications apart. Falls back to the account name if no character is selected.
    local name = Bridge.getCharacterName(target) or GetPlayerName(target) or 'Unknown'

    if state.shot then
        return Bridge.notify(src, {
            type = 'success',
            description = locale('gsr_positive', name, target),
        })
    end

    Bridge.notify(src, {
        type = 'error',
        description = locale('gsr_negative', name, target),
    })
end)

--- Is a player sitting in this vehicle? No server native lists a vehicle's occupants,
--- so every player's own vehicle is compared against this one. NPC occupants do not
--- count: a tow is only blocked by a player being inside.
local function playerInVehicle(vehicle)
    for _, playerId in ipairs(GetPlayers()) do
        local ped = GetPlayerPed(tonumber(playerId))

        if ped and ped ~= 0 and GetVehiclePedIsIn(ped, false) == vehicle then
            return true
        end
    end

    return false
end

RegisterNetEvent('police_job:impoundVehicle', function(netId)
    local src = source

    if not Bridge.isOnDuty(src) then
        return Bridge.notify(src, {
            type = 'error',
            description = locale('no_perms_impound'),
        })
    end

    local vehicle = type(netId) == 'number' and NetworkGetEntityFromNetworkId(netId) or 0

    -- 2 = vehicle
    if vehicle == 0 or not DoesEntityExist(vehicle) or GetEntityType(vehicle) ~= 2 then
        return Bridge.notify(src, {
            type = 'error',
            description = locale('veh_not_found_try_again'),
        })
    end

    local vehCoords = GetEntityCoords(vehicle)
    local pedCoords = GetEntityCoords(GetPlayerPed(src))

    if #(vehCoords - pedCoords) > 5 then
        return Bridge.notify(src, {
            type = 'error',
            description = locale('too_far_from_veh'),
        })
    end

    -- Impounding deletes the vehicle, so it is refused while anyone is sitting in it, the
    -- officer included. The officer's client refuses first for the immediate message; this
    -- is the check that counts, since that client may not have every occupant streamed in
    -- and cannot be trusted either way.
    if playerInVehicle(vehicle) then
        return Bridge.notify(src, {
            type = 'error',
            description = locale('player_in_vehicle'),
        })
    end

    -- Read here rather than sent by the client: there is no price dialog any more, and a
    -- client that named its own reclaim price could name any price it liked.
    local impoundReclaimPrice = config.defaultImpoundPrice

    -- vehicle is just deleted, use police_job:vehicleImpounded to store it somewhere
    local plate = GetVehicleNumberPlateText(vehicle)
    TriggerEvent('police_job:vehicleImpounded', src, plate, impoundReclaimPrice, GetEntityModel(vehicle))

    DeleteEntity(vehicle)
end)

--- Searching a player. With no inventory on this server the searched player is asked to
--- write down what they are carrying, and their own client is asked for the weapons on
--- their ped; both are returned to the officer as { items = string?, weapons = table? }.
--- Also fires police_job:searchedPlayer(officer, target, items, weapons) for other
--- resources.
lib.callback.register('police_job:searchPlayer', function(source, target)
    local src = source
    if not Bridge.isOnDuty(src) then
        return
    end

    target = tonumber(target)
    if not target or target == src or not DoesPlayerExist(target) then
        return
    end

    -- the same gate the ox_target option uses, re-checked server-side
    local targetState = Player(target).state
    if not targetState.isCuffed and not targetState.handsUp then
        return
    end

    local distance = #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(GetPlayerPed(target)))
    if distance > 5.0 then
        return
    end

    -- pcall'd because ox_lib rejects the promise -- which errors this thread -- if the
    -- target never answers or drops while the dialog is still open.
    local ok, items = pcall(lib.callback.await, 'police_job:searchPrompt', target, GetPlayerName(src))
    if not ok or type(items) ~= 'string' then
        items = nil
    end

    if items then
        -- the officer's client renders this in a markdown alert, so strip the characters
        -- that would let a searched player plant a link or image in it, and cap the length
        items = items:gsub('[%[%]<>]', ''):sub(1, 400)
        if items:match('^%s*$') then
            items = nil
        end
    end

    -- The searched player's own client owns their ped, so it is the one that can see
    -- every weapon on it and not just the one in their hands. Same pcall for the same
    -- reason as above, and the labels end up in the officer's markdown alert, so they are
    -- stripped and capped exactly like the written answer.
    local okWeapons, weapons = pcall(lib.callback.await, 'police_job:searchWeapons', target)
    if not okWeapons or type(weapons) ~= 'table' then
        weapons = nil
    end

    if weapons then
        local clean = {}

        for i = 1, #weapons do
            if #clean >= 32 then
                break
            end

            local weapon = weapons[i]
            local label = type(weapon) == 'table' and weapon.label or nil

            if type(label) == 'string' then
                label = label:gsub('[%[%]<>]', ''):sub(1, 60)

                if not label:match('^%s*$') then
                    clean[#clean + 1] = {
                        label = label,
                        ammo = math.max(0, math.floor(tonumber(weapon.ammo) or 0)),
                    }
                end
            end
        end

        weapons = clean
    end

    TriggerEvent('police_job:searchedPlayer', src, target, items, weapons)

    return { items = items, weapons = weapons }
end)
