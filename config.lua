Config = {}

-- Framework: auto, qbox, qb or esx.
Config.Framework = 'auto'

-- Language: es or en.
Config.Locale = 'en'

-- Available commands.
Config.Commands = {
    Player = 'peds',
    Admin = 'pedadmin',
    Restore = 'pedoff',
}

-- Initial key of the personal panel. Leave empty to not assign one.
Config.OpenKey = ''

-- ACE permission and administrative groups.
Config.AdminAce = 'jrmy_peds.admin'
Config.AdminGroups = {
    ['admin'] = true,
    ['superadmin'] = true,
    ['god'] = true,
}

-- Identity: character or license.
Config.IdentityScope = 'character'

-- Stable server identifier. Don't use passwords.
Config.StorageNamespace = ''

-- Appearance: auto, illenium-appearance, fivem-appearance, qb-clothing, esx_skin or native.
Config.Appearance = 'auto'

-- Reapply the last PED after loading the character.
Config.AutoApplyOnJoin = true
Config.AutoApplyDelay = 4500

-- Limits and times.
Config.ModelLoadTimeout = 10000
Config.ChangeCooldown = 2500
Config.MaxPedsPerPlayer = 30

-- Restrictions when changing ped.
Config.BlockInVehicle = true
Config.BlockWhenDead = true
Config.CloseOnApply = true

-- Additional console log.
Config.Debug = false
