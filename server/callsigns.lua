local config = lib.load('data.config')

-- identifier -> callsign, cached so the blip loop doesn't hit the database
local callsigns = {}

MySQL.ready(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS police_callsigns (
            identifier VARCHAR(64) NOT NULL PRIMARY KEY,
            callsign VARCHAR(24) NOT NULL,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
        )
    ]])

    -- a failed query returns nil, and `#rows` on it used to raise straight out of
    -- MySQL.ready -- which also skipped nothing else, but left no trace of why the
    -- callsigns were all missing
    local rows = MySQL.query.await('SELECT identifier, callsign FROM police_callsigns')

    if not rows then
        return print('^1[police_job]^0 could not load police_callsigns; callsigns will fall back to player names.')
    end

    for i = 1, #rows do
        callsigns[rows[i].identifier] = rows[i].callsign
    end
end)

local function getKey(src)
    return Bridge.getIdentifier(src)
end

--- A callsign is shown to every other officer -- in blip names (client/officerBlips.lua
--- feeds it to AddTextComponentString) and in ps-dispatch -- so it gets the same
--- treatment hwrp_rpchat gives a chat message: no ^1-style colour codes, no ~r~ text
--- markup, no control characters or newlines, no runs of whitespace.
---@param text string
---@return string
local function sanitise(text)
    text = text:gsub('%^%d', '')
    text = text:gsub('~[%a]%a?~', '')
    text = text:gsub('%c', ' ')
    text = text:gsub('%s+', ' ')
    return text:match('^%s*(.-)%s*$') or ''
end

Callsigns = {}

-- player name if no callsign is set
function Callsigns.get(src)
    return callsigns[getKey(src)] or GetPlayerName(src)
end

-- exports.police_job:getCallsign(src)
exports('getCallsign', Callsigns.get)

RegisterNetEvent('police_job:setCallsign', function(rawText)
    local src = source

    if not Bridge.hasJobs(src, config.policeGroups) then
        return Bridge.notify(src, { type = 'error', description = locale('no_perms_duty') })
    end

    local key = getKey(src)
    local text = type(rawText) == 'string' and sanitise(rawText) or ''

    if text == '' then
        callsigns[key] = nil
        MySQL.query('DELETE FROM police_callsigns WHERE identifier = ?', { key })
        return Bridge.notify(src, { type = 'success', description = locale('callsign_cleared') })
    end

    -- counted in characters, not bytes: the column is VARCHAR(24), i.e. 24 characters,
    -- and `#text` rejected any non-ASCII callsign well before it reached that
    if (utf8.len(text) or #text) > 24 then
        return Bridge.notify(src, { type = 'error', description = locale('callsign_too_long') })
    end

    callsigns[key] = text
    MySQL.insert(
        'INSERT INTO police_callsigns (identifier, callsign) VALUES (?, ?) ON DUPLICATE KEY UPDATE callsign = ?',
        { key, text, text }
    )
    Bridge.notify(src, { type = 'success', description = locale('callsign_set', text) })
end)
