-- Weapons a search looks for, as spawn name -> what the officer is shown.
--
-- GetCurrentPedWeapon only ever reports the weapon in a ped's hands, and anybody who can
-- be searched has already been put to WEAPON_UNARMED (see disablePlayer in
-- client/cuff.lua), so the search walks this list with HasPedGotWeapon instead. There is
-- no native that dumps a ped's weapons, hence the list.
--
-- A value that is one of the game's own label keys, such as WT_PIST, is shown in the
-- officer's own language. Anything else is shown exactly as written, which is what an
-- add-on weapon wants. That is the same convention as vMenu's config/weapons.json, which
-- this was generated from -- keep the two in step when a weapon is added to the server.
--
-- WEAPON_UNARMED is deliberately absent. Delete any line to stop a search reporting it.

return {
    -- ===== Handguns =====
    ["weapon_pistol"]         = "WT_PIST",
    ["weapon_pistol_mk2"]     = "WT_PIST2",
    ["weapon_combatpistol"]   = "WT_PIST_CBT",
    ["weapon_appistol"]       = "WT_PIST_AP",
    ["weapon_pistol50"]       = "WT_PIST_50",
    ["weapon_snspistol"]      = "WT_SNSPISTOL",
    ["weapon_snspistol_mk2"]  = "WT_SNSPISTOL2",
    ["weapon_heavypistol"]    = "WT_HEAVYPSTL",
    ["weapon_vintagepistol"]  = "WT_VPISTOL",
    ["weapon_marksmanpistol"] = "WT_MKPISTOL",
    ["weapon_revolver"]       = "WT_REVOLVER",
    ["weapon_revolver_mk2"]   = "WT_REVOLVER2",
    ["weapon_doubleaction"]   = "WT_REV_DA",
    ["weapon_navyrevolver"]   = "WT_REV_NV",
    ["weapon_ceramicpistol"]  = "WT_CERPST",
    ["weapon_gadgetpistol"]   = "WT_GDGTPST",
    ["weapon_pistolxm3"]      = "WT_PISTOLXM3",
    ["weapon_tecpistol"]      = "WT_TECPISTOL",
    ["weapon_raypistol"]      = "WT_RAYPISTOL",
    ["weapon_flaregun"]       = "WT_FLAREGUN",
    ["weapon_stungun"]        = "WT_STUN",
    ["weapon_stungun_mp"]     = "WT_STNGUNMP",

    -- ===== Assault Rifles =====
    ["weapon_assaultrifle"]       = "WT_RIFLE_ASL",
    ["weapon_assaultrifle_mk2"]   = "WT_RIFLE_ASL2",
    ["weapon_carbinerifle"]       = "WT_RIFLE_CBN",
    ["weapon_carbinerifle_mk2"]   = "WT_RIFLE_CBN2",
    ["weapon_advancedrifle"]      = "WT_RIFLE_ADV",
    ["weapon_specialcarbine"]     = "WT_RIFLE_SCBN",
    ["weapon_specialcarbine_mk2"] = "WT_SPCARBINE2",
    ["weapon_bullpuprifle"]       = "WT_BULLRIFLE",
    ["weapon_bullpuprifle_mk2"]   = "WT_BULLRIFLE2",
    ["weapon_compactrifle"]       = "WT_CMPRIFLE",
    ["weapon_militaryrifle"]      = "WT_MLTRYRFL",
    ["weapon_heavyrifle"]         = "WT_HEAVYRIFLE",
    ["weapon_tacticalrifle"]      = "WT_TACRIFLE",
    ["weapon_battlerifle"]        = "WT_BATTLERIFLE",

    -- ===== Shotguns =====
    ["weapon_pumpshotgun"]     = "WT_SG_PMP",
    ["weapon_pumpshotgun_mk2"] = "WT_SG_PMP2",
    ["weapon_sawnoffshotgun"]  = "WT_SG_SOF",
    ["weapon_assaultshotgun"]  = "WT_SG_ASL",
    ["weapon_bullpupshotgun"]  = "WT_SG_BLP",
    ["weapon_heavyshotgun"]    = "WT_HVYSHOT",
    ["weapon_dbshotgun"]       = "WT_DBSHGN",
    ["weapon_autoshotgun"]     = "WT_AUTOSHGN",
    ["weapon_combatshotgun"]   = "WT_CMBSHGN",
    ["weapon_musket"]          = "WT_MUSKET",
    ["weapon_riotshotgun"]     = "Shrewsbury Riot Shotgun",

    -- ===== Sub-/Light Machine Guns =====
    ["weapon_microsmg"]      = "WT_SMG_MCR",
    ["weapon_smg"]           = "WT_SMG",
    ["weapon_smg_mk2"]       = "WT_SMG2",
    ["weapon_assaultsmg"]    = "WT_SMG_ASL",
    ["weapon_combatpdw"]     = "WT_COMBATPDW",
    ["weapon_machinepistol"] = "WT_MCHPIST",
    ["weapon_minismg"]       = "WT_MINISMG",
    ["weapon_gusenberg"]     = "WT_GUSENBERG",
    ["weapon_mg"]            = "WT_MG",
    ["weapon_combatmg"]      = "WT_MG_CBT",
    ["weapon_combatmg_mk2"]  = "WT_MG_CBT2",
    ["weapon_raycarbine"]    = "WT_RAYCARBINE",

    -- ===== Throwables =====
    ["weapon_grenade"]          = "WT_GNADE",
    ["weapon_stickybomb"]       = "WT_GNADE_STK",
    ["weapon_smokegrenade"]     = "WT_GNADE_SMK",
    ["weapon_bzgas"]            = "WT_BZGAS",
    ["weapon_molotov"]          = "WT_MOLOTOV",
    ["weapon_proxmine"]         = "WT_PRXMINE",
    ["weapon_pipebomb"]         = "WT_PIPEBOMB",
    ["weapon_ball"]             = "WT_BALL",
    ["weapon_snowball"]         = "WT_SNWBALL",
    ["weapon_flare"]            = "WT_FLARE",
    ["weapon_acidpackage"]      = "WT_ACIDPACKAGE",
    ["weapon_petrolcan"]        = "WT_PETROL",
    ["weapon_fireextinguisher"] = "WT_FIRE",
    ["weapon_hazardcan"]        = "WT_HAZARDCAN",
    ["weapon_fertilizercan"]    = "WT_FERTILIZERCAN",
    ["weapon_flashbang"]        = "WT_GNADE_FLSH",

    -- ===== Melee =====
    ["weapon_knife"]         = "WT_KNIFE",
    ["weapon_dagger"]        = "WT_DAGGER",
    ["weapon_switchblade"]   = "WT_SWBLADE",
    ["weapon_machete"]       = "WT_MACHETE",
    ["weapon_hatchet"]       = "WT_HATCHET",
    ["weapon_stone_hatchet"] = "WT_SHATCHET",
    ["weapon_battleaxe"]     = "WT_BATTLEAXE",
    ["weapon_bat"]           = "WT_BAT",
    ["weapon_golfclub"]      = "WT_GOLFCLUB",
    ["weapon_poolcue"]       = "WT_POOLCUE",
    ["weapon_crowbar"]       = "WT_CROWBAR",
    ["weapon_wrench"]        = "WT_WRENCH",
    ["weapon_hammer"]        = "WT_HAMMER",
    ["weapon_nightstick"]    = "WT_NGTSTK",
    ["weapon_knuckle"]       = "WT_KNUCKLE",
    ["weapon_bottle"]        = "WT_BOTTLE",
    ["weapon_flashlight"]    = "WT_FLASHLIGHT",
    ["weapon_candycane"]     = "WT_CANDYCANE",
    ["weapon_stunrod"]       = "WT_STUNROD",
    ["weapon_newspaper"]     = "WT_NEWSPAPER",
    ["weapon_hackingdevice"] = "WT_HACKDEVICE",

    -- ===== Heavy Weapons =====
    ["weapon_rpg"]             = "WT_RPG",
    ["weapon_grenadelauncher"] = "WT_GL",
    ["weapon_compactlauncher"] = "WT_CMPGL",
    ["weapon_hominglauncher"]  = "WT_HOMLNCH",
    ["weapon_emplauncher"]     = "WT_EMPL",
    ["weapon_firework"]        = "WT_FWRKLNCHR",
    ["weapon_snowlauncher"]    = "WT_SNOWLNCHR",
    ["weapon_minigun"]         = "WT_MINIGUN",
    ["weapon_rayminigun"]      = "WT_RAYMINIGUN",
    ["weapon_railgun"]         = "WT_RAILGUN",
    ["weapon_railgunxm3"]      = "WT_RAILGUNXM3",

    -- ===== Sniper Rifles =====
    ["weapon_sniperrifle"]       = "WT_SNIP_RIF",
    ["weapon_heavysniper"]       = "WT_SNIP_HVY",
    ["weapon_heavysniper_mk2"]   = "WT_SNIP_HVY2",
    ["weapon_marksmanrifle"]     = "WT_MKRIFLE",
    ["weapon_marksmanrifle_mk2"] = "WT_MKRIFLE2",
    ["weapon_precisionrifle"]    = "WT_PRCSRIFLE",

    -- ===== Prison Weapons =====
    ["bzzz_weapon_shank_a"]      = "Shank (Blade)",
    ["bzzz_weapon_shank_b"]      = "Shank (Filed Spike)",
    ["bzzz_weapon_shank_c"]      = "Shank (Taped Grip)",
    ["bzzz_weapon_shank_d"]      = "Shank (Glass)",
    ["bzzz_weapon_shank_e"]      = "Shank (Razor)",
    ["bzzz_weapon_butknife_a"]   = "Sharpened Butter Knife",
    ["bzzz_weapon_scissors_a"]   = "Scissors",
    ["bzzz_weapon_comb_a"]       = "Sharpened Comb",
    ["bzzz_weapon_toothbrush_a"] = "Sharpened Toothbrush",
    ["bzzz_weapon_wood_a"]       = "Wooden Plank",
    ["bzzz_weapon_wood_b"]       = "Wooden Club",
}
