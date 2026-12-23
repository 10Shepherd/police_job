local cuffItems = { 'cuffs', 'zipties' }

-- [src] = id of that officer's most recent aggressive cuff, so the watchdog below can
-- tell "still waiting on the cuff I started" from "a later one already finished".
local cuffAttempt = {}
local CUFF_HANDSHAKE_TIMEOUT = 15000

local function cuffCheck(src, target, cuffType)
    target = tonumber(target)
    if not target or target == src or not DoesPlayerExist(target) then
        return
    end

    local ped = GetPlayerPed(src)
    local targetPed = GetPlayerPed(target)
    if
        GetVehiclePedIsIn(ped, false) ~= 0
        or GetVehiclePedIsIn(targetPed, false) ~= 0
        or #(GetEntityCoords(ped) - GetEntityCoords(targetPed)) > 5.0
        or not lib.table.contains(cuffItems, cuffType)
        or not Bridge.isOnDuty(src)
    then
        return
    end

    local playerState = Player(src).state
    local targetState = Player(target).state
    return (
        not playerState.handsUp
        and not playerState.gettingCuffed
        and not playerState.isCuffed
        and not playerState.isCuffing
    )
        -- zipties need hands up, cuffs don't
        and (targetState.handsUp or cuffType == 'cuffs')
        and not targetState.gettingCuffed
        and not targetState.isCuffing
        and not targetState.isCuffed
end

local function uncuffCheck(src, target, cuffType)
    target = tonumber(target)
    if not target or target == src or not DoesPlayerExist(target) then
        return
    end

    local ped = GetPlayerPed(src)
    local targetPed = GetPlayerPed(target)

    if
        GetVehiclePedIsIn(ped, false) ~= 0
        or GetVehiclePedIsIn(targetPed, false) ~= 0
        or #(GetEntityCoords(ped) - GetEntityCoords(targetPed)) > 5.0
        or not lib.table.contains(cuffItems, cuffType)
        or not Bridge.isOnDuty(src)
    then
        return
    end

    local playerState = Player(src).state
    local targetState = Player(target).state
    return not playerState.handsUp
        and not playerState.gettingCuffed
        and not playerState.isCuffed
        and not playerState.isCuffing
        and targetState.isCuffed
end

RegisterNetEvent('police_job:syncAgressiveCuff', function(target, angle, cuffType, slot, heading)
    local src = source
    if not cuffCheck(src, target, cuffType) then
        return
    end

    -- cuffCheck above refuses an officer who is already mid-cuff, so isCuffing is set
    -- here, after the check, instead of on the officer's client before it fires this
    -- event -- that order made every officer fail their own check.
    local playerState = Player(src).state
    playerState:set('isCuffing', true, true)

    local attemptId = (cuffAttempt[src] or 0) + 1
    cuffAttempt[src] = attemptId

    --[[
      Belt and braces around the handshake, because isCuffing is a flag the officer
      cannot clear themselves:

        * pcall, because ox_lib REJECTS this promise -- which raises in this thread --
          when the suspect never answers: they disconnected mid-cuff, or their client
          errored inside the callback. The raise used to skip the reset below entirely,
          so the officer stayed flagged isCuffing for the rest of the session. That
          blocks every later cuff (cuffCheck refuses an officer who is already cuffing)
          AND every duty toggle (server/duty.lua refuses while isCuffing), with nothing
          short of a resource restart to clear it. server/main.lua's searchPlayer pcalls
          its own awaits for exactly this reason.

        * the watchdog, because ox_lib's timeout for a client callback is the global
          ox:callbackTimeout -- five minutes by default -- so even the rejection path
          leaves the officer stuck for minutes. The suspect's half either completes in
          AGGRESSIVE_CUFF_MS (4.5s, client/cuff.lua) or it is never coming.
    ]]
    SetTimeout(CUFF_HANDSHAKE_TIMEOUT, function()
        -- a newer cuff, or the await already returned
        if cuffAttempt[src] ~= attemptId then
            return
        end

        cuffAttempt[src] = nil
        if not DoesPlayerExist(src) then
            return
        end

        Player(src).state:set('isCuffing', false, true)
    end)

    -- src so the suspect can publish which officer is cuffing them, which is what
    -- lets every client make the officer's attachment itself.
    local ok, escaped = pcall(lib.callback.await, 'police_job:syncAgressiveCuff', target, angle, cuffType, heading, src)

    if cuffAttempt[src] == attemptId then
        cuffAttempt[src] = nil
    end

    if DoesPlayerExist(src) then
        playerState:set('isCuffing', false, true)
    end

    -- the cuff never completed, so the suspect's hands stay as they were
    if not ok or escaped then
        return
    end

    if not DoesPlayerExist(target) then
        return
    end
    Player(target).state.handsUp = false
end)

RegisterNetEvent('police_job:syncNormalCuff', function(target, angle, cuffType, slot)
    local src = source
    if not cuffCheck(src, target, cuffType) then
        return
    end
    TriggerClientEvent('police_job:syncNormalCuff', target, angle, cuffType)
end)

AddEventHandler('playerDropped', function()
    cuffAttempt[source] = nil
end)

RegisterNetEvent('police_job:uncuffPed', function(target, cuffType)
    local src = source
    if not uncuffCheck(src, target, cuffType) then
        return
    end

    local playerCuffType = Player(target).state.cuffType or 'cuffs'
    if playerCuffType ~= cuffType then
        return
    end

    TriggerClientEvent('police_job:uncuffPed', target)
end)
