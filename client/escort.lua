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
    if not ped or ped == 0 then return false end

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

function StopEscortPlayer(serverId, setIntoVeh, setIntoSeat)
    TriggerServerEvent('police_job:setPlayerEscort', serverId, false, setIntoVeh, setIntoSeat)
    LocalPlayer.state.blockHandsUp = false
    StopAnimTask(cache.ped, "amb@world_human_drinking@coffee@female@base", "base", 2.0)
end

local function escortPlayer(ped, id, onlyAnim, exitVeh)
    lib.requestAnimDict("amb@world_human_drinking@coffee@female@base")
    TaskPlayAnim(cache.ped, "amb@world_human_drinking@coffee@female@base", "base", 8.0, 8.0, -1, 50, 0, false, false, false)

    if onlyAnim then return end

    LocalPlayer.state.blockHandsUp = true

    if not id then
        id = NetworkGetPlayerIndexFromPed(ped)
    end

    TriggerServerEvent('police_job:setPlayerEscort', GetPlayerServerId(id), not IsEntityAttachedToEntity(ped, cache.ped), false, false, exitVeh)
end

local function nearbySeatVehicleCheck(ped)
    local time = GetCloudTimeAsInt()
    if time-lastNearbySeatCheck < 1 then
        return nearBySeatStatus
    end

    lastNearbySeatCheck = time

    local coords = GetEntityCoords(ped)
    local veh = lib.getClosestVehicle(coords, 4.0, true)
    nearBySeatStatus = DoesEntityExist(veh) and AreAnyVehicleSeatsFree(veh) and GetVehicleDoorLockStatus(veh) ~= 2

    return nearBySeatStatus
end

AddEventHandler('CEventOpenDoor', function()
    if not LocalPlayer.state.blockHandsUp then return end -- if not escorting

    if openingDoor then return end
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
    if not Bridge.isOnDuty() then return false end
    local ped = GetPedInVehicleSeat(entity, seat)
    return DoesEntityExist(ped) and IsPedCuffed(ped) and not playerState.invBusy
end

local function onSelectRemoveFromVeh(entity, seat)
    local ped = GetPedInVehicleSeat(entity, seat)
    if not DoesEntityExist(ped) then return end
    escortPlayer(ped, nil, false, true)
end

exports.ox_target:addGlobalVehicle({
    {
        -- seats: -1 driver, 0 passenger, 1 rear left, 2 rear right
        name = "police_job:vehicleEscortExitRearLeft",
        icon = "fa-solid fa-right-from-bracket",
        label = locale("take_out_from_vehicle"),
        distance = 1.5,
        bones = {"seat_dside_r"},
        canInteract = function(entity)
            return canInteractRemoveFromVeh(entity, 1)
        end,
        onSelect = function(data)
            onSelectRemoveFromVeh(data.entity, 1)
        end
    },
    {
        name = "police_job:vehicleEscortExitRearRight",
        icon = "fa-solid fa-right-from-bracket",
        label = locale("take_out_from_vehicle"),
        distance = 1.5,
        bones = {"seat_pside_r"},
        canInteract = function(entity)
            return canInteractRemoveFromVeh(entity, 2)
        end,
        onSelect = function(data)
            onSelectRemoveFromVeh(data.entity, 2)
        end
    }
})

exports.ox_target:addGlobalPlayer({
    {
        name = 'escort',
        icon = 'fas fa-hands-bound',
        label = locale("escort_player"),
        distance = 1.5,
        canInteract = function(entity)
            return Bridge.isOnDuty() and IsPedCuffed(entity) and not IsEntityAttachedToEntity(entity, cache.ped) and not playerState.invBusy
        end,
        onSelect = function(data)
            escortPlayer(data.entity)
        end
    },
    {
        name = 'release',
        icon = 'fas fa-hands-bound',
        label = locale("release_player"),
        distance = 1.5,
        canInteract = function(entity)
            return Bridge.isOnDuty() and IsPedCuffed(entity) and IsEntityAttachedToEntity(entity, cache.ped) and not playerState.invBusy
        end,
        onSelect = function(data)
            StopEscortPlayer(GetPlayerServerId(NetworkGetPlayerIndexFromPed(data.entity)))
        end
    },
    {
        name = "police_job:vehicleEscort",
        icon = "fa-solid fa-right-to-bracket",
        label = locale("place_in_vehicle"),
        distance = 1.5,
        canInteract = function(entity)
            local ped = cache.ped
            return Bridge.isOnDuty() and IsPedCuffed(entity) and IsEntityAttachedToEntity(entity, ped) and not playerState.invBusy and nearbySeatVehicleCheck(ped)
        end,
        onSelect = function(data)
            local coords = GetEntityCoords(cache.ped)
            local veh = lib.getClosestVehicle(coords, 4.0, true)
            if not DoesEntityExist(veh) or not AreAnyVehicleSeatsFree(veh) then return end

            local bones = {"seat_dside_r", "seat_pside_r"}
            local closestDist = nil
            local closestSeat = nil

            for i=1, #bones do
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
        end
    },
})

local isEscorted = playerState.isEscorted
local AttachEntityToEntity = AttachEntityToEntity
local IsPedWalking = IsPedWalking
local IsEntityPlayingAnim = IsEntityPlayingAnim
local IsPedRunning = IsPedRunning
local IsPedSprinting = IsPedSprinting
local TaskPlayAnim = TaskPlayAnim
local StopAnimTask = StopAnimTask

local function setEscorted(serverId)
    local dict = 'anim@move_m@prisoner_cuffed'
    local dict2 = 'anim@move_m@trash'

    while isEscorted do
        local player = GetPlayerFromServerId(serverId)
        local ped = player > 0 and GetPlayerPed(player)

        if not ped then break end

        if not IsEntityAttachedToEntity(cache.ped, ped) then
            AttachEntityToEntity(cache.ped, ped, 11816, 0.38, 0.4, 0.0, 0.0, 0.0, 0.0, false, false, true, true, 2, true)
        end

        if IsPedWalking(ped) then
            if not IsEntityPlayingAnim(cache.ped, dict, 'walk', 3) then
                lib.requestAnimDict(dict)
                TaskPlayAnim(cache.ped, dict, 'walk', 8.0, -8, -1, 1, 0.0, false, false, false)
            end
        elseif IsPedRunning(ped) or IsPedSprinting(ped) then
            if not IsEntityPlayingAnim(cache.ped, dict2, 'run', 3) then
                lib.requestAnimDict(dict2)
                TaskPlayAnim(cache.ped, dict2, 'run', 8.0, -8, -1, 1, 0.0, false, false, false)
            end
        else
            StopAnimTask(cache.ped, dict, 'walk', -8.0)
            StopAnimTask(cache.ped, dict2, 'run', -8.0)
        end

        Wait(0)
    end

    RemoveAnimDict(dict)
    RemoveAnimDict(dict2)
    playerState:set('isEscorted', false, true)
end

AddStateBagChangeHandler('isEscorted', ('player:%s'):format(cache.serverId), function(_, _, value)
    isEscorted = value

    if IsEntityAttached(cache.ped) then
        DetachEntity(cache.ped, true, false)
        StopAnimTask(cache.ped, 'anim@move_m@prisoner_cuffed', 'walk', -8.0)
        StopAnimTask(cache.ped, 'anim@move_m@trash', 'run', -8.0)
    end

    if value then setEscorted(value) end
end)

if isEscorted then
    CreateThread(function()
        setEscorted(isEscorted)
    end)
end
