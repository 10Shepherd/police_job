return {
    -- ACE groups that count as police
    policeGroups = {
        'group.leo',
        'group.leoc',
        'group.leohc',
        'group.management',
    },

    -- command to toggle duty from anywhere
    dutyCommand = 'policeduty',

    -- ACE groups allowed to use /jail and /unjail
    jailCommandGroups = { 'group.admin' },
    unjailCommandGroups = { 'group.admin' },

    clearGSR = 20, -- time in minutes
    clearGSRinWater = 2, -- minutes

    -- What the owner pays to reclaim an impounded vehicle, passed to whatever listens
    -- for police_job:vehicleImpounded. The officer is not asked for a figure -- impound
    -- goes straight to a confirmation -- so this is the price for every tow. The old
    -- minImpoundPrice and maxImpoundPrice bounded the officer's input and are gone with it.
    defaultImpoundPrice = 200,

    -- seconds between ACE group re-checks
    permissionRefreshInterval = 30,

    -- how long a searched player gets to fill in the "what are you carrying" dialog
    -- before the search comes back empty, in seconds
    searchTimeout = 30,

    -- How long a dropped casing or projectile stays on the map before it is swept, in
    -- seconds (7200 = 2 hours). Uncollected evidence used to be kept for the whole
    -- uptime of the server and re-sent in full to every joining client, one ox_target
    -- zone per node. 0 restores that -- nothing expires.
    evidenceTTL = 7200,
}
