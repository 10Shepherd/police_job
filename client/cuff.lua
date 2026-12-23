local isCuffed = false
local currentCuffType = 'cuffs'
local searching = false

-- Hashed once at load rather than on every search.
local searchWeapons = {}
for name, label in pairs(lib.load('data.searchWeapons')) do
    searchWeapons[#searchWeapons + 1] = { hash = joaat(name), label = label }
end
local npwd = GetResourceState('npwd') == 'started'

local cuffSounds = {
    cuffs = { 'cuff', 'uncuff' },
    zipties = { 'zip', 'unzip' },
}
local cuffModels = {
    cuffs = `police_cuffs`,
    zipties = `police_zip_tie_positioned`,
}
local cuffAnims = {
    back = {
        dict = 'mp_arresting',
        name = 'idle',
    },
    front = {
        dict = 'anim@move_m@prisoner_cuffed',
        name = 'idle',
    },
}
local cuffInfo = {
    cuffs = {
        back = {
            pos = vec3(0.0, 0.07, 0.03),
            rot = vec3(10.0, 115.0, -65.0),
        },
        front = {
            pos = vec3(-0.025, 0.0, 0.085),
            rot = vec3(10.0, 75.0, 0.0),
        },
    },
    zipties = {
        back = {
            pos = vec3(0.01, 0.06, 0.035),
            rot = vec3(-90.0, 110.0, -65.0),
        },
        front = {
            pos = vec3(-0.02, 0.0, 0.085),
            rot = vec3(100.0, 75.0, 0.0),
        },
    },
}

local handsUpStatus = false
local holdingHands = false
--- How long the hands-up key has to be held to kneel instead of just raising hands.
local HANDS_UP_HOLD_MS = 2000
local handsAnimType = 'hu'
local handsAnim = {
    hu = {
        dict = 'missminuteman_1ig_2',
        name = 'handsup_enter',
    },
    huk = {
        dict = 'random@arrests@busted',
        name = 'idle_c',
    },
    hukEnter = {
        dict = 'random@arrests',
        name = 'kneeling_arrest_idle',
    },
    hukEnter2 = {
        dict = 'random@arrests@busted',
        name = 'enter',
    },
}

local function handsUpGround(ped)
    if not handsUpStatus then
        return
    end
    lib.requestAnimDict('random@arrests')
    TaskPlayAnim(ped, 'random@arrests', 'kneeling_arrest_idle', 1.0, 1.0, -1, 2, 0, false, false, false)
    Wait(1000)

    if handsUpStatus then
        TaskPlayAnim(ped, 'random@arrests@busted', 'enter', 1.0, 1.0, -1, 2, 0, false, false, false)
        Wait(1000)
    end
    RemoveAnimDict('random@arrests')
end

local function toggleHandsUp(status, animType)
    local state = Player(cache.serverId).state
    if state.gettingCuffed or state.isCuffed or state.isCuffing or state.isInEmote then
        return
    end

    if npwd then
        exports.npwd:setPhoneDisabled(status)
    end

    exports.ox_target:disableTargeting(status)
    state:set('handsUp', status, true)
    handsUpStatus = status
    local ped = cache.ped

    if status then
        local anim = handsAnim[animType]
        local huk = animType == 'huk'
        local flag = huk and 1 or 50
        local blendIn = huk and 1.5 or 8.0
        handsAnimType = animType

        lib.requestAnimDict(anim.dict)
        if huk then
            handsUpGround(ped)
        end

        if not handsUpStatus then
            return
        end
        TaskPlayAnim(ped, anim.dict, anim.name, blendIn, 8.0, -1, flag, 0, false, false, false)

        DisablePlayerFiring(cache.playerId, true)
        lib.disableControls:Add(140, 141, 142, 25, 24, 257)
        LocalPlayer.state.invBusy = true

        CreateThread(function()
            while handsUpStatus do
                Wait(0)
                lib.disableControls()
            end
        end)

        -- The dictionary is NOT released here any more. These animations loop for as
        -- long as the player's hands are up, and letting go of the dict in the same
        -- frame the task starts lets the game stream it back out mid-animation (the
        -- same thing hwrp_smallresources' weapondraw.lua spells out). It is released
        -- on the way back down instead.
        return
    end

    for _, anim in pairs(handsAnim) do
        if IsEntityPlayingAnim(ped, anim.dict, anim.name, 3) then
            StopAnimTask(ped, anim.dict, anim.name, 4.0)
        end
        RemoveAnimDict(anim.dict)
    end
    DisablePlayerFiring(cache.playerId, false)
    lib.disableControls:Remove(140, 141, 142, 25, 24, 257)
    LocalPlayer.state.invBusy = false
end

local function playsound(entity, sound)
    -- Bounded: an audio bank that never loads -- a missing audiodirectory, or the slot
    -- being held by something else -- used to spin this at frame rate forever, hanging
    -- whichever thread called it (the cuff watchdog, among others) for good.
    local giveUpAt = GetGameTimer() + 2000
    while not RequestScriptAudioBank('audiodirectory/nd_police', false) do
        if GetGameTimer() > giveUpAt then
            return
        end
        Wait(50)
    end

    local soundId = GetSoundId()

    PlaySoundFromEntity(soundId, sound, entity, 'nd_police_soundset', true)
    ReleaseSoundId(soundId)

    -- Let go of the bank once the sound has had time to play; releasing it in the same
    -- frame it started can cut it off.
    SetTimeout(2000, function()
        ReleaseNamedScriptAudioBank('audiodirectory/nd_police')
    end)
end

local function playAnimation(ped, dict, name)
    TaskPlayAnim(ped, dict, name, 5.0, 5.0, -1, 49, 0, 0, 0, 0)
end

local function disablePlayer(ped, animDict, animName)
    playAnimation(ped, animDict, animName)
    SetEnableHandcuffs(ped, true)
    SetCurrentPedWeapon(ped, `WEAPON_UNARMED`, true)
    DisablePlayerFiring(cache.playerId, true)

    -- Settle before the caller checks the animation again, but give up the wait
    -- the moment the cuffs come off. This runs inside the watchdog loop that also
    -- notices the uncuff, and a flat Wait(1000) there meant an uncuff landing in
    -- this window was acted on up to a second late: the suspect stood cuffed while
    -- the officer was already taking them off, and b_uncuff then played that much
    -- later than the a_uncuff it is supposed to pair with.
    local settleAt = GetGameTimer() + 1000
    while isCuffed and GetGameTimer() < settleAt do
        Wait(50)
    end
end

local function enablePlayer(ped, entity)
    local sound = cuffSounds[currentCuffType]
    if sound and entity then
        playsound(entity or cache.ped, sound[2])
        DeleteEntity(entity)
    end

    SetEnableHandcuffs(ped, false)
    ClearPedTasks(ped)
    DisablePlayerFiring(cache.playerId, false)
    local state = Player(cache.serverId).state
    state:set('isCuffed', false, true)
    isCuffed = false
end

local function setCuffed(enabled, angle, cuffType)
    if not enabled or isCuffed then
        isCuffed = false
        local state = Player(cache.serverId).state
        state:set('isCuffed', false, true)
        state:set('cuffType', false, true)
        exports.ox_target:disableTargeting(false)
        return npwd and exports.npwd:setPhoneDisabled(false)
    end

    toggleHandsUp(false)

    local ped = cache.ped
    local model = cuffModels[cuffType]
    local anim = cuffAnims[angle]
    local position = cuffInfo[cuffType]?[angle]
    if not model or not anim or not position then
        return
    end

    currentCuffType = cuffType

    -- melee (140/141/142), aim (25) and vehicle steering (59) are blocked for both cuff
    -- types. Real handcuffs pin the arms behind the back, so cuffs also take movement
    -- away entirely; zipties are improvised restraints and leave the player able to walk,
    -- which is the only behavioural difference between the two.
    local disabledControls = { 140, 141, 142, 25, 59 }

    if cuffType == 'cuffs' then
        -- 21 sprint, 22 jump, 30/31 analog move, 32-35 keyboard move
        local noMovement = { 21, 22, 30, 31, 32, 33, 34, 35 }
        for i = 1, #noMovement do
            disabledControls[#disabledControls + 1] = noMovement[i]
        end
    end

    local pos, rot = position.pos, position.rot
    local state = Player(cache.serverId).state
    state:set('isCuffed', true, true)
    state:set('cuffType', cuffType, true)
    exports.ox_target:disableTargeting(true)

    if npwd then
        exports.npwd:setPhoneDisabled(true)
    end

    -- CreateObject returns 0 for a model that isn't streamed in yet, so the cuffs prop
    -- could silently fail to appear: registering the ytyp doesn't load the drawable.
    -- pcall'd because lib.requestModel raises if the stream assets are missing, and
    -- losing the prop is better than aborting the whole cuff.
    pcall(lib.requestModel, model, 5000)

    local entity = CreateObject(model, 0, 0, 0, true, true, true)
    AttachEntityToEntity(
        entity,
        ped,
        GetPedBoneIndex(ped, 0x49D9),
        pos.x,
        pos.y,
        pos.z,
        rot.x,
        rot.y,
        rot.z,
        true,
        true,
        false,
        true,
        1,
        true
    )
    ClearPedTasksImmediately(ped)
    lib.requestAnimDict(anim.dict)

    isCuffed = true
    local veh = nil
    local preventExitVeh = false
    local sound = cuffSounds[currentCuffType]

    if sound and entity ~= 0 then
        CreateThread(function()
            while not DoesEntityExist(entity) do
                Wait(0)
            end
            Wait(500)
            playsound(entity, sound[2])
        end)
    end

    CreateThread(function()
        lib.disableControls:Add(disabledControls)
        disablePlayer(ped, anim.dict, anim.name)

        while isCuffed do
            Wait(0)
            lib.disableControls()
            local vehEntering = GetVehiclePedIsEntering(ped)

            if vehEntering ~= 0 then
                local seat = GetSeatPedIsTryingToEnter(ped)
                if GetVehicleDoorAngleRatio(vehEntering, seat + 1) < 0.2 then
                    ClearPedTasks(ped)
                end
            end

            if veh and preventExitVeh then
                DisableControlAction(0, 23, true)
                DisableControlAction(0, 75, true)
            end
        end
    end)

    CreateThread(function()
        while isCuffed do
            Wait(200)
            ped = cache.ped
            veh = cache.vehicle

            -- (cache.seat or 0): ox_lib sets cache.seat to `false` -- not nil -- whenever
            -- the seat is not known yet, and `false + 1` raises, which killed this whole
            -- watchdog thread and with it the control lock on a cuffed player.
            if veh then
                preventExitVeh = GetVehicleDoorAngleRatio(veh, (cache.seat or 0) + 1) < 0.2
            end

            if not IsEntityPlayingAnim(ped, anim.dict, anim.name, 3) then
                disablePlayer(ped, anim.dict, anim.name)
            end
            if IsPedUsingActionMode(ped) then
                SetPedUsingActionMode(ped, false, -1, 'DEFAULT_ACTION')
            end
        end

        lib.disableControls:Remove(disabledControls)
        enablePlayer(ped, entity)

        lib.requestAnimDict('mp_arresting')
        local coords = GetEntityCoords(ped)
        local rot = GetEntityRotation(ped)
        if angle == 'back' then
            TaskPlayAnimAdvanced(
                ped,
                'mp_arresting',
                'b_uncuff',
                coords.x,
                coords.y,
                coords.z,
                rot.x,
                rot.y,
                rot.z,
                8.0,
                8.0,
                2500,
                33,
                0.6
            )
        else
            TaskPlayAnimAdvanced(
                ped,
                'mp_arresting',
                'b_uncuff',
                coords.x,
                coords.y,
                coords.z,
                rot.x,
                rot.y,
                rot.z,
                1.0,
                1.0,
                1300,
                33,
                0.68
            )
        end
    end)
end

local function getAngle(ped, targetPed, pedCoords, targetPedCoords)
    local targetForwardVector = GetEntityForwardVector(targetPed)
    local vectorToPed = pedCoords - targetPedCoords

    local normalizedPed = vectorToPed / #vectorToPed
    local normalizedTarget = targetForwardVector / #targetForwardVector

    local dotProduct = normalizedPed.x * normalizedTarget.x
        + normalizedPed.y * normalizedTarget.y
        + normalizedPed.z * normalizedTarget.z
    return dotProduct > 0 and 'front' or 'back'
end

local function normalCuffPlayer(ped, targetPed, targetPlayer, cuffType, slot)
    local dict = 'mp_arresting'
    local coords = GetEntityCoords(ped)
    local targetState = Player(targetPlayer).state
    if targetState.gettingCuffed or targetState.isCuffing or targetState.isCuffed then
        return
    end

    local angle = getAngle(ped, targetPed, coords, GetEntityCoords(targetPed))

    -- Load before the handshake, not after it. Streaming a dictionary takes
    -- anything from nothing to half a second, and doing it here put that
    -- straight between the suspect striking their pose and the officer starting
    -- theirs, on top of the fixed Wait(100) guess at the round trip.
    lib.requestAnimDict(dict)
    TriggerServerEvent('police_job:syncNormalCuff', targetPlayer, angle, cuffType, slot)

    -- Start when the suspect actually does. Their isCuffed arrives one hop after
    -- they go into the cuffed pose, so waiting for it costs the officer the hop
    -- they were already guessing at and lines the two halves up on both screens
    -- instead of letting them drift apart by the round trip. Capped, and the
    -- animation plays either way, so a cuff the server refuses still looks the
    -- same as it always did.
    local startAt = GetGameTimer() + 1500
    while GetGameTimer() < startAt do
        if Player(targetPlayer).state.isCuffed then
            break
        end
        Wait(10)
    end

    playAnimation(ped, dict, 'a_uncuff')
    Wait(1000)
    ClearPedTasks(ped)
end

--[[
  One length for both halves of mp_arrest_paired. cop_p2_back_left (officer) and
  crook_p2_back_left (suspect) are one motion, but they were played for 4000 and
  4500 ms, and the suspect's SetTimeout that ends the cuff used a third literal
  4500. So the officer dropped out of the arrest into idle half a second before
  the suspect stopped struggling -- while still attached behind them, because the
  attachment only lets go when `gettingCuffed` clears, which is that timeout plus
  a hop. Change this one value and all three stay in step.
]]
local AGGRESSIVE_CUFF_MS = 4500

local function agressiveCuffPlayer(ped, targetPed, targetPlayer, cuffType, slot)
    local dict = 'mp_arrest_paired'
    local coords = GetEntityCoords(ped)
    local heading = GetEntityHeading(ped)
    local targetState = Player(targetPlayer).state
    if targetState.gettingCuffed or targetState.isCuffing or targetState.isCuffed then
        return
    end

    -- isCuffing ("this officer is busy mid-cuff") is set by server/cuff.lua once it has
    -- accepted the cuff. Setting it here instead meant the replicated value reached the
    -- server ahead of this event, and the server's cuffCheck -- which refuses anyone who
    -- is already cuffing -- then rejected every aggressive cuff the officer asked for.

    -- Loaded before the handshake: see normalCuffPlayer above.
    lib.requestAnimDict(dict)
    TriggerServerEvent('police_job:syncAgressiveCuff', targetPlayer, 'back', cuffType, slot, heading)

    -- the server refuses the cuff when the officer is off duty, out of range, or the
    -- target is already being cuffed, and then nothing ever sets gettingCuffed. Give up
    -- instead of spinning here forever. Nothing has been started yet to undo, and an
    -- officer who is refused now plays no animation at all rather than one that gets
    -- cut off.
    local giveUpAt = GetGameTimer() + 3000
    while not targetState.gettingCuffed do
        if GetGameTimer() > giveUpAt then
            return
        end
        targetState = Player(targetPlayer).state
        Wait(10)
    end

    --[[
      cop_p2_back_left and crook_p2_back_left are the two halves of one motion,
      and the attachment is what holds the officer in the place that motion
      assumes. They used to start at different times: the animation after a fixed
      Wait(100) plus however long the dictionary took to stream, the attachment
      only once gettingCuffed had made the full round trip -- two hops later.

      On the officer's own screen the attachment is applied locally and instantly,
      so the pair looked right to them whatever the timing, and only the suspect
      saw it come apart: the officer's pose reached them at one moment and the
      officer's position at another, so the cop stood off to the side playing an
      arrest at nothing and then snapped into place part way through it.

      Start both in the same frame, once the suspect has actually struck their
      half, so what reaches them is one coherent motion.
    ]]
    TaskPlayAnim(ped, dict, 'cop_p2_back_left', 8.0, -8.0, AGGRESSIVE_CUFF_MS, 33, 0, false, false, false)

    --[[
      Re-assert every frame, the way the escorted suspect does in
      client/escort.lua, and for the same reason.

      This is the officer's own client, and the officer is the ped that gets
      attached for a cuff -- the pair is keyed the other way round from an escort.
      The owner of an attached ped is the one whose re-assert matters: it is the
      machine that would otherwise resume sending position updates for that ped
      and hand every other client something to dead-reckon from.

      It used to assert once here and then poll at 100 ms without touching the
      attachment again, so anything that broke it on this machine -- the arrest
      task itself, a ragdoll, a shove -- left the officer adrift until the shared
      250 ms loop in client/attachments.lua next came round, over and over for the
      length of the cuff. On the officer's own screen their ped is where their own
      camera says it is, so this was invisible to them and the suspect watched the
      officer slide away and snap back. Every frame, as the escort does, is what
      actually holds it.
    ]]
    while targetState.gettingCuffed do
        AssertPedAttachment(cache.serverId, 'cuff', targetPlayer)
        targetState = Player(targetPlayer).state
        Wait(0)
    end

    -- true, false to match client/attachments.lua's release and every other
    -- ped detach on this server; a bare DetachEntity(ped) leaves both flags off.
    DetachEntity(ped, true, false)

    if IsEntityPlayingAnim(ped, dict, 'cop_p2_back_left', 3) then
        StopAnimTask(ped, dict, 'cop_p2_back_left', 2.0)
    end
end

local function IsPedCuffed(ped)
    local targetPlayer = GetPlayerServerId(NetworkGetPlayerIndexFromPed(ped))
    local targetState = Player(targetPlayer).state
    return targetState.isCuffed
end

local function canCuffPed(ped, cuffType)
    local anim = handsAnim['hu']
    if IsEntityPlayingAnim(ped, anim.dict, anim.name, 3) then
        return true, false
    end

    anim = handsAnim['huk']
    if IsEntityPlayingAnim(ped, anim.dict, anim.name, 3) or cuffType == 'cuffs' then
        return true, true
    end
end

local function uncuffPed(ped, cuffType)
    if not ped or not DoesEntityExist(ped) then
        return
    end

    local serverId = GetPlayerServerId(NetworkGetPlayerIndexFromPed(ped))

    --[[
      mp_arresting's a_uncuff and b_uncuff are a pair: the officer's half of
      taking the cuffs off, and the suspect's half of having them taken off.
      setCuffed plays b_uncuff the moment the suspect is told to uncuff, and the
      officer used to ask for that only after a_uncuff had run its full second
      and their tasks had been cleared -- so the suspect's half started a second
      and a network hop after the other half had already finished. The officer
      saw their own animation play out correctly, which is why it looked fine
      from there.

      Ask first, with the dictionary already loaded, then play. The escort is
      released before the uncuff request because the server refuses to release
      anyone who is not cuffed, and the suspect stops being cuffed as soon as
      they act on it.
    ]]
    lib.requestAnimDict('mp_arresting')
    StopEscortPlayer(serverId)
    TriggerServerEvent('police_job:uncuffPed', serverId, cuffType)

    playAnimation(cache.ped, 'mp_arresting', 'a_uncuff')
    Wait(1000)
    ClearPedTasks(cache.ped)
end

local function cuffPed(ped, cuffType, slot)
    if not ped or not DoesEntityExist(ped) then
        return
    end

    local allow, agressive = canCuffPed(ped, cuffType)
    if not allow then
        return
    end

    local player = GetPlayerServerId(NetworkGetPlayerIndexFromPed(ped))

    if agressive then
        agressiveCuffPlayer(cache.ped, ped, player, cuffType, slot)
    else
        normalCuffPlayer(cache.ped, ped, player, cuffType, slot)
    end
end

local function getTargetPed()
    local coords = GetEntityCoords(cache.ped)
    local player = lib.getClosestPlayer(coords, 1.5, false)
    return player and GetPlayerPed(player)
end

lib.callback.register('police_job:syncAgressiveCuff', function(angle, cuffType, heading, officerId)
    local ped = cache.ped
    local coords = GetEntityCoords(ped)
    local dict = 'mp_arrest_paired'
    local escaped = false

    SetEntityHeading(ped, heading)
    Wait(10)

    -- Loaded before gettingCuffed is published, because the officer starts their
    -- half of the pair off that flag: it has to mean "in the pose now", not "about
    -- to stream a dictionary and then get into the pose".
    lib.requestAnimDict(dict)

    -- The officer's id rather than a bare true: every client needs to know which
    -- officer is attached to this suspect so it can make that attachment itself,
    -- since the game does not sync it. Everything that reads this key only tests
    -- it for truth. See client/attachments.lua.
    local state = Player(cache.serverId).state
    state:set('gettingCuffed', officerId or true, true)
    TaskPlayAnim(ped, dict, 'crook_p2_back_left', 8.0, -8.0, AGGRESSIVE_CUFF_MS, 33, 0, false, false, false)

    --[[
      One outcome wins, whichever lands first.

      The timeout below used to read `escaped`, which was only assigned on the line
      after it was scheduled -- so if the skill check ever outlasted AGGRESSIVE_CUFF_MS
      the timeout cuffed the suspect with `escaped` still false, and the check then
      reported an escape anyway. The suspect ended up cuffed AND still flagged handsUp,
      because the officer's server handler skips clearing handsUp when this callback
      says they got away.

      Failing the check early is deliberately left to the timeout, exactly as before:
      the suspect stays in the struggle animation for the full AGGRESSIVE_CUFF_MS and
      the cuffs land when the officer's half of the paired animation finishes.
    ]]
    local resolved = false

    SetTimeout(AGGRESSIVE_CUFF_MS, function()
        if resolved then
            return
        end
        resolved = true

        state:set('gettingCuffed', false, true)
        setCuffed(true, angle, cuffType)
    end)

    escaped = lib.skillCheck('hard')

    -- the cuffs already landed while the check was still open, so they stand
    if resolved then
        return false
    end

    if escaped then
        resolved = true
        state:set('gettingCuffed', false, true)
        StopAnimTask(ped, dict, 'crook_p2_back_left', 2.0)
    end

    return escaped
end)

--- Every weapon the ped is carrying, holstered or in hand.
---
--- The search used to read GetCurrentPedWeapon, which only ever reports what is in a
--- ped's hands -- and anybody who can be searched has already been put to WEAPON_UNARMED,
--- by disablePlayer above when they are cuffed or by the game itself when their hands go
--- up. So the drawn weapon was always WEAPON_UNARMED and every search came back "No
--- weapon found". No native dumps a ped's weapons, so this walks data/searchWeapons.lua.
---@param ped number
---@return { label: string, ammo: number }[]
local function listPedWeapons(ped)
    local found = {}

    if not ped or ped == 0 or not DoesEntityExist(ped) then
        return found
    end

    for i = 1, #searchWeapons do
        local weapon = searchWeapons[i]

        if HasPedGotWeapon(ped, weapon.hash, false) then
            -- a game label key resolves to the officer's own language; an add-on weapon's
            -- plain name does not resolve and is shown as written (GetLabelText says NULL)
            local text = GetLabelText(weapon.label)

            found[#found + 1] = {
                label = text ~= 'NULL' and text or weapon.label,
                ammo = GetAmmoInPedWeapon(ped, weapon.hash) or 0,
            }
        end
    end

    return found
end

--- Answers the officer's search with what this player is carrying. Asked of the searched
--- player's own client because it owns their ped, so it is the one that can see every
--- weapon on it rather than only whatever has been synced to the officer.
lib.callback.register('police_job:searchWeapons', function()
    return listPedWeapons(cache.ped)
end)

--- One list out of the officer's own reading of the ped and the answer from the searched
--- player's client, keeping the higher round count where the two disagree.
local function mergeWeaponLists(...)
    local byLabel = {}
    local order = {}

    for i = 1, select('#', ...) do
        local list = select(i, ...)

        if type(list) == 'table' then
            for _, weapon in ipairs(list) do
                local label = type(weapon) == 'table' and weapon.label or nil

                if type(label) == 'string' and label ~= '' then
                    local ammo = math.max(0, math.floor(tonumber(weapon.ammo) or 0))
                    local existing = byLabel[label]

                    if not existing then
                        byLabel[label] = { label = label, ammo = ammo }
                        order[#order + 1] = label
                    elseif ammo > existing.ammo then
                        existing.ammo = ammo
                    end
                end
            end
        end
    end

    local merged = {}
    for i = 1, #order do
        merged[i] = byLabel[order[i]]
    end

    table.sort(merged, function(a, b)
        return a.label < b.label
    end)

    return merged
end

local function formatWeaponList(weapons)
    local lines = {}

    for i = 1, #weapons do
        local weapon = weapons[i]

        -- melee and the carried cans report no ammo, so they get no round count
        lines[i] = weapon.ammo > 0 and locale('search_weapon_line', weapon.label, weapon.ammo)
            or locale('search_weapon_line_no_ammo', weapon.label)
    end

    return table.concat(lines, '\n')
end

--- Asks the player being searched to write down what they are carrying, and returns it
--- to the officer. There is no inventory on this server, so the player themselves is the
--- only source for what they have on them.
lib.callback.register('police_job:searchPrompt', function(officerName)
    local answered = false

    -- someone who never touches the dialog would otherwise leave the officer waiting
    -- until ox_lib's callback timeout errors out, so close it ourselves and answer empty.
    SetTimeout((Config.searchTimeout or 30) * 1000, function()
        if answered then
            return
        end
        lib.closeInputDialog()
    end)

    local input = lib.inputDialog(locale('search_player'), {
        {
            type = 'textarea',
            label = locale('search_prompt_label'),
            description = locale('search_prompt_description', officerName or 'An officer'),
            placeholder = locale('search_prompt_placeholder'),
            autosize = true,
            maxLength = 400,
        },
    })

    answered = true

    local items = input and input[1]
    if type(items) ~= 'string' then
        return
    end

    items = items:match('^%s*(.-)%s*$')
    if items == '' then
        return
    end

    return items
end)

RegisterNetEvent('police_job:syncNormalCuff', function(angle, cuffType)
    setCuffed(true, angle, cuffType)
end)

RegisterNetEvent('police_job:uncuffPed', function()
    setCuffed(false)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource then
        return
    end
    enablePlayer(cache.ped)

    local pool = GetGamePool('CObject')
    for i = 1, #pool do
        local obj = pool[i]
        local model = GetEntityModel(obj)
        for _, cuffModel in pairs(cuffModels) do
            if model == cuffModel and NetworkGetEntityOwner(obj) == cache.playerId then
                DeleteEntity(obj)
            end
        end
    end
end)

AddEventHandler('police_job:unziptie', function()
    if cache.vehicle then
        return
    end
    local targetPed = getTargetPed()
    uncuffPed(targetPed, 'zipties')
end)

-- used by ambulance_job to drop hands on death
exports('toggleHandsUp', toggleHandsUp)

exports('ziptie', function(data, slot)
    if cache.vehicle then
        return
    end
    local targetPed = getTargetPed()
    cuffPed(targetPed, 'zipties', slot)
end)

exports('uncuff', function(data, slot)
    if cache.vehicle then
        return
    end
    local targetPed = getTargetPed()
    uncuffPed(targetPed, 'cuffs')
end)

exports('cuff', function(data, slot)
    if cache.vehicle then
        return
    end
    local targetPed = getTargetPed()
    cuffPed(targetPed, 'cuffs', slot)
end)

lib.addKeybind({
    name = 'handsup',
    description = 'Hands up',
    defaultKey = 'X',
    onPressed = function(self)
        -- Putting hands up is refused in a vehicle or while escorting someone; taking
        -- them back down is always allowed. (Spelled out because the single-line
        -- version of this read as `not A and B or not A and C or D` and relied on the
        -- reader knowing Lua's precedence.)
        if GetPedParachuteState(cache.ped) > 0 then
            return
        end

        if not handsUpStatus and (cache.vehicle or LocalPlayer.state.blockHandsUp) then
            return
        end

        holdingHands = true

        -- GetGameTimer, not GetCloudTimeAsInt: cloud time only has one-second
        -- resolution, so "hold X for two seconds" actually fired anywhere between 1.0s
        -- and 2.0s depending on where inside the second the key happened to go down.
        local startedAt = GetGameTimer()

        while holdingHands and GetGameTimer() - startedAt < HANDS_UP_HOLD_MS do
            Wait(50)
        end

        if GetGameTimer() - startedAt >= HANDS_UP_HOLD_MS then
            return holdingHands and toggleHandsUp(not handsUpStatus, 'huk')
        end

        toggleHandsUp(not handsUpStatus, 'hu')
    end,
    onReleased = function(self)
        holdingHands = false
    end,
})

-- all of these need on duty, checked again in server/cuff.lua
exports.ox_target:addGlobalPlayer({
    {
        name = 'police_job:cuff',
        icon = 'fas fa-handcuffs',
        label = locale('cuff_player'),
        distance = 1.5,
        canInteract = function(entity)
            return Bridge.isOnDuty() and canCuffPed(entity, 'cuffs') and not IsPedCuffed(entity)
        end,
        onSelect = function(data)
            local ped = data.entity
            cuffPed(ped, 'cuffs')
        end,
    },
    {
        name = 'police_job:ziptie',
        icon = 'fas fa-handcuffs',
        label = locale('ziptie_player'),
        distance = 1.5,
        canInteract = function(entity)
            return Bridge.isOnDuty() and canCuffPed(entity, 'zipties') and not IsPedCuffed(entity)
        end,
        onSelect = function(data)
            local ped = data.entity
            cuffPed(ped, 'zipties')
        end,
    },
    {
        name = 'police_job:uncuff',
        icon = 'fas fa-handcuffs',
        label = locale('remove_cuffs'),
        distance = 1.5,
        canInteract = function(entity)
            return Bridge.isOnDuty()
                and IsPedCuffed(entity)
                and Player(GetPlayerServerId(NetworkGetPlayerIndexFromPed(entity))).state.cuffType == 'cuffs'
        end,
        onSelect = function(data)
            uncuffPed(data.entity, 'cuffs')
        end,
    },
    {
        name = 'police_job:unziptie',
        icon = 'fas fa-handcuffs',
        label = locale('remove_zipties'),
        distance = 1.5,
        canInteract = function(entity)
            return Bridge.isOnDuty()
                and IsPedCuffed(entity)
                and Player(GetPlayerServerId(NetworkGetPlayerIndexFromPed(entity))).state.cuffType == 'zipties'
        end,
        onSelect = function(data)
            uncuffPed(data.entity, 'zipties')
        end,
    },
    {
        name = 'police_job:searchPlayer',
        icon = 'fa-solid fa-magnifying-glass',
        label = locale('search_player'),
        distance = 1.5,
        canInteract = function(entity)
            if handsUpStatus or LocalPlayer.state.invBusy then
                return
            end
            local targetPlayer = GetPlayerServerId(NetworkGetPlayerIndexFromPed(entity))
            local state = Player(targetPlayer).state
            return (state.isCuffed or state.handsUp) and Bridge.isOnDuty()
        end,
        onSelect = function(data)
            if searching then
                return
            end

            local targetPlayer = GetPlayerServerId(NetworkGetPlayerIndexFromPed(data.entity))
            if not targetPlayer or targetPlayer <= 0 then
                return
            end

            searching = true

            Bridge.notify({
                title = locale('search_player'),
                description = locale('search_waiting'),
                type = 'inform',
            })

            -- the server prompts the target, collects their weapons and hands both back
            -- here. pcall'd because ox_lib errors the awaiting thread on a timeout.
            local ok, result = pcall(lib.callback.await, 'police_job:searchPlayer', false, targetPlayer)
            searching = false

            if not ok or type(result) ~= 'table' then
                result = {}
            end

            local items = type(result.items) == 'string' and result.items or nil

            -- Reading the ped here as well as asking its owner means a target who dropped,
            -- or whose client never answered, is still searched on what this one can see.
            local weapons = mergeWeaponLists(result.weapons, listPedWeapons(data.entity))

            lib.alertDialog({
                header = locale('search_player'),
                content = ('%s\n\n%s'):format(
                    items and locale('search_items', items) or locale('search_no_items'),
                    #weapons > 0 and locale('search_weapons', formatWeaponList(weapons)) or locale('search_unarmed')
                ),
                centered = true,
                size = 'md',
            })
        end,
    },
})
