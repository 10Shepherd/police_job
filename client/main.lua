Config = lib.load('data.config')
local weaponAmmoMap = lib.load('data.weaponAmmo')

--[[
  Shot detection, for the GSR test (client/gsr.lua) and for casings and projectiles
  (client/evidence.lua).

  Two things were wrong with reporting this straight off IsPedShooting every frame:

    * IsPedShooting stays true for several frames after a single trigger pull, so one
      shot raised this event a handful of times. GSR throttles that away, but evidence
      does not: each repeat dropped another casing at its own random spot within 5m and
      ran another lib.raycast.cam, which under automatic fire is a raycast per frame.

    * the loop ran at Wait(0) for the whole session even while the player was unarmed
      or holding something that fires nothing this resource records.

  The ammo count is what actually says a round left the gun, so that is what drives the
  event now -- one per shot. It does not move for a ped on infinite ammo, so a rising
  edge of IsPedShooting is kept as the fallback there: one event per burst rather than
  one per round, still far closer than one per frame.
]]
CreateThread(function()
    local lastWeapon = nil
    local lastAmmo = nil
    local wasShooting = false

    while true do
        local weapon = cache.weapon
        local ammoType = weapon and weaponAmmoMap[weapon]

        if ammoType then
            local ped = cache.ped
            local ammo = GetAmmoInPedWeapon(ped, weapon)
            local shooting = IsPedShooting(ped)

            -- a weapon swap is not a shot: the new weapon's count has nothing to do
            -- with the old one's
            if weapon ~= lastWeapon then
                lastWeapon, lastAmmo = weapon, ammo
            end

            if (lastAmmo and ammo < lastAmmo) or (shooting and not wasShooting) then
                TriggerEvent('police_job:playerJustShot', { weapon = weapon, ammo = ammoType })
            end

            lastAmmo = ammo
            wasShooting = shooting

            Wait(0)
        else
            lastWeapon, lastAmmo, wasShooting = nil, nil, false
            Wait(500)
        end
    end
end)

-- clear old state on start
AddEventHandler('onClientResourceStart', function(resource)
    if resource ~= cache.resource then
        return
    end
    LocalPlayer.state:set('isCuffed', false, true)
    LocalPlayer.state:set('isEscorted', false, true)
    -- these two are only ever true for the few seconds an aggressive cuff takes, so a
    -- restart in the middle of one would otherwise leave the player flagged busy forever
    -- and silently refuse every later cuff, hands up and duty change.
    LocalPlayer.state:set('isCuffing', false, true)
    LocalPlayer.state:set('gettingCuffed', false, true)
end)

--- Is a player sitting in this vehicle? Impounding deletes it, so it is refused while
--- anyone is inside, the officer included -- they can be sat in it themselves, and having
--- the vehicle vanish out from under them is exactly what this stops. NPC occupants do
--- not block a tow. Seat -1 is the driver, 0 upwards the passengers.
local function playerInVehicle(vehicle)
    for seat = -1, GetVehicleMaxNumberOfPassengers(vehicle) - 1 do
        local ped = GetPedInVehicleSeat(vehicle, seat)

        if ped ~= 0 and IsPedAPlayer(ped) then
            return true
        end
    end

    return false
end

exports.ox_target:addGlobalVehicle({
    {
        icon = 'fa-solid fa-car-side',
        label = locale('impound_vehicle'),
        distance = 1.5,
        canInteract = function()
            return Bridge.isOnDuty()
        end,
        onSelect = function(data)
            -- Refused here for immediate feedback and again on the server, which is the
            -- one that counts: this client cannot be trusted, and it may not have every
            -- occupant of the vehicle streamed in.
            if playerInVehicle(data.entity) then
                return Bridge.notify({
                    title = locale('impound_vehicle'),
                    description = locale('player_in_vehicle'),
                    type = 'error',
                })
            end

            local alert = lib.alertDialog({
                header = locale('impound_vehicle'),
                content = locale('impound_vehicle_alert', Config.defaultImpoundPrice),
                centered = true,
                cancel = true,
            })

            if alert ~= 'confirm' then
                return
            end

            -- No price is sent. The server reads defaultImpoundPrice for itself, so a
            -- client cannot name the reclaim price, and there is nothing for the officer
            -- to fill in either -- straight from the target option to this confirmation.
            TriggerServerEvent('police_job:impoundVehicle', VehToNet(data.entity))
        end,
    },
})
