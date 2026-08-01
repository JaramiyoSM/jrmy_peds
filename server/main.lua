local limits = {}
local pendingValidations = {}
local pendingEquip = {}
local resolvedEquips = {}
local pendingRestore = {}
local resolvedRestores = {}
local adminTargetSessions = {}
local selectionRepairs = {}
local equipVersions = {}
local identityLocks = {}
local identityVersions = {}
local tokenSequence = 0
local databaseReady = false
local cachedStorageNamespace = nil

local function debugLog(message)
    if Config.Debug then
        print(('^5[jrmy_peds]^7 %s'):format(message))
    end
end

local function trim(value)
    if type(value) ~= 'string' then
        return ''
    end

    return value:match('^%s*(.-)%s*$') or ''
end

local function stableHash(value)
    local first = 5381
    local second = 52711
    for index = 1, #value do
        local byte = value:byte(index)
        first = (first * 33 + byte) % 4294967296
        second = (second * 65599 + byte + index) % 4294967296
    end

    return ('%08x%08x'):format(first, second)
end

local function storageNamespace()
    if cachedStorageNamespace then
        return cachedStorageNamespace
    end

    local seed = trim(tostring(Config.StorageNamespace or ''))
    if seed == '' then
        seed = trim(GetConvar('sv_licenseKey', ''))
        if seed == '' then
            seed = trim(GetConvar('sv_projectName', ''))
        end
        if seed == '' then
            seed = GetCurrentResourceName()
        end
    end

    cachedStorageNamespace = stableHash(seed)
    return cachedStorageNamespace
end

local function cleanText(value, maximum)
    value = trim(value):gsub('%c', '')
    if value == '' then
        return nil
    end

    local length = utf8.len(value)
    if not length then
        return nil
    end

    if length > maximum then
        local boundary = utf8.offset(value, maximum + 1)
        if boundary then
            value = value:sub(1, boundary - 1)
        end
    end

    return value
end

local function cleanModel(value)
    value = trim(value):lower()
    if value == '' or #value > 64 or not value:match('^[%w_%-]+$') then
        return nil
    end

    return value
end

local function cleanImage(value)
    value = cleanText(value, 512)
    if not value then
        return nil
    end

    local normalized = value:lower()
    if normalized:match('^https://') or normalized:match('^nui://') then
        return value
    end

    return false
end

local function licenseOf(sourceId)
    for _, identifier in ipairs(GetPlayerIdentifiers(sourceId)) do
        if identifier:sub(1, 8) == 'license:' then
            return identifier
        end
    end

    return nil
end

local function characterName(playerData, fallback)
    local info = playerData and playerData.charinfo
    if type(info) == 'table' then
        local first = cleanText(info.firstname, 40)
        local last = cleanText(info.lastname, 40)
        local full = trim(('%s %s'):format(first or '', last or ''))
        if full ~= '' then
            return cleanText(full, 80)
        end
    end

    return cleanText(fallback, 80) or 'Player'
end

local function identityOf(sourceId)
    if not GetPlayerName(sourceId) then
        return nil
    end

    if Config.IdentityScope == 'license' then
        local identifier = licenseOf(sourceId)
        if not identifier then
            return nil
        end

        return {
            type = 'license',
            identifier = identifier,
            name = cleanText(GetPlayerName(sourceId), 80) or 'Player',
        }
    end

    if not Bridge.name then
        Bridge.Resolve()
    end

    if Bridge.name == 'qbox' then
        local ok, player = pcall(function()
            return exports.qbx_core:GetPlayer(sourceId)
        end)
        if not ok or not player or not player.PlayerData or not player.PlayerData.citizenid then
            return nil
        end

        return {
            type = 'character',
            identifier = tostring(player.PlayerData.citizenid),
            name = characterName(player.PlayerData, GetPlayerName(sourceId)),
        }
    end

    if Bridge.name == 'qb' and Bridge.core and Bridge.core.Functions then
        local player = Bridge.core.Functions.GetPlayer(sourceId)
        if not player or not player.PlayerData or not player.PlayerData.citizenid then
            return nil
        end

        return {
            type = 'character',
            identifier = tostring(player.PlayerData.citizenid),
            name = characterName(player.PlayerData, GetPlayerName(sourceId)),
        }
    end

    if Bridge.name == 'esx' and Bridge.core then
        local player = Bridge.core.GetPlayerFromId(sourceId)
        if not player then
            return nil
        end

        local okIdentifier, identifier = pcall(function()
            return player.getIdentifier()
        end)
        if not okIdentifier or not identifier then
            identifier = player.identifier
        end
        if not identifier then
            return nil
        end

        local okName, name = pcall(function()
            return player.getName()
        end)

        return {
            type = 'character',
            identifier = tostring(identifier),
            name = cleanText(okName and name or GetPlayerName(sourceId), 80) or 'Player',
        }
    end

    return nil
end

local function identityKey(identity)
    return identity.type .. '\0' .. identity.identifier
end

local function currentIdentityVersion(identity)
    return identityVersions[identityKey(identity)] or 0
end

local function nextIdentityVersion(identity)
    local key = identityKey(identity)
    local version = (identityVersions[key] or 0) + 1
    identityVersions[key] = version
    return version
end

local function appearanceCharacterIdentifier(sourceId, identity)
    if not Bridge.name then
        Bridge.Resolve()
    end

    if Bridge.name == 'qbox' then
        local ok, player = pcall(function()
            return exports.qbx_core:GetPlayer(sourceId)
        end)
        if ok and player and player.PlayerData and player.PlayerData.citizenid then
            return tostring(player.PlayerData.citizenid)
        end
    elseif Bridge.name == 'qb' and Bridge.core and Bridge.core.Functions then
        local player = Bridge.core.Functions.GetPlayer(sourceId)
        if player and player.PlayerData and player.PlayerData.citizenid then
            return tostring(player.PlayerData.citizenid)
        end
    elseif Bridge.name == 'esx' and Bridge.core then
        local player = Bridge.core.GetPlayerFromId(sourceId)
        if player then
            local ok, identifier = pcall(function()
                return player.getIdentifier()
            end)
            if not ok or not identifier then
                identifier = player.identifier
            end
            if identifier then
                return tostring(identifier)
            end
        end
    end

    if identity and identity.type == 'character' then
        return identity.identifier
    end

    return nil
end

local function clientIdentityKey(sourceId, identity)
    local characterIdentifier = appearanceCharacterIdentifier(sourceId, identity)
    if not characterIdentifier then
        return nil
    end

    return storageNamespace() .. ':' .. stableHash(characterIdentifier)
end

local function sameIdentity(sourceId, expected)
    local current = identityOf(sourceId)
    return current and expected and current.type == expected.type and current.identifier == expected.identifier
end

local function clientIdentityStatus(sourceId, expected, ownerKey)
    if not GetPlayerName(sourceId) or not expected or type(ownerKey) ~= 'string' then
        return 'mismatch'
    end

    local current = identityOf(sourceId)
    if not current then
        return 'unavailable'
    end
    if current.type ~= expected.type or current.identifier ~= expected.identifier then
        return 'mismatch'
    end

    local currentOwnerKey = clientIdentityKey(sourceId, current)
    if not currentOwnerKey then
        return 'unavailable'
    end

    return currentOwnerKey == ownerKey and 'match' or 'mismatch'
end

local function sameClientIdentity(sourceId, expected, ownerKey)
    return clientIdentityStatus(sourceId, expected, ownerKey) == 'match'
end

local function frameworkAdmin(sourceId)
    if Bridge.name == 'esx' and Bridge.core then
        local player = Bridge.core.GetPlayerFromId(sourceId)
        if player then
            local ok, group = pcall(function()
                return player.getGroup()
            end)
            if ok and Config.AdminGroups[group] then
                return true
            end
        end
    end

    if Bridge.name == 'qb' and Bridge.core and Bridge.core.Functions and Bridge.core.Functions.HasPermission then
        for group in pairs(Config.AdminGroups) do
            local ok, allowed = pcall(function()
                return Bridge.core.Functions.HasPermission(sourceId, group)
            end)
            if ok and allowed then
                return true
            end
        end
    end

    if Bridge.name == 'qbox' then
        for group in pairs(Config.AdminGroups) do
            if IsPlayerAceAllowed(sourceId, group) or IsPlayerAceAllowed(sourceId, 'group.' .. group) then
                return true
            end
        end
    end

    return false
end

local function isAdmin(sourceId)
    if IsPlayerAceAllowed(sourceId, Config.AdminAce) then
        return true
    end

    local ok, allowed = pcall(frameworkAdmin, sourceId)
    return ok and allowed or false
end

local function notify(sourceId, kind, key, ...)
    TriggerClientEvent('jrmy_peds:cl:notify', sourceId, kind, key, { ... })
end

local function declineRequest(sourceId, action, ownerKey, selectionKnown, selectedGrant)
    TriggerClientEvent('jrmy_peds:cl:requestDeclined', sourceId, action, ownerKey, selectionKnown == true, tonumber(selectedGrant))
end

local function limited(sourceId, action, milliseconds)
    local now = GetGameTimer()
    limits[sourceId] = limits[sourceId] or {}
    local previous = limits[sourceId][action]
    if previous and now - previous < milliseconds then
        return true
    end

    limits[sourceId][action] = now
    return false
end

local function newToken(prefix, sourceId)
    tokenSequence = tokenSequence + 1
    return ('%s:%s:%s:%s:%s'):format(prefix, sourceId, GetGameTimer(), tokenSequence, math.random(100000, 999999))
end

local function nextEquipVersion(sourceId)
    local version = (equipVersions[sourceId] or 0) + 1
    equipVersions[sourceId] = version
    return version
end

local function clearStalePending(sourceId)
    local changed = false
    local equip = pendingEquip[sourceId]
    if equip and clientIdentityStatus(sourceId, equip.identity, equip.ownerKey) == 'mismatch' then
        pendingEquip[sourceId] = nil
        changed = true
    end
    local restoring = pendingRestore[sourceId]
    if restoring and clientIdentityStatus(sourceId, restoring.identity, restoring.ownerKey) == 'mismatch' then
        pendingRestore[sourceId] = nil
        changed = true
    end
    local equipped = resolvedEquips[sourceId]
    if equipped and clientIdentityStatus(sourceId, equipped.identity, equipped.ownerKey) == 'mismatch' then
        resolvedEquips[sourceId] = nil
        changed = true
    end
    local restored = resolvedRestores[sourceId]
    if restored and clientIdentityStatus(sourceId, restored.identity, restored.ownerKey) == 'mismatch' then
        resolvedRestores[sourceId] = nil
        changed = true
    end
    if changed then
        nextEquipVersion(sourceId)
        limits[sourceId] = nil
        adminTargetSessions[sourceId] = nil
        return true
    end

    return false
end

local function execute(callable)
    local ok, result = pcall(callable)
    if not ok then
        print(('^1[jrmy_peds]^7 %s'):format(tostring(result)))
        return false, nil
    end

    return true, result
end

local function withIdentityLock(identity, callable)
    local key = identityKey(identity)
    local previous = identityLocks[key]
    local gate = promise.new()
    identityLocks[key] = gate

    if previous then
        Citizen.Await(previous)
    end

    local ok, first, second = pcall(callable)
    gate:resolve(true)
    if identityLocks[key] == gate then
        identityLocks[key] = nil
    end

    if not ok then
        print(('^1[jrmy_peds]^7 %s'):format(tostring(first)))
        return false, nil, nil
    end

    return true, first, second
end

local function rollbackSelection(identity, previousGrantId, currentGrantId)
    previousGrantId = tonumber(previousGrantId)
    currentGrantId = tonumber(currentGrantId)

    local okRead, selectedGrantId = execute(function()
        return MySQL.scalar.await([[
            SELECT selected_grant_id
            FROM jrmy_peds_profiles
            WHERE owner_type = ? AND owner_identifier = ?
            LIMIT 1
        ]], { identity.type, identity.identifier })
    end)
    if not okRead then
        return false
    end
    selectedGrantId = tonumber(selectedGrantId)
    if currentGrantId and selectedGrantId ~= currentGrantId then
        return true
    end
    if not currentGrantId and selectedGrantId ~= nil then
        return true
    end

    local expectedGrantId = nil
    if previousGrantId then
        local okPrevious, activePrevious = execute(function()
            return MySQL.scalar.await([[
                SELECT id
                FROM jrmy_peds_grants
                WHERE id = ? AND owner_type = ? AND owner_identifier = ? AND revoked_at IS NULL
                LIMIT 1
            ]], { previousGrantId, identity.type, identity.identifier })
        end)
        if not okPrevious then
            return false
        end
        expectedGrantId = tonumber(activePrevious)
    end

    local okWrite = execute(function()
        if expectedGrantId and currentGrantId then
            MySQL.update.await([[
                UPDATE jrmy_peds_profiles
                SET selected_grant_id = ?
                WHERE owner_type = ? AND owner_identifier = ? AND selected_grant_id = ?
            ]], { expectedGrantId, identity.type, identity.identifier, currentGrantId })
        elseif expectedGrantId then
            MySQL.update.await([[
                UPDATE jrmy_peds_profiles
                SET selected_grant_id = ?
                WHERE owner_type = ? AND owner_identifier = ? AND selected_grant_id IS NULL
            ]], { expectedGrantId, identity.type, identity.identifier })
        elseif currentGrantId then
            MySQL.update.await([[
                UPDATE jrmy_peds_profiles
                SET selected_grant_id = NULL
                WHERE owner_type = ? AND owner_identifier = ? AND selected_grant_id = ?
            ]], { identity.type, identity.identifier, currentGrantId })
        end
    end)
    if not okWrite then
        return false
    end

    local okVerify, verifiedGrantId = execute(function()
        return MySQL.scalar.await([[
            SELECT selected_grant_id
            FROM jrmy_peds_profiles
            WHERE owner_type = ? AND owner_identifier = ?
            LIMIT 1
        ]], { identity.type, identity.identifier })
    end)
    return okVerify and tonumber(verifiedGrantId) == expectedGrantId
end

local function queueSelectionRepair(identity, previousGrantId, currentGrantId, version)
    version = tonumber(version) or currentIdentityVersion(identity)
    if currentIdentityVersion(identity) ~= version then
        return
    end
    selectionRepairs[identityKey(identity)] = {
        identity = {
            type = identity.type,
            identifier = identity.identifier,
            name = identity.name,
        },
        previousGrantId = tonumber(previousGrantId),
        currentGrantId = tonumber(currentGrantId),
        version = version,
    }
end

local function compensateSelection(identity, previousGrantId, currentGrantId, version)
    if rollbackSelection(identity, previousGrantId, currentGrantId) then
        return true
    end

    queueSelectionRepair(identity, previousGrantId, currentGrantId, version)
    return false
end

local function resolveSelectionRepair(identity, clearSelection)
    local key = identityKey(identity)
    local repair = selectionRepairs[key]
    if not repair then
        return true
    end
    if currentIdentityVersion(identity) ~= repair.version then
        if selectionRepairs[key] == repair then
            selectionRepairs[key] = nil
        end
        return true
    end
    if clearSelection == true then
        repair.previousGrantId = nil
    end
    if not rollbackSelection(identity, repair.previousGrantId, repair.currentGrantId) then
        return false
    end
    if selectionRepairs[key] == repair then
        selectionRepairs[key] = nil
    end
    return true
end

local function resolveSelectionRepairs()
    local repairs = {}
    for _, repair in pairs(selectionRepairs) do
        repairs[#repairs + 1] = repair
    end
    for _, repair in ipairs(repairs) do
        local ok, repaired = withIdentityLock(repair.identity, function()
            return resolveSelectionRepair(repair.identity)
        end)
        if not ok or not repaired then
            return false
        end
    end
    return true
end

local function audit(action, actor, target, grantId, model)
    execute(function()
        MySQL.insert.await([[
            INSERT INTO jrmy_peds_audit
                (action, actor_type, actor_identifier, actor_name, target_type, target_identifier, target_name, grant_id, model)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        ]], {
            action,
            actor.type,
            actor.identifier,
            actor.name,
            target.type,
            target.identifier,
            target.name,
            grantId,
            model,
        })
    end)
end

local function onlineIndex()
    local byIdentity = {}
    local players = {}

    for _, playerId in ipairs(GetPlayers()) do
        local sourceId = tonumber(playerId)
        local identity = identityOf(sourceId)
        if identity then
            local entry = {
                source = sourceId,
                name = identity.name,
                identity = identity,
                count = 0,
            }
            players[#players + 1] = entry
            byIdentity[identityKey(identity)] = entry
        end
    end

    table.sort(players, function(a, b)
        return a.name:lower() < b.name:lower()
    end)

    return byIdentity, players
end

local function playerGrants(identity)
    local ok, rows = execute(function()
        return MySQL.query.await([[
            SELECT
                g.id,
                g.model,
                g.label,
                g.kind,
                g.image,
                g.notes,
                DATE_FORMAT(g.granted_at, '%Y-%m-%d') AS granted_date,
                CASE WHEN p.selected_grant_id = g.id THEN 1 ELSE 0 END AS selected
            FROM jrmy_peds_grants g
            LEFT JOIN jrmy_peds_profiles p
                ON p.owner_type = g.owner_type
                AND p.owner_identifier = g.owner_identifier
            WHERE g.owner_type = ?
                AND g.owner_identifier = ?
                AND g.revoked_at IS NULL
            ORDER BY selected DESC, g.label ASC
        ]], { identity.type, identity.identifier })
    end)

    if not ok then
        return nil
    end

    local grants = {}
    for _, row in ipairs(rows or {}) do
        grants[#grants + 1] = {
            id = tonumber(row.id),
            model = row.model,
            label = row.label,
            kind = row.kind == 'gta' and 'gta' or 'custom',
            image = row.image or '',
            notes = row.notes or '',
            grantedDate = row.granted_date or '',
            selected = tonumber(row.selected) == 1,
        }
    end

    return grants
end

local function syncPlayer(sourceId, shouldOpen)
    local identity = identityOf(sourceId)
    if not identity then
        if shouldOpen then
            notify(sourceId, 'error', 'identity_unavailable')
        end
        return
    end

    local okOperation, outcome, grants = withIdentityLock(identity, function()
        if not sameIdentity(sourceId, identity) then
            return 'identity_changed'
        end
        if not resolveSelectionRepair(identity) then
            return 'db_error'
        end

        local rows = playerGrants(identity)
        return rows and 'success' or 'db_error', rows
    end)
    if not okOperation or outcome == 'db_error' then
        notify(sourceId, 'error', 'db_error')
        return
    end
    if outcome ~= 'success' or not grants then
        return
    end

    local ownerKey = clientIdentityKey(sourceId, identity)
    if not ownerKey then
        if shouldOpen then
            notify(sourceId, 'error', 'identity_unavailable')
        end
        return
    end

    if not sameClientIdentity(sourceId, identity, ownerKey) then
        return
    end

    if shouldOpen and #grants == 0 then
        notify(sourceId, 'error', 'no_peds')
        return
    end

    local eventName = shouldOpen and 'jrmy_peds:cl:open' or 'jrmy_peds:cl:playerData'
    TriggerClientEvent(eventName, sourceId, {
        mode = 'player',
        strings = Bridge.UI(),
        locale = Config.Locale,
        player = { name = identity.name },
        ownerKey = ownerKey,
        grants = grants,
    })
end

local function adminRows()
    local ok, rows = execute(function()
        return MySQL.query.await([[
            SELECT
                g.id,
                g.owner_type,
                g.owner_identifier,
                g.owner_name,
                g.model,
                g.label,
                g.kind,
                g.image,
                g.notes,
                g.granted_by_name,
                DATE_FORMAT(g.granted_at, '%Y-%m-%d') AS granted_date,
                CASE WHEN p.selected_grant_id = g.id THEN 1 ELSE 0 END AS selected
            FROM jrmy_peds_grants g
            LEFT JOIN jrmy_peds_profiles p
                ON p.owner_type = g.owner_type
                AND p.owner_identifier = g.owner_identifier
            WHERE g.revoked_at IS NULL
            ORDER BY g.owner_name ASC, g.label ASC
        ]])
    end)

    if not ok then
        return nil
    end

    local byIdentity, players = onlineIndex()
    local assignments = {}
    local owners = {}
    local selectedCount = 0

    for _, row in ipairs(rows or {}) do
        local key = row.owner_type .. '\0' .. row.owner_identifier
        local online = byIdentity[key]
        if online then
            online.count = online.count + 1
        end
        owners[key] = true
        if tonumber(row.selected) == 1 then
            selectedCount = selectedCount + 1
        end

        assignments[#assignments + 1] = {
            id = tonumber(row.id),
            ownerName = row.owner_name,
            source = online and online.source or false,
            online = online ~= nil,
            model = row.model,
            label = row.label,
            kind = row.kind == 'gta' and 'gta' or 'custom',
            image = row.image or '',
            notes = row.notes or '',
            grantedBy = row.granted_by_name,
            grantedDate = row.granted_date or '',
            selected = tonumber(row.selected) == 1,
        }
    end

    local playerPayload = {}
    for _, player in ipairs(players) do
        playerPayload[#playerPayload + 1] = {
            source = player.source,
            name = player.name,
            count = player.count,
        }
    end

    local ownerCount = 0
    for _ in pairs(owners) do
        ownerCount = ownerCount + 1
    end

    return {
        players = playerPayload,
        assignments = assignments,
        stats = {
            players = ownerCount,
            peds = #assignments,
            selected = selectedCount,
        },
    }, players
end

local function sendAdminData(sourceId, shouldOpen)
    if not isAdmin(sourceId) then
        notify(sourceId, 'error', 'not_admin')
        if not shouldOpen then
            TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'refresh', false)
        end
        return
    end

    local identity = identityOf(sourceId)
    if not identity then
        notify(sourceId, 'error', 'identity_unavailable')
        if not shouldOpen then
            TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'refresh', false)
        end
        return
    end

    if not resolveSelectionRepairs() then
        adminTargetSessions[sourceId] = nil
        notify(sourceId, 'error', 'db_error')
        if not shouldOpen then
            TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'refresh', false)
        end
        return
    end

    local data, onlinePlayers = adminRows()
    if not data then
        adminTargetSessions[sourceId] = nil
        notify(sourceId, 'error', 'db_error')
        if not shouldOpen then
            TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'refresh', false)
        end
        return
    end

    local ownerKey = clientIdentityKey(sourceId, identity)
    if not ownerKey or not sameClientIdentity(sourceId, identity, ownerKey) or not isAdmin(sourceId) then
        adminTargetSessions[sourceId] = nil
        if not shouldOpen and GetPlayerName(sourceId) then
            TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'refresh', false)
        end
        return
    end

    data.ownerKey = ownerKey

    local session = {
        actor = identity,
        expires = GetGameTimer() + 1800000,
        targets = {},
    }
    for index, player in ipairs(onlinePlayers or {}) do
        local token = newToken('target', player.source)
        data.players[index].token = token
        session.targets[token] = {
            source = player.source,
            identity = player.identity,
        }
    end
    adminTargetSessions[sourceId] = session

    if shouldOpen then
        TriggerClientEvent('jrmy_peds:cl:open', sourceId, {
            mode = 'admin',
            strings = Bridge.UI(),
            locale = Config.Locale,
            player = { name = identity.name },
            ownerKey = ownerKey,
            admin = data,
        })
    else
        TriggerClientEvent('jrmy_peds:cl:adminData', sourceId, data)
    end
end

local function onlineSource(identity)
    for _, playerId in ipairs(GetPlayers()) do
        local sourceId = tonumber(playerId)
        local current = identityOf(sourceId)
        if current and current.type == identity.type and current.identifier == identity.identifier then
            return sourceId
        end
    end

    return nil
end

local function refreshAdmin(sourceId)
    if GetPlayerName(sourceId) then
        sendAdminData(sourceId, false)
    end
end

local function finishGrant(validation)
    local actor = validation.actor
    local target = validation.target
    local payload = validation.payload
    local okOperation, result = withIdentityLock(target, function()
        local count = MySQL.scalar.await([[
            SELECT COUNT(*)
            FROM jrmy_peds_grants
            WHERE owner_type = ? AND owner_identifier = ? AND revoked_at IS NULL
        ]], { target.type, target.identifier })

        local existing = MySQL.single.await([[
            SELECT id, revoked_at
            FROM jrmy_peds_grants
            WHERE owner_type = ? AND owner_identifier = ? AND model = ?
            LIMIT 1
        ]], { target.type, target.identifier, payload.model })

        local addsActiveGrant = not existing or existing.revoked_at ~= nil
        if addsActiveGrant and tonumber(count or 0) >= Config.MaxPedsPerPlayer then
            return { status = 'max_peds' }
        end

        if not sameIdentity(validation.adminSource, actor) or not isAdmin(validation.adminSource) then
            return { status = 'not_admin' }
        end

        if not sameIdentity(validation.targetSource, target) then
            return { status = 'player_not_found' }
        end

        MySQL.query.await([[
            INSERT INTO jrmy_peds_grants
                (owner_type, owner_identifier, owner_name, model, label, kind, image, notes, granted_by_type, granted_by_identifier, granted_by_name)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE
                owner_name = VALUES(owner_name),
                label = VALUES(label),
                kind = VALUES(kind),
                image = VALUES(image),
                notes = VALUES(notes),
                granted_by_type = VALUES(granted_by_type),
                granted_by_identifier = VALUES(granted_by_identifier),
                granted_by_name = VALUES(granted_by_name),
                granted_at = CURRENT_TIMESTAMP,
                revoked_at = NULL,
                revoked_by_identifier = NULL,
                revoked_by_name = NULL
        ]], {
            target.type,
            target.identifier,
            target.name,
            payload.model,
            payload.label,
            payload.kind,
            payload.image,
            payload.notes,
            actor.type,
            actor.identifier,
            actor.name,
        })

        local grant = MySQL.single.await([[
            SELECT id
            FROM jrmy_peds_grants
            WHERE owner_type = ? AND owner_identifier = ? AND model = ?
            LIMIT 1
        ]], { target.type, target.identifier, payload.model })

        if not grant then
            return { status = 'db_error' }
        end

        return {
            status = 'success',
            existing = existing ~= nil,
            grantId = tonumber(grant.id),
        }
    end)

    if not okOperation or not result then
        result = { status = 'db_error' }
    end

    if result.status ~= 'success' then
        if GetPlayerName(validation.adminSource) then
            notify(validation.adminSource, 'error', result.status)
            TriggerClientEvent('jrmy_peds:cl:adminResult', validation.adminSource, 'save', false)
        end
        return
    end

    audit(result.existing and 'regrant' or 'grant', actor, target, result.grantId, payload.model)
    notify(validation.adminSource, 'success', 'grant_saved', target.name)
    TriggerClientEvent('jrmy_peds:cl:adminResult', validation.adminSource, 'save', true)

    local targetSource = onlineSource(target)
    if targetSource then
        notify(targetSource, 'success', 'grant_received', payload.label)
        syncPlayer(targetSource, false)
    end

    refreshAdmin(validation.adminSource)
end

local function rememberEquipResolution(sourceId, pending, success, reason, data)
    local resolution = {
        token = pending.token,
        identity = pending.identity,
        ownerKey = pending.ownerKey,
        version = equipVersions[sourceId],
        success = success == true,
        reason = reason,
        data = data,
        grantId = pending.grantId,
    }
    resolvedEquips[sourceId] = resolution
    return resolution
end

local function sendEquipResolution(sourceId, resolution)
    if not GetPlayerName(sourceId)
        or equipVersions[sourceId] ~= resolution.version
    then
        return
    end
    TriggerClientEvent(
        'jrmy_peds:cl:applyConfirmed',
        sourceId,
        resolution.success,
        resolution.reason,
        resolution.data,
        resolution.token,
        resolution.ownerKey
    )
end

local function resolveEquip(sourceId, pending, success, reason, data)
    if pendingEquip[sourceId] and pendingEquip[sourceId].token == pending.token then
        pendingEquip[sourceId] = nil
    end
    local resolution = rememberEquipResolution(sourceId, pending, success, reason, data)
    sendEquipResolution(sourceId, resolution)
    return resolution
end

local function startEquip(sourceId, grantId, automatic)
    if pendingRestore[sourceId] then
        if not automatic then
            declineRequest(sourceId, 'equip')
        end
        return false
    end

    local identity = identityOf(sourceId)
    if not identity then
        if not automatic then
            notify(sourceId, 'error', 'identity_unavailable')
            declineRequest(sourceId, 'equip')
        end
        return false
    end

    local ownerKey = clientIdentityKey(sourceId, identity)
    if not ownerKey then
        if not automatic then
            notify(sourceId, 'error', 'identity_unavailable')
            declineRequest(sourceId, 'equip')
        end
        return false
    end
    local version = nextEquipVersion(sourceId)

    local ok, grant = execute(function()
        return MySQL.single.await([[
            SELECT g.id, g.model, g.label
            FROM jrmy_peds_grants g
            WHERE g.id = ?
                AND g.owner_type = ?
                AND g.owner_identifier = ?
                AND g.revoked_at IS NULL
            LIMIT 1
        ]], { grantId, identity.type, identity.identifier })
    end)

    if not ok then
        notify(sourceId, 'error', 'db_error')
        if not automatic then
            declineRequest(sourceId, 'equip')
        end
        return false
    end

    if not grant or not sameClientIdentity(sourceId, identity, ownerKey) or equipVersions[sourceId] ~= version then
        if not automatic then
            notify(sourceId, 'error', 'assignment_missing')
            declineRequest(sourceId, 'equip')
        end
        return false
    end

    local token = newToken('equip', sourceId)
    resolvedEquips[sourceId] = nil
    resolvedRestores[sourceId] = nil
    pendingEquip[sourceId] = {
        token = token,
        identity = identity,
        ownerKey = ownerKey,
        grantId = tonumber(grant.id),
        model = grant.model,
        label = grant.label,
        automatic = automatic == true,
        version = version,
        expires = GetGameTimer() + Config.ModelLoadTimeout + 5000,
    }

    TriggerClientEvent('jrmy_peds:cl:applyPed', sourceId, {
        token = token,
        id = tonumber(grant.id),
        model = grant.model,
        label = grant.label,
        automatic = automatic == true,
        ownerKey = ownerKey,
    })

    SetTimeout(Config.ModelLoadTimeout + 5000, function()
        local pending = pendingEquip[sourceId]
        if pending and pending.token == token then
            pendingEquip[sourceId] = nil
            nextEquipVersion(sourceId)
            local resolution = rememberEquipResolution(sourceId, pending, false, 'model_timeout')
            sendEquipResolution(sourceId, resolution)
            if not pending.automatic then
                declineRequest(sourceId, 'equip')
            end
        end
    end)
    return true
end

RegisterNetEvent('jrmy_peds:sv:openPlayer', function()
    local sourceId = source
    if limited(sourceId, 'openPlayer', 700) then
        return
    end

    if not databaseReady then
        notify(sourceId, 'error', 'db_error')
        return
    end

    syncPlayer(sourceId, true)
end)

RegisterNetEvent('jrmy_peds:sv:openAdmin', function()
    local sourceId = source
    if limited(sourceId, 'openAdmin', 700) then
        return
    end

    if not databaseReady then
        notify(sourceId, 'error', 'db_error')
        return
    end

    sendAdminData(sourceId, true)
end)

RegisterNetEvent('jrmy_peds:sv:adminRefresh', function()
    local sourceId = source
    if limited(sourceId, 'adminRefresh', 800) then
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'refresh', false)
        return
    end

    if not databaseReady then
        notify(sourceId, 'error', 'db_error')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'refresh', false)
        return
    end

    sendAdminData(sourceId, false)
end)

RegisterNetEvent('jrmy_peds:sv:adminSave', function(data)
    local sourceId = source
    if not databaseReady then
        notify(sourceId, 'error', 'db_error')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'save', false)
        return
    end

    if limited(sourceId, 'adminSave', 600) then
        notify(sourceId, 'error', 'cooldown')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'save', false)
        return
    end

    if not isAdmin(sourceId) then
        notify(sourceId, 'error', 'not_admin')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'save', false)
        return
    end

    if type(data) ~= 'table' then
        notify(sourceId, 'error', 'invalid_request')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'save', false)
        return
    end

    local actor = identityOf(sourceId)
    if not actor then
        notify(sourceId, 'error', 'identity_unavailable')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'save', false)
        return
    end

    local grantId = tonumber(data.id)
    local label = cleanText(data.label, 80)
    local kind = data.kind == 'gta' and 'gta' or 'custom'
    local image = cleanImage(data.image)
    local notes = cleanText(data.notes, 220)

    if not label or image == false then
        notify(sourceId, 'error', 'invalid_request')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'save', false)
        return
    end

    if grantId then
        local okGrant, grant = execute(function()
            return MySQL.single.await([[
                SELECT id, owner_type, owner_identifier, owner_name, model
                FROM jrmy_peds_grants
                WHERE id = ? AND revoked_at IS NULL
                LIMIT 1
            ]], { grantId })
        end)

        if not okGrant or not grant then
            notify(sourceId, 'error', okGrant and 'assignment_missing' or 'db_error')
            TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'save', false)
            return
        end

        if not sameIdentity(sourceId, actor) or not isAdmin(sourceId) then
            notify(sourceId, 'error', 'not_admin')
            TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'save', false)
            return
        end

        local target = {
            type = grant.owner_type,
            identifier = grant.owner_identifier,
            name = grant.owner_name,
        }
        local okOperation, outcome = withIdentityLock(target, function()
            if not sameIdentity(sourceId, actor) or not isAdmin(sourceId) then
                return 'not_admin'
            end

            local current = MySQL.single.await([[
                SELECT id
                FROM jrmy_peds_grants
                WHERE id = ? AND owner_type = ? AND owner_identifier = ? AND revoked_at IS NULL
                LIMIT 1
            ]], { grantId, target.type, target.identifier })
            if not current then
                return 'assignment_missing'
            end

            MySQL.update.await([[
                UPDATE jrmy_peds_grants
                SET label = ?, kind = ?, image = ?, notes = ?
                WHERE id = ? AND owner_type = ? AND owner_identifier = ? AND revoked_at IS NULL
            ]], { label, kind, image, notes, grantId, target.type, target.identifier })

            local verified = MySQL.scalar.await([[
                SELECT id
                FROM jrmy_peds_grants
                WHERE id = ? AND owner_type = ? AND owner_identifier = ? AND revoked_at IS NULL
                LIMIT 1
            ]], { grantId, target.type, target.identifier })
            if tonumber(verified) ~= grantId then
                return 'assignment_missing'
            end

            return 'success'
        end)

        if not okOperation then
            outcome = 'db_error'
        end
        if outcome ~= 'success' then
            local key = outcome == 'not_admin' and 'not_admin' or outcome == 'assignment_missing' and 'assignment_missing' or 'db_error'
            notify(sourceId, 'error', key)
            TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'save', false)
            return
        end
        audit('update', actor, target, grantId, grant.model)
        notify(sourceId, 'success', 'grant_updated')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'save', true)

        local targetSource = onlineSource(target)
        if targetSource then
            syncPlayer(targetSource, false)
        end

        refreshAdmin(sourceId)
        return
    end

    local targetToken = type(data.targetToken) == 'string' and #data.targetToken <= 96 and data.targetToken or nil
    local model = cleanModel(data.model)
    local session = adminTargetSessions[sourceId]
    local targetEntry = session and targetToken and session.targets[targetToken] or nil
    local sessionValid = session
        and session.expires >= GetGameTimer()
        and sameIdentity(sourceId, session.actor)
        and session.actor.type == actor.type
        and session.actor.identifier == actor.identifier
    if not model or not sessionValid or not targetEntry then
        notify(sourceId, 'error', model and 'player_not_found' or 'model_invalid')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'save', false)
        return
    end

    local targetSource = targetEntry.source
    local target = targetEntry.identity
    if not GetPlayerName(targetSource) or not sameIdentity(targetSource, target) or not sameIdentity(sourceId, actor) or not isAdmin(sourceId) then
        notify(sourceId, 'error', 'player_not_found')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'save', false)
        return
    end

    local token = newToken('validate', targetSource)
    pendingValidations[token] = {
        adminSource = sourceId,
        targetSource = targetSource,
        actor = actor,
        target = target,
        payload = {
            model = model,
            label = label,
            kind = kind,
            image = image,
            notes = notes,
        },
    }

    TriggerClientEvent('jrmy_peds:cl:validateModel', targetSource, token, model)

    SetTimeout(Config.ModelLoadTimeout + 2000, function()
        local pending = pendingValidations[token]
        if pending then
            pendingValidations[token] = nil
            if GetPlayerName(pending.adminSource) then
                notify(pending.adminSource, 'error', 'validation_timeout')
                TriggerClientEvent('jrmy_peds:cl:adminResult', pending.adminSource, 'save', false)
            end
        end
    end)
end)

RegisterNetEvent('jrmy_peds:sv:modelValidation', function(token, valid, reason)
    local sourceId = source
    if type(token) ~= 'string' then
        return
    end

    local validation = pendingValidations[token]
    if not validation or validation.targetSource ~= sourceId then
        return
    end

    pendingValidations[token] = nil
    if not sameIdentity(sourceId, validation.target) or not sameIdentity(validation.adminSource, validation.actor) or not isAdmin(validation.adminSource) then
        if GetPlayerName(validation.adminSource) then
            notify(validation.adminSource, 'error', sameIdentity(sourceId, validation.target) and 'not_admin' or 'player_not_found')
            TriggerClientEvent('jrmy_peds:cl:adminResult', validation.adminSource, 'save', false)
        end
        return
    end

    if valid ~= true then
        local allowedReasons = {
            model_invalid = true,
            model_unavailable = true,
            model_timeout = true,
        }
        local key = allowedReasons[reason] and reason or 'model_unavailable'
        notify(validation.adminSource, 'error', key)
        TriggerClientEvent('jrmy_peds:cl:adminResult', validation.adminSource, 'save', false)
        return
    end

    finishGrant(validation)
end)

RegisterNetEvent('jrmy_peds:sv:adminDelete', function(grantId)
    local sourceId = source
    grantId = tonumber(grantId)
    if not databaseReady then
        notify(sourceId, 'error', 'db_error')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'delete', false)
        return
    end

    if limited(sourceId, 'adminDelete', 600) then
        notify(sourceId, 'error', 'cooldown')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'delete', false)
        return
    end

    if not grantId then
        notify(sourceId, 'error', 'invalid_request')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'delete', false)
        return
    end

    if not isAdmin(sourceId) then
        notify(sourceId, 'error', 'not_admin')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'delete', false)
        return
    end

    local actor = identityOf(sourceId)
    if not actor then
        notify(sourceId, 'error', 'identity_unavailable')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'delete', false)
        return
    end

    local okGrant, grant = execute(function()
        return MySQL.single.await([[
            SELECT
                g.id,
                g.owner_type,
                g.owner_identifier,
                g.owner_name,
                g.model,
                g.label,
                CASE WHEN p.selected_grant_id = g.id THEN 1 ELSE 0 END AS selected
            FROM jrmy_peds_grants g
            LEFT JOIN jrmy_peds_profiles p
                ON p.owner_type = g.owner_type
                AND p.owner_identifier = g.owner_identifier
            WHERE g.id = ? AND g.revoked_at IS NULL
            LIMIT 1
        ]], { grantId })
    end)

    if not okGrant or not grant or not sameIdentity(sourceId, actor) or not isAdmin(sourceId) then
        notify(sourceId, 'error', okGrant and 'assignment_missing' or 'db_error')
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'delete', false)
        return
    end

    local target = {
        type = grant.owner_type,
        identifier = grant.owner_identifier,
        name = grant.owner_name,
    }
    local okOperation, outcome, wasSelected = withIdentityLock(target, function()
        if not sameIdentity(sourceId, actor) or not isAdmin(sourceId) then
            return 'not_admin'
        end
        if not resolveSelectionRepair(target) then
            return 'db_error'
        end

        local current = MySQL.single.await([[
            SELECT
                g.id,
                CASE WHEN p.selected_grant_id = g.id THEN 1 ELSE 0 END AS selected
            FROM jrmy_peds_grants g
            LEFT JOIN jrmy_peds_profiles p
                ON p.owner_type = g.owner_type
                AND p.owner_identifier = g.owner_identifier
            WHERE g.id = ? AND g.revoked_at IS NULL
            LIMIT 1
        ]], { grantId })

        if not current then
            return 'assignment_missing'
        end

        local wasSelected = tonumber(current.selected) == 1
        local transactionSuccess = MySQL.transaction.await({
            {
                query = [[
                    UPDATE jrmy_peds_grants
                    SET revoked_at = CURRENT_TIMESTAMP, revoked_by_identifier = ?, revoked_by_name = ?
                    WHERE id = ? AND revoked_at IS NULL
                ]],
                values = { actor.identifier, actor.name, grantId },
            },
            {
                query = [[
                    UPDATE jrmy_peds_profiles
                    SET selected_grant_id = NULL
                    WHERE owner_type = ? AND owner_identifier = ? AND selected_grant_id = ?
                ]],
                values = { grant.owner_type, grant.owner_identifier, grantId },
            },
        })

        if transactionSuccess ~= true then
            return 'db_error'
        end

        if wasSelected then
            nextIdentityVersion(target)
        end

        return 'success', wasSelected
    end)

    if not okOperation then
        outcome = 'db_error'
    end

    if outcome ~= 'success' then
        local key = outcome == 'not_admin' and 'not_admin' or outcome == 'assignment_missing' and 'assignment_missing' or 'db_error'
        notify(sourceId, 'error', key)
        TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'delete', false)
        return
    end

    audit('revoke', actor, target, grantId, grant.model)
    notify(sourceId, 'success', 'grant_revoked')
    TriggerClientEvent('jrmy_peds:cl:adminResult', sourceId, 'delete', true)

    local targetSource = onlineSource(target)
    if targetSource then
        local targetOwnerKey = clientIdentityKey(targetSource, target)
        if targetOwnerKey and sameClientIdentity(targetSource, target, targetOwnerKey) then
            local targetPendingEquip = pendingEquip[targetSource]
            if targetPendingEquip and targetPendingEquip.grantId == grantId then
                nextEquipVersion(targetSource)
                resolveEquip(targetSource, targetPendingEquip, false, 'assignment_missing')
            else
                local targetResolvedEquip = resolvedEquips[targetSource]
                if targetResolvedEquip and targetResolvedEquip.grantId == grantId then
                    nextEquipVersion(targetSource)
                    local resolution = rememberEquipResolution(targetSource, targetResolvedEquip, false, 'assignment_missing')
                    sendEquipResolution(targetSource, resolution)
                end
            end
            notify(targetSource, 'error', 'grant_removed', grant.label)
            TriggerClientEvent('jrmy_peds:cl:grantRevoked', targetSource, grantId, wasSelected == true, targetOwnerKey)
            syncPlayer(targetSource, false)
        end
    end

    refreshAdmin(sourceId)
end)

RegisterNetEvent('jrmy_peds:sv:equip', function(grantId)
    local sourceId = source
    grantId = tonumber(grantId)
    if not databaseReady then
        notify(sourceId, 'error', 'db_error')
        declineRequest(sourceId, 'equip')
        return
    end

    if not grantId then
        notify(sourceId, 'error', 'invalid_request')
        declineRequest(sourceId, 'equip')
        return
    end

    clearStalePending(sourceId)
    if limited(sourceId, 'equip', Config.ChangeCooldown) or pendingEquip[sourceId] or pendingRestore[sourceId] then
        notify(sourceId, 'error', 'cooldown')
        declineRequest(sourceId, 'equip')
        return
    end

    startEquip(sourceId, grantId, false)
end)

RegisterNetEvent('jrmy_peds:sv:cancelEquip', function(token)
    local sourceId = source
    local pending = pendingEquip[sourceId]
    if pending and type(token) == 'string' and pending.token == token then
        pendingEquip[sourceId] = nil
        nextEquipVersion(sourceId)
    end
end)

RegisterNetEvent('jrmy_peds:sv:equipResult', function(token, success, reason)
    local sourceId = source
    if type(token) ~= 'string' or #token > 96 then
        return
    end

    local pending = pendingEquip[sourceId]
    if not pending or token ~= pending.token then
        local resolution = resolvedEquips[sourceId]
        if resolution and resolution.token == token then
            sendEquipResolution(sourceId, resolution)
        end
        return
    end
    if pending.processing then
        return
    end
    pending.processing = true

    if not sameClientIdentity(sourceId, pending.identity, pending.ownerKey) then
        nextEquipVersion(sourceId)
        resolveEquip(sourceId, pending, false, 'identity_unavailable')
        return
    end

    if success ~= true then
        pendingEquip[sourceId] = nil
        local allowedReasons = {
            model_invalid = true,
            model_unavailable = true,
            model_timeout = true,
            blocked_vehicle = true,
            blocked_dead = true,
            cooldown = true,
        }
        local key = allowedReasons[reason] and reason or 'model_unavailable'
        resolveEquip(sourceId, pending, false, key)
        return
    end

    local okOperation, outcome = withIdentityLock(pending.identity, function()
        if equipVersions[sourceId] ~= pending.version then
            return 'cancelled'
        end
        if not sameClientIdentity(sourceId, pending.identity, pending.ownerKey) then
            return 'identity_changed'
        end
        if not resolveSelectionRepair(pending.identity) then
            return 'db_error'
        end

        local okPrevious, previousGrantId = execute(function()
            return MySQL.scalar.await([[
                SELECT selected_grant_id
                FROM jrmy_peds_profiles
                WHERE owner_type = ? AND owner_identifier = ?
                LIMIT 1
            ]], {
                pending.identity.type,
                pending.identity.identifier,
            })
        end)
        if not okPrevious then
            return 'db_error'
        end
        previousGrantId = tonumber(previousGrantId)
        if pending.automatic and previousGrantId ~= pending.grantId then
            return 'assignment_missing'
        end

        local cancellation = equipVersions[sourceId] ~= pending.version and 'cancelled' or nil
        if not cancellation and not sameClientIdentity(sourceId, pending.identity, pending.ownerKey) then
            cancellation = 'identity_changed'
        end
        if cancellation then
            return cancellation
        end

        local okWrite, affected = execute(function()
            return MySQL.update.await([[
                INSERT INTO jrmy_peds_profiles (owner_type, owner_identifier, selected_grant_id)
                SELECT ?, ?, g.id
                FROM jrmy_peds_grants g
                WHERE g.id = ?
                    AND g.owner_type = ?
                    AND g.owner_identifier = ?
                    AND g.revoked_at IS NULL
                ON DUPLICATE KEY UPDATE selected_grant_id = VALUES(selected_grant_id)
            ]], {
                pending.identity.type,
                pending.identity.identifier,
                pending.grantId,
                pending.identity.type,
                pending.identity.identifier,
            })
        end)

        if not okWrite or affected == nil then
            return 'db_error'
        end

        local selectionChanged = tonumber(affected) and tonumber(affected) > 0
        local selectionVersion = selectionChanged and nextIdentityVersion(pending.identity) or currentIdentityVersion(pending.identity)

        cancellation = equipVersions[sourceId] ~= pending.version and 'cancelled' or nil
        if not cancellation and not sameClientIdentity(sourceId, pending.identity, pending.ownerKey) then
            cancellation = 'identity_changed'
        end
        if cancellation then
            return compensateSelection(pending.identity, previousGrantId, pending.grantId, selectionVersion) and cancellation or 'rollback_failed'
        end

        local okVerify, selectedGrant = execute(function()
            return MySQL.scalar.await([[
                SELECT g.id
                FROM jrmy_peds_profiles p
                INNER JOIN jrmy_peds_grants g
                    ON g.id = p.selected_grant_id
                    AND g.owner_type = p.owner_type
                    AND g.owner_identifier = p.owner_identifier
                    AND g.revoked_at IS NULL
                WHERE p.owner_type = ?
                    AND p.owner_identifier = ?
                    AND p.selected_grant_id = ?
                LIMIT 1
            ]], {
                pending.identity.type,
                pending.identity.identifier,
                pending.grantId,
            })
        end)

        cancellation = equipVersions[sourceId] ~= pending.version and 'cancelled' or nil
        if not cancellation and not sameClientIdentity(sourceId, pending.identity, pending.ownerKey) then
            cancellation = 'identity_changed'
        end
        if cancellation then
            return compensateSelection(pending.identity, previousGrantId, pending.grantId, selectionVersion) and cancellation or 'rollback_failed'
        end

        if not okVerify then
            return compensateSelection(pending.identity, previousGrantId, pending.grantId, selectionVersion) and 'db_error' or 'rollback_failed'
        end

        if tonumber(selectedGrant) ~= pending.grantId then
            return 'assignment_missing'
        end

        if not selectionChanged and previousGrantId ~= pending.grantId then
            selectionVersion = nextIdentityVersion(pending.identity)
        end

        cancellation = equipVersions[sourceId] ~= pending.version and 'cancelled' or nil
        if not cancellation and not sameClientIdentity(sourceId, pending.identity, pending.ownerKey) then
            cancellation = 'identity_changed'
        end
        if cancellation then
            return compensateSelection(pending.identity, previousGrantId, pending.grantId, selectionVersion) and cancellation or 'rollback_failed'
        end

        return 'success'
    end)

    if not okOperation then
        outcome = 'db_error'
    end

    if pendingEquip[sourceId] ~= pending then
        local resolution = resolvedEquips[sourceId]
        if resolution and resolution.token == pending.token then
            sendEquipResolution(sourceId, resolution)
        end
        return
    end

    if outcome == 'cancelled' then
        pendingEquip[sourceId] = nil
        return
    end

    if outcome == 'identity_changed' then
        nextEquipVersion(sourceId)
        resolveEquip(sourceId, pending, false, 'identity_unavailable')
        return
    end

    if outcome ~= 'success' then
        resolveEquip(sourceId, pending, false, outcome == 'assignment_missing' and 'assignment_missing' or 'db_error')
        return
    end

    resolveEquip(sourceId, pending, true, nil, {
        id = pending.grantId,
        label = pending.label,
        automatic = pending.automatic,
    })
    audit('equip', pending.identity, pending.identity, pending.grantId, pending.model)
end)

local function rememberRestoreResolution(sourceId, request, status, reason, selectedGrant)
    local resolution = {
        token = request.token,
        identity = request.identity,
        ownerKey = request.ownerKey,
        silent = request.silent,
        status = status,
        reason = reason,
        selectedGrant = tonumber(selectedGrant),
    }
    resolvedRestores[sourceId] = resolution
    return resolution
end

local function sendRestoreResolution(sourceId, resolution)
    if not GetPlayerName(sourceId) or not sameClientIdentity(sourceId, resolution.identity, resolution.ownerKey) then
        return
    end
    if resolution.status == 'confirmed' then
        TriggerClientEvent('jrmy_peds:cl:restoreConfirmed', sourceId, resolution.token, resolution.silent, resolution.ownerKey)
    else
        TriggerClientEvent('jrmy_peds:cl:restoreRejected', sourceId, resolution.token, resolution.ownerKey, resolution.reason, resolution.selectedGrant)
    end
end

local scheduleRestoreWatchdog = nil

local function inspectRestoredRequest(sourceId, request)
    if pendingRestore[sourceId] ~= request or equipVersions[sourceId] ~= request.version then
        return
    end
    if request.processing then
        scheduleRestoreWatchdog(sourceId, request, 5000)
        return
    end

    request.processing = true
    local okOperation, outcome, selectedGrant = withIdentityLock(request.identity, function()
        if pendingRestore[sourceId] ~= request or equipVersions[sourceId] ~= request.version then
            return 'cancelled'
        end
        if not resolveSelectionRepair(request.identity, true) then
            return 'retry'
        end

        local okRead, currentGrant = execute(function()
            return MySQL.scalar.await([[
                SELECT selected_grant_id
                FROM jrmy_peds_profiles
                WHERE owner_type = ? AND owner_identifier = ?
                LIMIT 1
            ]], { request.identity.type, request.identity.identifier })
        end)
        if not okRead then
            return 'retry'
        end
        if pendingRestore[sourceId] ~= request or equipVersions[sourceId] ~= request.version then
            return 'cancelled'
        end

        currentGrant = tonumber(currentGrant)
        if currentGrant and currentGrant ~= request.grantId then
            return 'selection_changed', currentGrant
        end
        if currentGrant then
            local selectionVersion = nextIdentityVersion(request.identity)
            if not compensateSelection(request.identity, nil, currentGrant, selectionVersion) then
                return 'retry', currentGrant
            end
        end
        return 'success', currentGrant or request.grantId
    end)

    if not okOperation then
        outcome = 'retry'
    end
    if pendingRestore[sourceId] ~= request or equipVersions[sourceId] ~= request.version then
        return
    end
    if outcome == 'retry' then
        request.processing = false
        scheduleRestoreWatchdog(sourceId, request, 5000)
        return
    end
    if outcome == 'cancelled' then
        pendingRestore[sourceId] = nil
        return
    end

    pendingRestore[sourceId] = nil
    if outcome == 'success' then
        local resolution = rememberRestoreResolution(sourceId, request, 'confirmed')
        sendRestoreResolution(sourceId, resolution)
        if selectedGrant then
            audit('restore', request.identity, request.identity, tonumber(selectedGrant), nil)
        end
        if sameClientIdentity(sourceId, request.identity, request.ownerKey) then
            syncPlayer(sourceId, false)
        end
        return
    end

    local resolution = rememberRestoreResolution(sourceId, request, 'rejected', outcome, selectedGrant)
    sendRestoreResolution(sourceId, resolution)
    if outcome == 'selection_changed' and sameClientIdentity(sourceId, request.identity, request.ownerKey) then
        notify(sourceId, 'error', 'assignment_missing')
        syncPlayer(sourceId, false)
    end
end

scheduleRestoreWatchdog = function(sourceId, request, delay)
    if request.watchdogScheduled or pendingRestore[sourceId] ~= request then
        return
    end
    request.watchdogScheduled = true
    SetTimeout(delay, function()
        request.watchdogScheduled = false
        if pendingRestore[sourceId] == request and request.physicalRestored then
            inspectRestoredRequest(sourceId, request)
        end
    end)
end

RegisterNetEvent('jrmy_peds:sv:restore', function(silent, requestedOwnerKey, expectedGrantId, restoreActive)
    local sourceId = source
    expectedGrantId = tonumber(expectedGrantId)
    if not databaseReady then
        notify(sourceId, 'error', 'db_error')
        declineRequest(sourceId, 'restore')
        return
    end

    clearStalePending(sourceId)
    if limited(sourceId, 'restore', 2500) then
        notify(sourceId, 'error', 'cooldown')
        declineRequest(sourceId, 'restore')
        return
    end
    if pendingEquip[sourceId] or pendingRestore[sourceId] then
        notify(sourceId, 'error', 'cooldown')
        declineRequest(sourceId, 'restore')
        return
    end

    local identity = identityOf(sourceId)
    if not identity then
        notify(sourceId, 'error', 'identity_unavailable')
        declineRequest(sourceId, 'restore')
        return
    end
    local ownerKey = clientIdentityKey(sourceId, identity)
    if not ownerKey or type(requestedOwnerKey) ~= 'string' or requestedOwnerKey ~= ownerKey or not sameClientIdentity(sourceId, identity, ownerKey) then
        notify(sourceId, 'error', 'identity_unavailable')
        declineRequest(sourceId, 'restore', ownerKey)
        return
    end

    local restoreVersion = nextEquipVersion(sourceId)
    local token = newToken('restore', sourceId)
    local request = nil
    local okOperation, outcome, selectedGrant = withIdentityLock(identity, function()
        if equipVersions[sourceId] ~= restoreVersion then
            return 'cancelled'
        end
        if not sameClientIdentity(sourceId, identity, ownerKey) then
            return 'identity_changed'
        end
        if not resolveSelectionRepair(identity) then
            return 'db_error'
        end

        local okRead, currentGrant = execute(function()
            return MySQL.scalar.await([[
                SELECT selected_grant_id
                FROM jrmy_peds_profiles
                WHERE owner_type = ? AND owner_identifier = ?
                LIMIT 1
            ]], { identity.type, identity.identifier })
        end)
        if not okRead then
            return 'db_error'
        end
        if equipVersions[sourceId] ~= restoreVersion or not sameClientIdentity(sourceId, identity, ownerKey) then
            return 'identity_changed'
        end

        currentGrant = tonumber(currentGrant)
        if currentGrant and currentGrant ~= expectedGrantId then
            return 'selection_changed', currentGrant
        end

        request = {
            token = token,
            identity = identity,
            ownerKey = ownerKey,
            grantId = currentGrant,
            silent = silent == true,
            forced = restoreActive == true,
            version = restoreVersion,
        }
        pendingRestore[sourceId] = request
        resolvedEquips[sourceId] = nil
        resolvedRestores[sourceId] = nil
        return 'success'
    end)

    if not okOperation or outcome == 'db_error' then
        notify(sourceId, 'error', 'db_error')
        declineRequest(sourceId, 'restore', ownerKey)
        return
    end
    if outcome == 'selection_changed' then
        notify(sourceId, 'error', 'assignment_missing')
        declineRequest(sourceId, 'restore', ownerKey, true, selectedGrant)
        if sameClientIdentity(sourceId, identity, ownerKey) then
            syncPlayer(sourceId, false)
        end
        return
    end
    if outcome ~= 'success' or not request or pendingRestore[sourceId] ~= request then
        declineRequest(sourceId, 'restore', ownerKey)
        return
    end
    if equipVersions[sourceId] ~= restoreVersion or not sameClientIdentity(sourceId, identity, ownerKey) then
        pendingRestore[sourceId] = nil
        declineRequest(sourceId, 'restore', ownerKey)
        return
    end

    TriggerClientEvent('jrmy_peds:cl:restorePed', sourceId, token, request.silent, request.forced, ownerKey)
    local timeout = math.max(15000, Config.ModelLoadTimeout * 2 + 10000)
    SetTimeout(timeout, function()
        if pendingRestore[sourceId] ~= request then
            return
        end
        if request.physicalRestored then
            scheduleRestoreWatchdog(sourceId, request, 1000)
            return
        end
        if request.processing then
            return
        end
        pendingRestore[sourceId] = nil
        nextEquipVersion(sourceId)
        local resolution = rememberRestoreResolution(sourceId, request, 'rejected', 'timeout')
        sendRestoreResolution(sourceId, resolution)
        declineRequest(sourceId, 'restore', request.ownerKey)
        if not request.silent and GetPlayerName(sourceId) then
            notify(sourceId, 'error', 'restore_failed')
        end
    end)
end)

RegisterNetEvent('jrmy_peds:sv:restoreResult', function(token, success)
    local sourceId = source
    if type(token) ~= 'string' or #token > 96 then
        return
    end

    local request = pendingRestore[sourceId]
    if not request or request.token ~= token then
        local resolution = resolvedRestores[sourceId]
        if resolution and resolution.token == token then
            sendRestoreResolution(sourceId, resolution)
            if resolution.status == 'confirmed'
                and resolution.replaySynced ~= true
                and sameClientIdentity(sourceId, resolution.identity, resolution.ownerKey)
            then
                resolution.replaySynced = true
                syncPlayer(sourceId, false)
            end
        end
        return
    end
    if not sameClientIdentity(sourceId, request.identity, request.ownerKey) or equipVersions[sourceId] ~= request.version then
        pendingRestore[sourceId] = nil
        local resolution = rememberRestoreResolution(sourceId, request, 'rejected', 'identity_changed')
        sendRestoreResolution(sourceId, resolution)
        return
    end
    if request.processing then
        return
    end

    if success ~= true then
        pendingRestore[sourceId] = nil
        nextEquipVersion(sourceId)
        local resolution = rememberRestoreResolution(sourceId, request, 'rejected', 'client_failed')
        sendRestoreResolution(sourceId, resolution)
        return
    end

    request.processing = true
    request.physicalRestored = true

    local okOperation, outcome, selectedGrant = withIdentityLock(request.identity, function()
        if pendingRestore[sourceId] ~= request or equipVersions[sourceId] ~= request.version then
            return 'cancelled'
        end
        if not sameClientIdentity(sourceId, request.identity, request.ownerKey) then
            return 'identity_changed'
        end
        if not resolveSelectionRepair(request.identity, true) then
            return 'repair_pending', request.grantId
        end

        local okRead, currentGrant = execute(function()
            return MySQL.scalar.await([[
                SELECT selected_grant_id
                FROM jrmy_peds_profiles
                WHERE owner_type = ? AND owner_identifier = ?
                LIMIT 1
            ]], { request.identity.type, request.identity.identifier })
        end)
        if not okRead then
            return 'db_error'
        end
        if pendingRestore[sourceId] ~= request or equipVersions[sourceId] ~= request.version then
            return 'cancelled'
        end

        currentGrant = tonumber(currentGrant)
        if not currentGrant then
            return 'success', request.grantId
        end
        if not sameClientIdentity(sourceId, request.identity, request.ownerKey) then
            return 'identity_changed', currentGrant
        end
        if currentGrant and currentGrant ~= request.grantId then
            return 'selection_changed', currentGrant
        end
        if currentGrant then
            local selectionVersion = nextIdentityVersion(request.identity)
            if not compensateSelection(request.identity, nil, currentGrant, selectionVersion) then
                return 'repair_pending', currentGrant
            end
        end
        return 'success', currentGrant or request.grantId
    end)

    if not okOperation then
        outcome = 'db_error'
    end
    if equipVersions[sourceId] ~= request.version then
        if pendingRestore[sourceId] == request then
            pendingRestore[sourceId] = nil
        end
        return
    end
    if outcome == 'repair_pending' then
        request.processing = false
        scheduleRestoreWatchdog(sourceId, request, 5000)
        return
    end
    if not sameClientIdentity(sourceId, request.identity, request.ownerKey) then
        if pendingRestore[sourceId] == request then
            pendingRestore[sourceId] = nil
        end
        local status = outcome == 'success' and 'confirmed' or 'rejected'
        local reason = outcome == 'success' and nil or outcome or 'identity_changed'
        local resolution = rememberRestoreResolution(sourceId, request, status, reason, selectedGrant)
        sendRestoreResolution(sourceId, resolution)
        if outcome == 'success' and selectedGrant then
            audit('restore', request.identity, request.identity, tonumber(selectedGrant), nil)
        end
        return
    end
    if pendingRestore[sourceId] == request then
        pendingRestore[sourceId] = nil
    end

    if outcome == 'success' then
        local resolution = rememberRestoreResolution(sourceId, request, 'confirmed')
        sendRestoreResolution(sourceId, resolution)
        if selectedGrant then
            audit('restore', request.identity, request.identity, tonumber(selectedGrant), nil)
        end
        if sameClientIdentity(sourceId, request.identity, request.ownerKey) then
            syncPlayer(sourceId, false)
        end
        return
    end

    local resolution = rememberRestoreResolution(sourceId, request, 'rejected', outcome, selectedGrant)
    sendRestoreResolution(sourceId, resolution)
    if outcome == 'selection_changed' then
        notify(sourceId, 'error', 'assignment_missing')
        if sameClientIdentity(sourceId, request.identity, request.ownerKey) then
            syncPlayer(sourceId, false)
        end
    elseif outcome == 'db_error' then
        notify(sourceId, 'error', 'db_error')
    end
end)

RegisterNetEvent('jrmy_peds:sv:validateRevocation', function(requestId, grantId, ownerKey)
    local sourceId = source
    requestId = tonumber(requestId)
    grantId = tonumber(grantId)
    if not requestId
        or requestId < 1
        or requestId > 2147483647
        or requestId % 1 ~= 0
        or not grantId
        or grantId < 1
        or grantId > 2147483647
        or grantId % 1 ~= 0
        or type(ownerKey) ~= 'string'
        or #ownerKey > 40
        or limited(sourceId, 'revocationValidation', 1200)
    then
        return
    end

    local identity = identityOf(sourceId)
    if not identity or clientIdentityKey(sourceId, identity) ~= ownerKey or not sameClientIdentity(sourceId, identity, ownerKey) then
        return
    end
    local okRead, state = execute(function()
        return MySQL.single.await([[
            SELECT
                EXISTS(
                    SELECT 1
                    FROM jrmy_peds_grants g
                    WHERE g.id = ?
                        AND g.owner_type = ?
                        AND g.owner_identifier = ?
                        AND g.revoked_at IS NULL
                ) AS active,
                (
                    SELECT p.selected_grant_id
                    FROM jrmy_peds_profiles p
                    WHERE p.owner_type = ? AND p.owner_identifier = ?
                    LIMIT 1
                ) AS selected_grant_id
        ]], {
            grantId,
            identity.type,
            identity.identifier,
            identity.type,
            identity.identifier,
        })
    end)
    if not okRead or not state or not sameClientIdentity(sourceId, identity, ownerKey) then
        return
    end

    local grantActive = state.active == true or tonumber(state.active) == 1
    TriggerClientEvent(
        'jrmy_peds:cl:revocationValidated',
        sourceId,
        requestId,
        grantId,
        ownerKey,
        not grantActive,
        tonumber(state.selected_grant_id)
    )
end)

RegisterNetEvent('jrmy_peds:sv:stateLost', function(ownerKey, lostGrantId)
    local sourceId = source
    lostGrantId = tonumber(lostGrantId)
    if limited(sourceId, 'stateLost', 1000) or not databaseReady then
        return
    end
    if type(ownerKey) ~= 'string' or not lostGrantId then
        return
    end

    local identity = identityOf(sourceId)
    if not identity or clientIdentityKey(sourceId, identity) ~= ownerKey or not sameClientIdentity(sourceId, identity, ownerKey) then
        return
    end
    clearStalePending(sourceId)
    if pendingEquip[sourceId] or pendingRestore[sourceId] then
        return
    end

    local stateVersion = nextEquipVersion(sourceId)
    local okOperation, cleared = withIdentityLock(identity, function()
        if equipVersions[sourceId] ~= stateVersion then
            return false
        end
        if not sameClientIdentity(sourceId, identity, ownerKey) then
            return false
        end
        if not resolveSelectionRepair(identity, true) then
            return false
        end

        return compensateSelection(identity, nil, lostGrantId, currentIdentityVersion(identity))
    end)
    if okOperation and cleared and sameClientIdentity(sourceId, identity, ownerKey) then
        syncPlayer(sourceId, false)
    end
end)

RegisterNetEvent('jrmy_peds:sv:autoApply', function(requestId)
    local sourceId = source
    requestId = tonumber(requestId)
    if not requestId or requestId < 1 or requestId % 1 ~= 0 then
        return
    end

    local function reply(status, ownerKey, data)
        TriggerClientEvent('jrmy_peds:cl:autoApplyResult', sourceId, requestId, status, ownerKey, data)
    end

    clearStalePending(sourceId)
    if limited(sourceId, 'autoApply', 8000) then
        reply('retry')
        return
    end
    if not databaseReady or pendingEquip[sourceId] or pendingRestore[sourceId] then
        reply('retry')
        return
    end
    local requestVersion = equipVersions[sourceId] or 0
    local identity = identityOf(sourceId)
    if not identity then
        reply('retry')
        return
    end
    local ownerKey = clientIdentityKey(sourceId, identity)
    if not ownerKey then
        reply('retry')
        return
    end

    local okOperation, outcome, grant = withIdentityLock(identity, function()
        if equipVersions[sourceId] ~= requestVersion or not sameClientIdentity(sourceId, identity, ownerKey) then
            return 'identity_changed'
        end
        if not resolveSelectionRepair(identity) then
            return 'db_error'
        end

        local okRead, row = execute(function()
            return MySQL.single.await([[
                SELECT g.id, g.model
                FROM jrmy_peds_profiles p
                INNER JOIN jrmy_peds_grants g
                    ON g.id = p.selected_grant_id
                    AND g.owner_type = p.owner_type
                    AND g.owner_identifier = p.owner_identifier
                    AND g.revoked_at IS NULL
                WHERE p.owner_type = ? AND p.owner_identifier = ?
                LIMIT 1
            ]], { identity.type, identity.identifier })
        end)
        return okRead and 'success' or 'db_error', row
    end)

    if not okOperation or outcome ~= 'success' then
        reply('retry')
        return
    end
    if not grant then
        if sameClientIdentity(sourceId, identity, ownerKey) and equipVersions[sourceId] == requestVersion then
            reply('none', ownerKey)
        else
            reply('retry')
        end
        return
    end
    if not sameClientIdentity(sourceId, identity, ownerKey) or equipVersions[sourceId] ~= requestVersion then
        reply('retry')
        return
    end
    if not Config.AutoApplyOnJoin then
        reply('stopped', ownerKey, {
            id = tonumber(grant.id),
            model = grant.model,
        })
        return
    end

    reply(startEquip(sourceId, tonumber(grant.id), true) and 'started' or 'retry')
end)

AddEventHandler('playerDropped', function()
    local sourceId = source
    limits[sourceId] = nil
    pendingEquip[sourceId] = nil
    resolvedEquips[sourceId] = nil
    pendingRestore[sourceId] = nil
    resolvedRestores[sourceId] = nil
    adminTargetSessions[sourceId] = nil
    nextEquipVersion(sourceId)

    for token, validation in pairs(pendingValidations) do
        if validation.adminSource == sourceId or validation.targetSource == sourceId then
            pendingValidations[token] = nil
        end
    end
end)

CreateThread(function()
    while true do
        Wait(10000)
        if databaseReady then
            for key, repair in pairs(selectionRepairs) do
                local ok, repaired = withIdentityLock(repair.identity, function()
                    return resolveSelectionRepair(repair.identity)
                end)
                if ok and repaired and selectionRepairs[key] == repair then
                    selectionRepairs[key] = nil
                end
            end
        end
    end
end)

MySQL.ready(function()
    local schema = {
        [[
            CREATE TABLE IF NOT EXISTS `jrmy_peds_grants` (
                `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                `owner_type` VARCHAR(16) COLLATE utf8mb4_bin NOT NULL,
                `owner_identifier` VARCHAR(96) COLLATE utf8mb4_bin NOT NULL,
                `owner_name` VARCHAR(80) NOT NULL,
                `model` VARCHAR(64) COLLATE utf8mb4_bin NOT NULL,
                `label` VARCHAR(80) NOT NULL,
                `kind` VARCHAR(16) NOT NULL DEFAULT 'custom',
                `image` VARCHAR(512) DEFAULT NULL,
                `notes` VARCHAR(220) DEFAULT NULL,
                `granted_by_type` VARCHAR(16) COLLATE utf8mb4_bin NOT NULL,
                `granted_by_identifier` VARCHAR(96) COLLATE utf8mb4_bin NOT NULL,
                `granted_by_name` VARCHAR(80) NOT NULL,
                `granted_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
                `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                `revoked_at` TIMESTAMP NULL DEFAULT NULL,
                `revoked_by_identifier` VARCHAR(96) COLLATE utf8mb4_bin DEFAULT NULL,
                `revoked_by_name` VARCHAR(80) DEFAULT NULL,
                PRIMARY KEY (`id`),
                UNIQUE KEY `owner_model` (`owner_type`, `owner_identifier`, `model`),
                KEY `owner_active` (`owner_type`, `owner_identifier`, `revoked_at`),
                KEY `model_active` (`model`, `revoked_at`)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        ]],
        [[
            CREATE TABLE IF NOT EXISTS `jrmy_peds_profiles` (
                `owner_type` VARCHAR(16) COLLATE utf8mb4_bin NOT NULL,
                `owner_identifier` VARCHAR(96) COLLATE utf8mb4_bin NOT NULL,
                `selected_grant_id` BIGINT UNSIGNED DEFAULT NULL,
                `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                PRIMARY KEY (`owner_type`, `owner_identifier`),
                KEY `selected_grant` (`selected_grant_id`)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        ]],
        [[
            CREATE TABLE IF NOT EXISTS `jrmy_peds_audit` (
                `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                `action` VARCHAR(24) NOT NULL,
                `actor_type` VARCHAR(16) COLLATE utf8mb4_bin NOT NULL,
                `actor_identifier` VARCHAR(96) COLLATE utf8mb4_bin NOT NULL,
                `actor_name` VARCHAR(80) NOT NULL,
                `target_type` VARCHAR(16) COLLATE utf8mb4_bin NOT NULL,
                `target_identifier` VARCHAR(96) COLLATE utf8mb4_bin NOT NULL,
                `target_name` VARCHAR(80) NOT NULL,
                `grant_id` BIGINT UNSIGNED DEFAULT NULL,
                `model` VARCHAR(64) COLLATE utf8mb4_bin DEFAULT NULL,
                `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
                PRIMARY KEY (`id`),
                KEY `target_history` (`target_type`, `target_identifier`, `created_at`),
                KEY `actor_history` (`actor_type`, `actor_identifier`, `created_at`)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        ]],
    }

    for _, statement in ipairs(schema) do
        local ok = execute(function()
            MySQL.query.await(statement)
        end)
        if not ok then
            return
        end
    end

    databaseReady = true
    debugLog('database ready')
end)
