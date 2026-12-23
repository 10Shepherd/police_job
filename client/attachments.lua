--[[
  Ped-to-ped attachments, applied on every client.

  AttachEntityToEntity only takes effect on the machine that runs it. A ped
  attachment is not part of what the game syncs about a player ped, so the other
  clients never learn about it: they go on placing that ped from its own
  position updates, and an attached ped's owner stops sending meaningful ones,
  so every other client dead-reckons it from the last velocity and animation it
  saw. That is the whole of both bugs reported on this server:

    * Escort -- the suspect attached themselves to the officer, so the suspect
      saw it correctly and the officer watched them walk off in their own
      direction instead of being dragged along.

    * Aggressive cuff -- the officer attached themselves to the suspect, so the
      officer saw the pair line up and the suspect watched the officer fall
      through the ground.

  Each client attaches its own clones instead. The pairing is read from the state
  bags that already replicate it, through a global state bag handler rather than
  one scoped to the local player, so a change on any player reaches everybody:

    * `isEscorted` on a suspect holds the server id of the officer dragging them,
      and the suspect is the one attached.
    * `gettingCuffed` on a suspect holds the server id of the officer cuffing
      them, and the officer is the one attached -- the pair is keyed the other
      way round.

  Attachments are also re-asserted on a slow loop, because a client that did not
  have both peds in scope when the state changed, or that streams one in later
  (routine at range), has nothing to attach when the handler runs. The same loop
  checks every attachment against the state bag that justifies it and lets go of
  any it cannot confirm, which is how a pair that ended while one of them was out
  of scope -- or a player who disconnected, whose bag announces nothing -- is
  cleaned up.
]]

local specs = {
    escort = {
        attach = function(subject, holder)
            AttachEntityToEntity(
                subject,
                holder,
                11816,
                0.38,
                0.4,
                0.0,
                0.0,
                0.0,
                0.0,
                false,
                false,
                true,
                true,
                2,
                true
            )
        end,
        live = function(subjectId, holderId)
            return Player(subjectId).state.isEscorted == holderId
        end,
    },
    cuff = {
        attach = function(subject, holder)
            --[[
              The 14th argument is the rotation order, and it has to be 2.

              It was 20, which is not a rotation order at all -- the value looks
              like the -20.0 z-rotation three arguments earlier, duplicated into
              the wrong slot. Out of range, the attachment is built from a
              nonsense rotation, and on every client that made it the officer sank
              through the ground for exactly as long as they were attached, then
              stood up correctly the moment the cuff ended and the attachment was
              released. That is the reported symptom, and it is why the officer's
              own screen never showed it: their camera follows their ped wherever
              the broken transform puts it.

              2 is what every other ped-to-ped attachment on this server passes:
              the escort above, and the carries in hwrp_smallresources and
              ambulance_job. Nothing else in this call needs to change -- those
              two carries use the same false/false/false/false flags and behave.
            ]]
            AttachEntityToEntity(
                subject,
                holder,
                11816,
                -0.1,
                -0.55,
                0.0,
                0.0,
                0.0,
                -20.0,
                false,
                false,
                false,
                false,
                2,
                false
            )
        end,
        live = function(subjectId, holderId)
            return Player(holderId).state.gettingCuffed == subjectId
        end,
    },
}

--- [server id of the attached player] = { kind, holder = server id }
local active = {}
local asserting = false

local function pedOf(serverId)
    if not serverId then
        return 0
    end

    local player = GetPlayerFromServerId(serverId)
    if not player or player < 0 then
        return 0
    end

    local ped = GetPlayerPed(player)
    if ped == 0 or not DoesEntityExist(ped) then
        return 0
    end

    return ped
end

local function apply(subjectId, entry)
    local subject, holder = pedOf(subjectId), pedOf(entry.holder)
    if subject == 0 or holder == 0 or subject == holder then
        return
    end
    if IsEntityAttachedToEntity(subject, holder) then
        return
    end

    specs[entry.kind].attach(subject, holder)
end

local function release(subjectId, holderId)
    local subject = pedOf(subjectId)
    if subject == 0 then
        return
    end

    -- Only let go of the attachment this module made. The ped may be attached to
    -- something else entirely -- a vehicle, a prop from another resource -- and
    -- the holder being out of scope is the one case where that cannot be told
    -- apart, so fall back to the broad check only there.
    local holder = pedOf(holderId)
    if holder ~= 0 then
        if not IsEntityAttachedToEntity(subject, holder) then
            return
        end
    elseif not IsEntityAttached(subject) then
        return
    end

    DetachEntity(subject, true, false)
end

local function startAsserting()
    if asserting then
        return
    end
    asserting = true

    CreateThread(function()
        while true do
            local any = false

            for subjectId, entry in pairs(active) do
                if specs[entry.kind].live(subjectId, entry.holder) then
                    any = true
                    apply(subjectId, entry)
                else
                    active[subjectId] = nil
                    release(subjectId, entry.holder)
                end
            end

            if not any then
                break
            end

            Wait(250)
        end

        asserting = false
    end)
end

local function set(kind, subjectId, holderId)
    if not subjectId then
        return
    end

    if holderId then
        active[subjectId] = { kind = kind, holder = holderId }
        apply(subjectId, active[subjectId])
        return startAsserting()
    end

    local entry = active[subjectId]
    if not entry or entry.kind ~= kind then
        return
    end

    active[subjectId] = nil
    release(subjectId, entry.holder)
end

--- Re-assert an attachment now, for the loops that own one and run every frame.
--- A no-op once it is in place.
---
--- The owner of an attachment knows its pairing before the state bag announcing
--- it has come back round to them, so they may pass it in. Nothing is taken on
--- trust: the assert loop checks every entry against that state bag and drops
--- the ones it cannot confirm.
---@param subjectId number server id of the player being attached
---@param kind? "escort"|"cuff"
---@param holderId? number server id of the player they are attached to
function AssertPedAttachment(subjectId, kind, holderId)
    if not subjectId then
        return
    end

    local entry = active[subjectId]

    if not entry and kind and holderId and specs[kind] then
        entry = { kind = kind, holder = holderId }
        active[subjectId] = entry
        startAsserting()
    end

    if entry then
        apply(subjectId, entry)
    end
end

local function playerFromBag(bagName)
    return tonumber(bagName:match('^player:(%d+)$'))
end

AddStateBagChangeHandler('isEscorted', nil, function(bagName, _, value)
    set('escort', playerFromBag(bagName), tonumber(value) or nil)
end)

AddStateBagChangeHandler('gettingCuffed', nil, function(bagName, _, value)
    local suspectId = playerFromBag(bagName)
    if not suspectId then
        return
    end

    local officerId = tonumber(value)
    if officerId then
        return set('cuff', officerId, suspectId)
    end

    -- Cleared, and the bag belongs to the suspect rather than the officer who was
    -- attached to them, so the officer has to be looked up.
    for subjectId, entry in pairs(active) do
        if entry.kind == 'cuff' and entry.holder == suspectId then
            set('cuff', subjectId, nil)
        end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource then
        return
    end

    for subjectId, entry in pairs(active) do
        release(subjectId, entry.holder)
    end

    active = {}
end)
