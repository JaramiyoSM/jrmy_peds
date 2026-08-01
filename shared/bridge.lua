Bridge = {
    name = nil,
    core = nil,
}

local function started(resource)
    return GetResourceState(resource) == 'started'
end

function Bridge.Resolve()
    local forced = Config.Framework

    if (forced == 'auto' or forced == 'qbox') and started('qbx_core') then
        Bridge.name = 'qbox'
        Bridge.core = nil
        return true
    end

    if (forced == 'auto' or forced == 'qb') and started('qb-core') then
        Bridge.name = 'qb'
        local ok, core = pcall(function()
            return exports['qb-core']:GetCoreObject()
        end)
        Bridge.core = ok and core or nil
        return Bridge.core ~= nil
    end

    if (forced == 'auto' or forced == 'esx') and started('es_extended') then
        Bridge.name = 'esx'
        local ok, core = pcall(function()
            return exports['es_extended']:getSharedObject()
        end)
        Bridge.core = ok and core or nil
        return Bridge.core ~= nil
    end

    Bridge.name = nil
    Bridge.core = nil
    return false
end

function Bridge.T(key, ...)
    local locale = Locales[Config.Locale] or Locales.es or Locales.en or {}
    local fallback = Locales.en or {}
    local value = locale[key] or fallback[key] or key

    if select('#', ...) > 0 then
        return string.format(value, ...)
    end

    return value
end

function Bridge.UI()
    local locale = Locales[Config.Locale] or Locales.es or Locales.en or {}
    return locale.ui or (Locales.en and Locales.en.ui) or {}
end

Bridge.Resolve()

if not Bridge.name then
    CreateThread(function()
        for _ = 1, 60 do
            Wait(250)
            if Bridge.Resolve() then
                return
            end
        end

        print(('^3[jrmy_peds]^7 %s'):format(Bridge.T('framework_missing')))
    end)
end
