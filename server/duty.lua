RegisterNetEvent('police_job:toggleDuty', function()
    local src = source
    local state = Player(src).state

    -- not while cuffed, cuffing, escorted or hands up
    if state.isCuffed or state.isCuffing or state.gettingCuffed or state.isEscorted or state.handsUp then
        return Bridge.notify(src, {
            type = 'error',
            description = locale('cant_do_this'),
        })
    end

    local wasOnDuty = Bridge.isOnDuty(src)

    -- One duty at a time. group.management is in policeGroups here and in ambulanceGroups
    -- in ambulance_job, and the two toggles are independent, so without this a player can
    -- clock on to both at once and end up with two of everything that keys off duty: two
    -- map blips, an ambiguous job type for ps-dispatch, a place in both duty counts.
    --
    -- Refused rather than quietly clocking them off the other job: that resource's own
    -- setDuty is what clears its blips, its hud entry and its dutyChanged listeners, and
    -- this one has no business reaching past it. The key is nil when ambulance_job is not
    -- running, which leaves this a no-op.
    if not wasOnDuty and state.ambulanceOnDuty then
        return Bridge.notify(src, {
            type = 'error',
            description = locale('on_ems_duty'),
        })
    end

    -- setDuty checks the ACE group
    if not Bridge.setDuty(src, not wasOnDuty) then
        return Bridge.notify(src, {
            type = 'error',
            description = locale('no_perms_duty'),
        })
    end

    Bridge.notify(src, {
        type = 'success',
        description = (not wasOnDuty) and locale('now_on_duty') or locale('now_off_duty'),
    })
end)
