local playerState = LocalPlayer.state
local lastNearbySeatCheck = 0
local nearBySeatStatus = false
local openingDoor = false

local NativeIsPedCuffed = IsPedCuffed
local IsEntityAttachedToEntity = IsEntityAttachedToEntity

-- cuff.lua's SetEnableHandcuffs only ever runs on the cuffed player's own client, so the
-- GTA native can read false here on the officer's client and the escort options would
-- never show up. The replicated isCuffed state bag is what cuff.lua's own target options,
-- client/jailing.lua and server/main.lua's escort check all go by, so use that first and
-- keep the native as a fallback (it also covers cuffed NPCs in vehicle seats).
local function IsPedCuffed(ped)
    if not ped or ped == 0 then
        return false
    end

    -- NetworkGetPlayerIndexFromPed returns a bogus index for a non-player ped, so confirm
    -- the ped really belongs to that player before trusting it. Only natives this resource
    -- already uses elsewhere, no ped-type native (NetworkIsPedAPlayer does not exist).
    local player = NetworkGetPlayerIndexFromPed(ped)
    if player and player ~= -1 and GetPlayerPed(player) == ped then
        local serverId = GetPlayerServerId(player)
        if serverId and serverId > 0 and Player(serverId).state.isCuffed then
            return true
        end
    end

    return NativeIsPedCuffed(ped)
end

--[[
  The officer's own motion state, published for whoever they are dragging.

  The suspect's client is the one that has to play their walk/run animation,
  because only the owner of a ped can play an animation on it that the rest of
  the server sees. It used to decide which one by reading IsPedWalking and
  IsPedRunning on the officer's ped -- but a remote ped's motion state is
  reconstructed from sync, so it arrives a network hop late and flickers
  between walking and idle while the interpolation catches up. The animation it
  picked then had to travel back, so the officer saw the suspect's legs answer
  the officer's own movement two hops late: sliding along in an idle pose, then
  moonwalking for a moment after the officer stopped. The suspect saw none of
  it, because for them both halves were local -- which is exactly why only the
  officer reported it.

  An officer knows their own motion state exactly and at once. Publishing it
  costs one replicated string per escorting officer, written only when the
  state actually changes, and it removes a hop and all of the flicker. It is
  also the same value for every client, so bystanders see the animation the
  suspect's own client is playing rather than a third guess.
]]
local escortMovePublished = nil
local escortMoveThread = false
local escorting = false

local function escortMoveOfPed(ped)
    if IsPedRunning(ped) or IsPedSprinting(ped) then
        return 'run'
    end
    if IsPedWalking(ped) then
        return 'walk'
    end
    return 'idle'
end

local function publishEscortMove(force)
    local move = escortMoveOfPed(cache.ped)
    if move == escortMovePublished and not force then
        return
    end

    escortMovePublished = move
    LocalPlayer.state:set('escortMove', move, true)
end

local function startEscortMove(serverId)
    escorting = serverId
    if escortMoveThread then
        return
    end

    escortMoveThread = true
    CreateThread(function()
        publishEscortMove(true)

        -- The server refuses an escort from an officer who is off duty or out of
        -- range, and the suspect can be released by somebody else or disconnect,
        -- none of which comes back here. The suspect's own isEscorted names the
        -- officer holding them, so it is what says whether there is still anyone
        -- to publish for; the grace period covers the hop before the first one
        -- arrives.
        local confirmBy = GetGameTimer() + 3000

        while escorting do
            Wait(50)
            publishEscortMove()

            if Player(escorting).state.isEscorted == cache.serverId then
                confirmBy = GetGameTimer() + 3000
            elseif GetGameTimer() > confirmBy then
                break
            end
        end

        escorting = false
        escortMoveThread = false
        escortMovePublished = nil
        LocalPlayer.state:set('escortMove', nil, true)
    end)
end

function StopEscortPlayer(serverId, setIntoVeh, setIntoSeat)
    TriggerServerEvent('police_job:setPlayerEscort', serverId, false, setIntoVeh, setIntoSeat)
    LocalPlayer.state.blockHandsUp = false
    escorting = false
    StopAnimTask(cache.ped, 'amb@world_human_drinking@coffee@female@base', 'base', 2.0)
end

local function escortPlayer(ped, id, onlyAnim, exitVeh)
    local serverId = nil

    --[[
      The ped is resolved to a player BEFORE anything is applied locally.

      NetworkGetPlayerIndexFromPed gives a meaningless index for a ped that is not a
      player, and the target options can hand one in: canInteractRemoveFromVeh
      deliberately lets a cuffed NPC through (IsPedCuffed falls back to the native for
      exactly that case). The server rejected the resulting server id, but by then this
      client had already played the animation and set blockHandsUp, so the officer was
      left holding nobody -- and unable to put their own hands up -- until they escorted
      a real player.

      onlyAnim is the restart/door-open path, which re-plays the animation for an escort
      that is already running and never touches the id, so it skips the check.
    ]]
    if not onlyAnim then
        if not id then
            id = NetworkGetPlayerIndexFromPed(ped)
        end

        if not id or id == -1 or GetPlayerPed(id) ~= ped then
            return lib.notify({
                title = locale('escort_player'),
                description = locale('cant_do_this'),
                type = 'error',
            })
        end

        serverId = GetPlayerServerId(id)
        if not serverId or serverId <= 0 then
            return lib.notify({
                title = locale('escort_player'),
                description = locale('cant_do_this'),
                type = 'error',
            })
        end
    end

    lib.requestAnimDict('amb@world_human_drinking@coffee@female@base')
    TaskPlayAnim(
        cache.ped,
        'amb@world_human_drinking@coffee@female@base',
        'base',
        8.0,
        8.0,
        -1,
        50,
        0,
        false,
        false,
        false
    )

    if onlyAnim then
        return
    end

    LocalPlayer.state.blockHandsUp = true

    local starting = not IsEntityAttachedToEntity(ped, cache.ped)

    -- Publish from here rather than when the server answers: the suspect's
    -- client needs a value to read the moment it is told to attach, and one
    -- that is already correct if the officer is walking when they grab them.
    if starting then
        startEscortMove(serverId)
    else
        escorting = false
    end

    TriggerServerEvent('police_job:setPlayerEscort', serverId, starting, false, false, exitVeh)
end

local function nearbySeatVehicleCheck(ped)
    local time = GetCloudTimeAsInt()
    if time - lastNearbySeatCheck < 1 then
        return nearBySeatStatus
    end

    lastNearbySeatCheck = time

    local coords = GetEntityCoords(ped)
    local veh = lib.getClosestVehicle(coords, 4.0, true)
    nearBySeatStatus = DoesEntityExist(veh) and AreAnyVehicleSeatsFree(veh) and GetVehicleDoorLockStatus(veh) ~= 2

    return nearBySeatStatus
end

AddEventHandler('CEventOpenDoor', function()
    if not LocalPlayer.state.blockHandsUp then
        return
    end -- if not escorting

    if openingDoor then
        return
    end
    openingDoor = true

    while IsPedOpeningADoor(cache.ped) do
        Wait(100)
    end

    openingDoor = false

    if LocalPlayer.state.blockHandsUp then
        escortPlayer(cache.ped, nil, true) -- restart anim
    end
end)

local function canInteractRemoveFromVeh(entity, seat)
    if not Bridge.isOnDuty() then
        return false
    end
    local ped = GetPedInVehicleSeat(entity, seat)
    return DoesEntityExist(ped) and IsPedCuffed(ped) and not playerState.invBusy
end

local function onSelectRemoveFromVeh(entity, seat)
    local ped = GetPedInVehicleSeat(entity, seat)
    if not DoesEntityExist(ped) then
        return
    end
    escortPlayer(ped, nil, false, true)
end

exports.ox_target:addGlobalVehicle({
    {
        -- seats: -1 driver, 0 passenger, 1 rear left, 2 rear right
        name = 'police_job:vehicleEscortExitRearLeft',
        icon = 'fa-solid fa-right-from-bracket',
        label = locale('take_out_from_vehicle'),
        distance = 1.5,
        bones = { 'seat_dside_r' },
        canInteract = function(entity)
            return canInteractRemoveFromVeh(entity, 1)
        end,
        onSelect = function(data)
            onSelectRemoveFromVeh(data.entity, 1)
        end,
    },
    {
        name = 'police_job:vehicleEscortExitRearRight',
        icon = 'fa-solid fa-right-from-bracket',
        label = locale('take_out_from_vehicle'),
        distance = 1.5,
        bones = { 'seat_pside_r' },
        canInteract = function(entity)
            return canInteractRemoveFromVeh(entity, 2)
        end,
        onSelect = function(data)
            onSelectRemoveFromVeh(data.entity, 2)
        end,
    },
})

exports.ox_target:addGlobalPlayer({
    {
        name = 'escort',
        icon = 'fas fa-hands-bound',
        label = locale('escort_player'),
        distance = 1.5,
        canInteract = function(entity)
            return Bridge.isOnDuty()
                and IsPedCuffed(entity)
                and not IsEntityAttachedToEntity(entity, cache.ped)
                and not playerState.invBusy
        end,
        onSelect = function(data)
            escortPlayer(data.entity)
        end,
    },
    {
        name = 'release',
        icon = 'fas fa-hands-bound',
        label = locale('release_player'),
        distance = 1.5,
        canInteract = function(entity)
            return Bridge.isOnDuty()
                and IsPedCuffed(entity)
                and IsEntityAttachedToEntity(entity, cache.ped)
                and not playerState.invBusy
        end,
        onSelect = function(data)
            StopEscortPlayer(GetPlayerServerId(NetworkGetPlayerIndexFromPed(data.entity)))
        end,
    },
    {
        name = 'police_job:vehicleEscort',
        icon = 'fa-solid fa-right-to-bracket',
        label = locale('place_in_vehicle'),
        distance = 1.5,
        canInteract = function(entity)
            local ped = cache.ped
            return Bridge.isOnDuty()
                and IsPedCuffed(entity)
                and IsEntityAttachedToEntity(entity, ped)
                and not playerState.invBusy
                and nearbySeatVehicleCheck(ped)
        end,
        onSelect = function(data)
            local coords = GetEntityCoords(cache.ped)
            local veh = lib.getClosestVehicle(coords, 4.0, true)
            if not DoesEntityExist(veh) or not AreAnyVehicleSeatsFree(veh) then
                return
            end

            local bones = { 'seat_dside_r', 'seat_pside_r' }
            local closestDist = nil
            local closestSeat = nil

            for i = 1, #bones do
                local dist = #(coords - GetEntityBonePosition_2(veh, GetEntityBoneIndexByName(veh, bones[i])))
                if (not closestDist or not closestSeat or dist < closestDist) and IsVehicleSeatFree(veh, i) then
                    closestSeat = i
                    closestDist = dist
                end
            end

            if not closestSeat and IsVehicleSeatFree(veh, 0) then
                closestSeat = 0
            elseif not closestSeat then
                return
            end

            StopEscortPlayer(GetPlayerServerId(NetworkGetPlayerIndexFromPed(data.entity)), VehToNet(veh), closestSeat)
        end,
    },
})

local isEscorted = playerState.isEscorted
--- Bumped on every isEscorted change, so a loop below can tell it has been superseded.
---
--- isEscorted holds the escorting officer's server id, and it can go straight from one
--- officer to another with no false in between -- a suspect handed over, or grabbed by
--- a second officer. Both loops read the same `isEscorted`, so the old one kept running
--- next to the new one: two per-frame threads re-asserting the attachment and tasking
--- animations against each other, and whichever ended first published isEscorted =
--- false and ended an escort that was still live.
local escortGeneration = 0
local AttachEntityToEntity = AttachEntityToEntity
local IsPedWalking = IsPedWalking
local IsEntityPlayingAnim = IsEntityPlayingAnim
local IsPedRunning = IsPedRunning
local IsPedSprinting = IsPedSprinting
local TaskPlayAnim = TaskPlayAnim
local StopAnimTask = StopAnimTask

--- What the officer dragging this player is doing, from the officer's own
--- client where it is exact, falling back to their ped for the frames before
--- the first value has replicated.
local function escortMoveOf(serverId, officerPed)
    local published = Player(serverId).state.escortMove
    if published then
        return published
    end

    return escortMoveOfPed(officerPed)
end

---@param serverId number the escorting officer
---@param generation number the value of escortGeneration when this loop was started
local function setEscorted(serverId, generation)
    local dict = 'anim@move_m@prisoner_cuffed'
    local dict2 = 'anim@move_m@trash'

    -- Both dictionaries up front. Streaming them on the first transition stalled
    -- this loop exactly when the officer started moving, which showed up as the
    -- suspect being dragged along in the wrong animation for as long as the load
    -- took.
    lib.requestAnimDict(dict)
    lib.requestAnimDict(dict2)

    local move = nil

    while isEscorted and generation == escortGeneration do
        local player = GetPlayerFromServerId(serverId)
        local ped = player > 0 and GetPlayerPed(player)

        if not ped then
            break
        end

        -- client/attachments.lua holds the parameters and applies this on every
        -- client, which is what makes the officer see the suspect being dragged
        -- rather than walking off on their own. This is the suspect's own
        -- per-frame re-assert: anything that breaks the attachment on their
        -- machine (a ragdoll, a vehicle) would otherwise leave them adrift until
        -- the shared loop next comes round.
        AssertPedAttachment(cache.serverId, 'escort', serverId)

        local current = escortMoveOf(serverId, ped)

        if current == 'walk' then
            if not IsEntityPlayingAnim(cache.ped, dict, 'walk', 3) then
                TaskPlayAnim(cache.ped, dict, 'walk', 8.0, -8, -1, 1, 0.0, false, false, false)
            end
        elseif current == 'run' then
            if not IsEntityPlayingAnim(cache.ped, dict2, 'run', 3) then
                TaskPlayAnim(cache.ped, dict2, 'run', 8.0, -8, -1, 1, 0.0, false, false, false)
            end
        elseif current ~= move then
            -- Only on the transition. Calling these every frame while the officer
            -- stands still re-issued a stop task 60 times a second.
            StopAnimTask(cache.ped, dict, 'walk', -8.0)
            StopAnimTask(cache.ped, dict2, 'run', -8.0)
        end

        move = current

        Wait(0)
    end

    RemoveAnimDict(dict)
    RemoveAnimDict(dict2)

    -- A superseded loop leaves the flag alone: the escort it was running is over, but
    -- the one that replaced it is not.
    if generation ~= escortGeneration then
        return
    end

    playerState:set('isEscorted', false, true)
end

AddStateBagChangeHandler('isEscorted', ('player:%s'):format(cache.serverId), function(_, _, value)
    isEscorted = value
    escortGeneration = escortGeneration + 1

    local generation = escortGeneration

    if IsEntityAttached(cache.ped) then
        DetachEntity(cache.ped, true, false)
        StopAnimTask(cache.ped, 'anim@move_m@prisoner_cuffed', 'walk', -8.0)
        StopAnimTask(cache.ped, 'anim@move_m@trash', 'run', -8.0)
    end

    if value then
        setEscorted(value, generation)
    end
end)

if isEscorted then
    CreateThread(function()
        escortGeneration = escortGeneration + 1
        setEscorted(isEscorted, escortGeneration)
    end)
end
