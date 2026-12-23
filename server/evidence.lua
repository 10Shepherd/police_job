local config = lib.load('data.config')
local evidence = {}
-- [coords] = os.time() the node was first recorded, for the sweep at the bottom
local evidenceTime = {}
local addEvidence = {}
local clearEvidence = {}
local evidenceMetadata = lib.load('data.evidence')

local bulletText = {
    projectile = locale('projectile_from'),
    casing = locale('casing_from'),
}

CreateThread(function()
    while true do
        Wait(1000)

        if next(addEvidence) or next(clearEvidence) then
            TriggerClientEvent('police_job:updateEvidence', -1, addEvidence, clearEvidence)

            table.wipe(addEvidence)
            table.wipe(clearEvidence)
        end
    end
end)

-- send existing evidence to a client that just loaded
RegisterNetEvent('police_job:requestEvidenceSync', function()
    if next(evidence) then
        TriggerClientEvent('police_job:updateEvidence', source, evidence, {})
    end
end)

local maxNodesPerUpdate = 40
local maxNodeDistance = 100.0 -- casings land within 5m, projectiles within the 50m raycast

-- coords: vector3 world position, or vector4 offset from an entity (w = net id)
local function isValidNode(coords, items, pedCoords)
    local coordsType = type(coords)
    if coordsType ~= 'vector3' and coordsType ~= 'vector4' then
        return false
    end
    if type(items) ~= 'table' then
        return false
    end

    for item, ammo in pairs(items) do
        if not bulletText[item] or type(ammo) ~= 'table' then
            return false
        end

        for ammoType, count in pairs(ammo) do
            if not evidenceMetadata[ammoType] or type(count) ~= 'number' then
                return false
            end
        end
    end

    if coordsType == 'vector3' then
        if #(pedCoords - coords) > maxNodeDistance then
            return false
        end
    else
        -- vector4 is an offset from the entity whose net id is in w. Only the vector3
        -- case used to be distance-checked, so a client could attach evidence to any
        -- networked entity anywhere on the map. The entity's own position is close
        -- enough for a 100m gate (the offset is at most a vehicle's length).
        local entity = NetworkGetEntityFromNetworkId(coords.w)
        if entity == 0 or not DoesEntityExist(entity) then
            return false
        end
        if #(pedCoords - GetEntityCoords(entity)) > maxNodeDistance then
            return false
        end
    end

    return true
end

RegisterServerEvent('police_job:distributeEvidence', function(nodes)
    local src = source
    if type(nodes) ~= 'table' then
        return
    end

    local state = Player(src).state
    state.lastShot = os.time()

    if not state.shot then
        state.shot = true
    end

    -- limit and validate what a client can add
    local pedCoords = GetEntityCoords(GetPlayerPed(src))
    local accepted = 0

    for coords, items in pairs(nodes) do
        if accepted >= maxNodesPerUpdate then
            break
        end
        if not isValidNode(coords, items, pedCoords) then
            goto continue
        end
        accepted = accepted + 1

        if evidence[coords] then
            lib.table.merge(evidence[coords], items)
        else
            evidence[coords] = items
            evidenceTime[coords] = os.time()
            addEvidence[coords] = true
        end

        ::continue::
    end
end)

-- world position of a node
local function resolveNodeCoords(node)
    if node.w then
        local entity = NetworkGetEntityFromNetworkId(node.w)
        if entity == 0 or not DoesEntityExist(entity) then
            return nil
        end

        -- GetOffsetFromEntityInWorldCoords is a CLIENT native and does not exist in the
        -- server runtime, so collecting evidence that was attached to an entity used to
        -- error straight out of the collectEvidence handler. Same transform done by
        -- hand: GTA's local axes for an entity at heading h are right = (cos h, sin h,
        -- 0) and forward = (-sin h, cos h, 0), with z straight up.
        -- Pitch and roll are ignored. They are zero for anything the right way up, and
        -- the only thing this feeds is the 3.0m proximity check below, so even a rolled
        -- car stays well inside the tolerance.
        local pos = GetEntityCoords(entity)
        local heading = math.rad(GetEntityHeading(entity))
        local sin, cos = math.sin(heading), math.cos(heading)

        return vector3(pos.x + node.x * cos - node.y * sin, pos.y + node.x * sin + node.y * cos, pos.z + node.z)
    end
    return node
end

-- no inventory, so notify and trigger police_job:evidenceCollected
RegisterServerEvent('police_job:collectEvidence', function(nodes)
    local src = source
    if type(nodes) ~= 'table' or not Bridge.isOnDuty(src) then
        return
    end

    local pedCoords = GetEntityCoords(GetPlayerPed(src))
    local items = {}

    for i = 1, #nodes do
        local coords = nodes[i]
        local coordsType = type(coords)
        if coordsType ~= 'vector3' and coordsType ~= 'vector4' then
            goto continue
        end
        if not evidence[coords] then
            goto continue
        end

        local worldCoords = resolveNodeCoords(coords)
        if not worldCoords or #(pedCoords - worldCoords) > 3.0 then
            goto continue
        end

        lib.table.merge(items, evidence[coords])

        clearEvidence[coords] = true
        evidence[coords] = nil
        evidenceTime[coords] = nil

        ::continue::
    end

    local found = {}
    local foundAny = false

    for item, data in pairs(items) do
        for ammoType, count in pairs(data) do
            foundAny = true
            local info = evidenceMetadata[ammoType]
            local label = info and bulletText[item]:format(info.label) or item
            found[#found + 1] = ('%s x%d'):format(label, count)
            TriggerEvent('police_job:evidenceCollected', src, item, ammoType, count)
        end
    end

    if not foundAny then
        return
    end
    Bridge.notify(src, {
        type = 'success',
        title = locale('evidence_collected'),
        description = table.concat(found, ', '),
    })
end)

--[[
  Evidence used to live until somebody collected it, and nothing ever did for casings
  dropped in the middle of nowhere. The table only grew -- for the whole uptime of the
  server -- and every client that joined was sent all of it (police_job:requestEvidenceSync
  above), which also means an ox_target zone per node on every one of their machines.

  Nodes older than config.evidenceTTL are swept instead. They go through clearEvidence,
  the same path a collected node takes, so clients drop their zones too. Set
  config.evidenceTTL to 0 to keep the old forever behaviour.
]]
CreateThread(function()
    while true do
        Wait(300000) -- five minutes

        local ttl = config.evidenceTTL or 0
        if ttl > 0 then
            local cutoff = os.time() - ttl

            for coords, recordedAt in pairs(evidenceTime) do
                if recordedAt < cutoff then
                    evidence[coords] = nil
                    evidenceTime[coords] = nil
                    clearEvidence[coords] = true
                end
            end
        end
    end
end)
