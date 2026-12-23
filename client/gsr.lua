local timeEnteredWater = 0

local function checkGsr(state)
    local shot, lastShot = state.shot, state.lastShot
    if not shot then
        return
    end

    local time = GetCloudTimeAsInt()

    -- timeEnteredWater is pushed forward for as long as the ped is NOT in water, so it
    -- freezes at the moment they get in and the subtraction below reads as "how long
    -- they have been in it". (This used to also set a local `inWater = true` inside the
    -- not-in-water branch and then test it, which reads as a bug even though the
    -- timestamp is what actually does the work.)
    if not IsEntityInWater(cache.ped) then
        timeEnteredWater = time
    end

    if time - timeEnteredWater > (Config.clearGSRinWater * 60) then
        local ped = cache.ped
        ClearPedBloodDamage(ped)
        ClearPedEnvDirt(ped)
        ResetPedVisibleDamage(ped)
        lib.notify({
            type = 'inform',
            description = locale('gsr_washed_off'),
        })
        state:set('shot', false, true)
        -- washed off; without this the worn-off branch below could notify a second time
        -- about the same GSR in the same tick
        return
    end

    if time - lastShot > (Config.clearGSR * 60) then
        lib.notify({
            type = 'inform',
            description = locale('gsr_worn_off'),
        })
        state:set('shot', false, true)
    end
end

-- The evidence system used to set shot/lastShot as a side effect of banking
-- casings. It is gone, so GSR reports the shot itself. police_job:playerJustShot
-- fires on every frame the ped is shooting, hence the throttle.
local lastReport = 0

AddEventHandler('police_job:playerJustShot', function()
    local time = GetGameTimer()
    if time - lastReport < 1000 then
        return
    end

    lastReport = time

    TriggerServerEvent('police_job:markShot')
end)

CreateThread(function()
    while true do
        Wait(1000)
        local state = Player(cache.serverId).state
        checkGsr(state)
    end
end)

exports.ox_target:addGlobalPlayer({
    {
        icon = 'fa-solid fa-gun',
        label = locale('gsr_test'),
        distance = 1.5,
        canInteract = function()
            return Bridge.isOnDuty()
        end,
        onSelect = function(data)
            TriggerServerEvent('police_job:gsrTest', GetPlayerServerId(NetworkGetPlayerIndexFromPed(data.entity)))
        end,
    },
})
