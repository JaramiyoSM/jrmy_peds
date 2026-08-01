local panelOpen = false
local panelMode = nil
local panelPayload = nil
local panelFocusOwned = false
local pedState = 'base'
local baseAppearance = nil
local activeGrantId = nil
local preferredGrantId = nil
local activeModel = nil
local pendingApplied = nil
local pendingRestoreRequest = nil
local deferredRestoreRollback = nil
local autoGeneration = 0
local deferredRestore = nil
local applyGeneration = 0
local activeOwnerKey = nil
local appearanceKvp = 'jrmy_peds:base-appearance'
local restoringMode = nil
local deferredRollback = nil
local autoRetryCount = 0
local deferredAutoApply = nil
local scheduleAutoApply = nil
local autoRequestSequence = 0
local pendingAutoRequest = nil
local characterUnavailable = false
local characterLoaded = false
local deferredRevocations = {}
local revocationSequence = 0
local fadeOwned = false
local fadeGeneration = 0
local fadeIn = nil
local applyGrantRevocation = nil
local sameClientOwner = nil
local adoptOwner = nil
local discardOwnerState = nil

local function frameworkNotify(kind, message)
    if Bridge.name == 'qbox' then
        local notifyType = kind == 'info' and 'inform' or kind
        local ok = pcall(function()
            exports.qbx_core:Notify(message, notifyType, 5000)
        end)
        if ok then
            return
        end
    end

    if Bridge.name == 'qb' and Bridge.core and Bridge.core.Functions and Bridge.core.Functions.Notify then
        local notifyType = kind == 'info' and 'primary' or kind
        Bridge.core.Functions.Notify(message, notifyType, 5000)
        return
    end

    if Bridge.name == 'esx' and Bridge.core and Bridge.core.ShowNotification then
        Bridge.core.ShowNotification(message)
        return
    end

    SetNotificationTextEntry('STRING')
    AddTextComponentSubstringPlayerName(message)
    DrawNotification(false, true)
end

local function notice(kind, key, args)
    local message = Bridge.T(key, table.unpack(args or {}))
    if panelOpen then
        SendNUIMessage({
            action = 'toast',
            kind = kind,
            message = message,
        })
        return
    end

    frameworkNotify(kind, message)
end

local function sendPanelOpen(payload)
    SendNUIMessage({
        action = 'open',
        payload = payload,
        options = {
            closeOnApply = Config.CloseOnApply,
        },
    })
end

local function acquirePanelFocus()
    panelFocusOwned = true
    SetNuiFocusKeepInput(false)
    SetNuiFocus(true, true)
end

local function releasePanelFocus()
    if not panelFocusOwned then
        return
    end
    panelFocusOwned = false
    SetNuiFocusKeepInput(false)
    SetNuiFocus(false, false)
end

local function closePanel(immediate)
    panelOpen = false
    panelMode = nil
    panelPayload = nil
    releasePanelFocus()
    SendNUIMessage({ action = immediate == true and 'reset' or 'close' })
end

local function openPanel(payload)
    if not sameClientOwner(payload.ownerKey) then
        return
    end
    adoptOwner(payload.ownerKey)
    if payload.mode == 'player' then
        preferredGrantId = nil
        for _, grant in ipairs(payload.grants or {}) do
            if grant.selected then
                preferredGrantId = tonumber(grant.id)
            end
            grant.selected = pedState == 'custom' and activeGrantId == tonumber(grant.id)
        end
    end
    panelOpen = true
    panelMode = payload.mode
    panelPayload = payload
    acquirePanelFocus()
    sendPanelOpen(payload)
end

local function isFreemodeModel(model)
    return model == GetHashKey('mp_m_freemode_01') or model == GetHashKey('mp_f_freemode_01')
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

local function currentCharacterIdentifier()
    if characterUnavailable then
        return nil
    end
    if not Bridge.name then
        Bridge.Resolve()
    end

    if Bridge.name == 'qbox' then
        local ok, playerData = pcall(function()
            return exports.qbx_core:GetPlayerData()
        end)
        if ok and playerData and playerData.citizenid then
            return tostring(playerData.citizenid)
        end
    elseif Bridge.name == 'qb' and Bridge.core and Bridge.core.Functions then
        local playerData = Bridge.core.Functions.GetPlayerData()
        if playerData and playerData.citizenid then
            return tostring(playerData.citizenid)
        end
    elseif Bridge.name == 'esx' and Bridge.core and Bridge.core.GetPlayerData then
        local playerData = Bridge.core.GetPlayerData()
        if playerData and playerData.identifier then
            return tostring(playerData.identifier)
        end
    end

    return nil
end

local function characterReady()
    if characterUnavailable then
        return false
    end
    if not Bridge.name then
        Bridge.Resolve()
    end

    if Bridge.name == 'qbox' or Bridge.name == 'qb' then
        local ok, loggedIn = pcall(function()
            return LocalPlayer.state.isLoggedIn
        end)
        if ok and loggedIn ~= nil then
            return loggedIn == true
        end
    elseif Bridge.name == 'esx' and Bridge.core and Bridge.core.IsPlayerLoaded then
        local ok, loaded = pcall(function()
            return Bridge.core.IsPlayerLoaded()
        end)
        if ok then
            return loaded == true
        end
    end

    return characterLoaded and currentCharacterIdentifier() ~= nil
end

local function clientOwnerStatus(ownerKey)
    if type(ownerKey) ~= 'string' or #ownerKey > 40 then
        return 'invalid'
    end

    local characterHash = ownerKey:match('^%x+:(%x+)$')
    if not characterHash then
        return 'invalid'
    end
    if characterUnavailable then
        return 'blocked'
    end

    local characterIdentifier = currentCharacterIdentifier()
    if not characterIdentifier then
        return 'unavailable'
    end

    return stableHash(characterIdentifier) == characterHash and 'match' or 'mismatch'
end

sameClientOwner = function(ownerKey)
    return clientOwnerStatus(ownerKey) == 'match'
end

local function nativeHeadBlend(ped)
    local ok, shapeFirst, shapeSecond, shapeThird, skinFirst, skinSecond, skinThird, shapeMix, skinMix, thirdMix = pcall(function()
        return Citizen.InvokeNative(
            0x2746BD9D88C5C5D0,
            ped,
            Citizen.PointerValueIntInitialized(0),
            Citizen.PointerValueIntInitialized(0),
            Citizen.PointerValueIntInitialized(0),
            Citizen.PointerValueIntInitialized(0),
            Citizen.PointerValueIntInitialized(0),
            Citizen.PointerValueIntInitialized(0),
            Citizen.PointerValueFloatInitialized(0),
            Citizen.PointerValueFloatInitialized(0),
            Citizen.PointerValueFloatInitialized(0)
        )
    end)
    if not ok or shapeFirst == nil then
        return nil
    end

    return {
        shapeFirst = tonumber(shapeFirst) or 0,
        shapeSecond = tonumber(shapeSecond) or 0,
        shapeThird = tonumber(shapeThird) or 0,
        skinFirst = tonumber(skinFirst) or 0,
        skinSecond = tonumber(skinSecond) or 0,
        skinThird = tonumber(skinThird) or 0,
        shapeMix = tonumber(shapeMix) or 0.0,
        skinMix = tonumber(skinMix) or 0.0,
        thirdMix = tonumber(thirdMix) or 0.0,
    }
end

local function nativePedDetails(ped)
    if not isFreemodeModel(GetEntityModel(ped)) then
        return nil
    end

    local faceFeatures = {}
    for feature = 0, 19 do
        faceFeatures[#faceFeatures + 1] = GetPedFaceFeature(ped, feature)
    end

    local headOverlays = {}
    for overlay = 0, 12 do
        local ok, success, value, colorType, firstColor, secondColor, opacity = pcall(function()
            return GetPedHeadOverlayData(ped, overlay)
        end)
        if ok and success then
            headOverlays[#headOverlays + 1] = {
                id = overlay,
                value = tonumber(value) or 255,
                colorType = tonumber(colorType) or 0,
                firstColor = tonumber(firstColor) or 0,
                secondColor = tonumber(secondColor) or 0,
                opacity = tonumber(opacity) or 0.0,
            }
        end
    end

    local decorations = nil
    local okDecorations, appliedDecorations = pcall(function()
        return GetPedDecorations(ped)
    end)
    if okDecorations and type(appliedDecorations) == 'table' then
        decorations = {}
        for _, decoration in ipairs(appliedDecorations) do
            if type(decoration) == 'table' then
                local collection = tonumber(decoration[1] or decoration.collectionHash or decoration.collection)
                local overlay = tonumber(decoration[2] or decoration.overlayHash or decoration.overlay)
                if collection and overlay then
                    decorations[#decorations + 1] = {
                        collection = collection,
                        overlay = overlay,
                    }
                end
            end
        end
    end

    local headBlend = nativeHeadBlend(ped)

    return {
        headBlend = headBlend,
        faceFeatures = faceFeatures,
        headOverlays = headOverlays,
        eyeColor = GetPedEyeColor(ped),
        decorations = decorations,
        complete = headBlend ~= nil and #headOverlays == 13 and decorations ~= nil,
    }
end

local function nativeSnapshot()
    local ped = PlayerPedId()
    local model = GetEntityModel(ped)
    local components = {}
    local props = {}
    local details = nativePedDetails(ped)

    for component = 0, 11 do
        components[#components + 1] = {
            id = component,
            drawable = GetPedDrawableVariation(ped, component),
            texture = GetPedTextureVariation(ped, component),
            palette = GetPedPaletteVariation(ped, component),
        }
    end

    for prop = 0, 7 do
        props[#props + 1] = {
            id = prop,
            drawable = GetPedPropIndex(ped, prop),
            texture = GetPedPropTextureIndex(ped, prop),
        }
    end

    return {
        model = model,
        components = components,
        props = props,
        hair = GetPedHairColor(ped),
        highlight = GetPedHairHighlightColor(ped),
        headBlend = details and details.headBlend or nil,
        faceFeatures = details and details.faceFeatures or nil,
        headOverlays = details and details.headOverlays or nil,
        eyeColor = details and details.eyeColor or nil,
        decorations = details and details.decorations or nil,
        nativeComplete = details and details.complete or not isFreemodeModel(model),
        health = GetEntityHealth(ped),
        maxHealth = GetEntityMaxHealth(ped),
        armour = GetPedArmour(ped),
    }
end

local function holdSnapshotModel(snapshot)
    if snapshot and snapshot.model and not snapshot.heldModel then
        RequestModel(snapshot.model)
        snapshot.heldModel = true
    end
end

local function releaseSnapshotModel(snapshot)
    if snapshot and snapshot.model and snapshot.heldModel then
        SetModelAsNoLongerNeeded(snapshot.model)
        snapshot.heldModel = false
    end
end

local function appearanceStorageKey(ownerKey)
    if type(ownerKey) ~= 'string' or #ownerKey > 40 or not ownerKey:match('^[%x]+:[%x]+$') then
        return nil
    end

    return appearanceKvp .. ':' .. ownerKey
end

local function persistAppearance(snapshot, ownerKey, assignedModel, restorePending)
    local storageKey = appearanceStorageKey(ownerKey)
    if not snapshot or not storageKey then
        return
    end

    if type(assignedModel) ~= 'string' or #assignedModel > 64 or not assignedModel:match('^[%w_%-]+$') then
        assignedModel = nil
    end

    snapshot.restorePending = restorePending == true

    local payload = {
        owner = ownerKey,
        snapshot = {
            model = snapshot.model,
            components = snapshot.components,
            props = snapshot.props,
            hair = snapshot.hair,
            highlight = snapshot.highlight,
            health = snapshot.health,
            maxHealth = snapshot.maxHealth,
            armour = snapshot.armour,
            headBlend = snapshot.headBlend,
            faceFeatures = snapshot.faceFeatures,
            headOverlays = snapshot.headOverlays,
            eyeColor = snapshot.eyeColor,
            decorations = snapshot.decorations,
            nativeComplete = snapshot.nativeComplete,
            adapter = snapshot.adapter,
            external = snapshot.external,
            activeModel = assignedModel,
            restorePending = snapshot.restorePending,
        },
    }
    local ok, encoded = pcall(json.encode, payload)
    if not ok then
        payload.snapshot.adapter = 'native'
        payload.snapshot.external = nil
        ok, encoded = pcall(json.encode, payload)
    end
    if ok and type(encoded) == 'string' then
        SetResourceKvp(storageKey, encoded)
    end
end

local function persistedAppearance(ownerKey)
    local storageKey = appearanceStorageKey(ownerKey)
    if not storageKey then
        return nil
    end

    local encoded = GetResourceKvpString(storageKey)
    if not encoded or encoded == '' then
        return nil
    end

    local ok, payload = pcall(json.decode, encoded)
    if not ok or type(payload) ~= 'table' or payload.owner ~= ownerKey or type(payload.snapshot) ~= 'table' then
        return nil
    end

    local snapshot = payload.snapshot
    snapshot.model = tonumber(snapshot.model)
    if not snapshot.model or type(snapshot.components) ~= 'table' or type(snapshot.props) ~= 'table' then
        return nil
    end

    snapshot.adapter = type(snapshot.adapter) == 'string' and snapshot.adapter or 'native'
    if type(snapshot.external) ~= 'table' then
        snapshot.external = nil
    end
    if type(snapshot.activeModel) ~= 'string' or #snapshot.activeModel > 64 or not snapshot.activeModel:match('^[%w_%-]+$') then
        snapshot.activeModel = nil
    end
    snapshot.restorePending = snapshot.restorePending == true
    snapshot.persisted = true
    holdSnapshotModel(snapshot)
    return snapshot
end

local function clearPersistedAppearance(ownerKey)
    local storageKey = appearanceStorageKey(ownerKey)
    if storageKey then
        DeleteResourceKvp(storageKey)
    end
end

discardOwnerState = function()
    applyGeneration = applyGeneration + 1
    autoGeneration = autoGeneration + 1
    if pendingApplied and pendingApplied.token then
        TriggerServerEvent('jrmy_peds:sv:cancelEquip', pendingApplied.token)
    end
    if pendingRestoreRequest and pendingRestoreRequest.token then
        TriggerServerEvent('jrmy_peds:sv:restoreResult', pendingRestoreRequest.token, false)
    end
    releaseSnapshotModel(baseAppearance)
    releaseSnapshotModel(pendingApplied and pendingApplied.previousAppearance)
    releaseSnapshotModel(deferredRollback and deferredRollback.previousAppearance)
    releaseSnapshotModel(pendingRestoreRequest and pendingRestoreRequest.previousAppearance)
    releaseSnapshotModel(deferredRestoreRollback and deferredRestoreRollback.previousAppearance)
    baseAppearance = nil
    activeGrantId = nil
    preferredGrantId = nil
    activeModel = nil
    pendingApplied = nil
    pendingRestoreRequest = nil
    deferredRestoreRollback = nil
    deferredRestore = nil
    deferredRollback = nil
    deferredAutoApply = nil
    pendingAutoRequest = nil
    deferredRevocations = {}
    autoRetryCount = 0
    restoringMode = nil
    activeOwnerKey = nil
    pedState = 'base'
    closePanel()
    fadeIn(0)
    SendNUIMessage({ action = 'stateLost' })
end

adoptOwner = function(ownerKey)
    if type(ownerKey) ~= 'string' or #ownerKey > 40 or not ownerKey:match('^[%x]+:[%x]+$') then
        return false
    end

    local hasOwnedState = baseAppearance ~= nil
        or activeGrantId ~= nil
        or activeModel ~= nil
        or pendingApplied ~= nil
        or pendingRestoreRequest ~= nil
        or deferredRestoreRollback ~= nil
        or deferredRestore ~= nil
        or deferredRollback ~= nil
    if activeOwnerKey ~= ownerKey and (activeOwnerKey ~= nil or hasOwnedState) then
        discardOwnerState()
    end

    activeOwnerKey = ownerKey
    return true
end

local function clearPersistedForOwner(ownerKey)
    local storageKey = appearanceStorageKey(ownerKey)
    if not storageKey then
        return
    end

    local encoded = GetResourceKvpString(storageKey)
    if not encoded or encoded == '' then
        return
    end

    local ok, payload = pcall(json.decode, encoded)
    if ok and type(payload) == 'table' and payload.owner == ownerKey then
        clearPersistedAppearance(ownerKey)
    end
end

local function appearanceAdapter()
    if Config.Appearance ~= 'auto' then
        return Config.Appearance
    end

    local resources = {
        'illenium-appearance',
        'fivem-appearance',
        'qb-clothing',
        'esx_skin',
    }

    for _, resource in ipairs(resources) do
        if GetResourceState(resource) == 'started' then
            return resource
        end
    end

    return 'native'
end

local function captureAppearance()
    local snapshot = nativeSnapshot()
    local adapter = appearanceAdapter()
    snapshot.adapter = adapter

    if adapter == 'illenium-appearance' or adapter == 'fivem-appearance' then
        local ok, appearance = pcall(function()
            return exports[adapter]:getPedAppearance(PlayerPedId())
        end)
        if ok and type(appearance) == 'table' then
            snapshot.external = appearance
        end
    elseif adapter == 'esx_skin' and GetResourceState('skinchanger') == 'started' then
        local ok, skin = pcall(function()
            return exports.skinchanger:GetSkin()
        end)
        if ok and type(skin) == 'table' then
            snapshot.external = skin
        end
    end

    holdSnapshotModel(snapshot)
    return snapshot
end

local function requestPedModel(model)
    if type(model) ~= 'string' or model == '' then
        return false, 'model_invalid'
    end

    local hash = GetHashKey(model)
    if not IsModelInCdimage(hash) or not IsModelValid(hash) or not IsModelAPed(hash) then
        return false, 'model_unavailable'
    end

    RequestModel(hash)
    local deadline = GetGameTimer() + Config.ModelLoadTimeout
    while not HasModelLoaded(hash) and GetGameTimer() < deadline do
        Wait(0)
    end

    if not HasModelLoaded(hash) then
        return false, 'model_timeout'
    end

    return true, hash
end

local function fadeOut()
    if fadeOwned then
        return true
    end
    if not IsScreenFadedIn() then
        return false
    end

    fadeOwned = true
    fadeGeneration = fadeGeneration + 1
    local generation = fadeGeneration
    DoScreenFadeOut(180)
    local deadline = GetGameTimer() + 800
    while not IsScreenFadedOut() and GetGameTimer() < deadline do
        Wait(0)
    end
    SetTimeout(5000, function()
        if fadeOwned and fadeGeneration == generation then
            fadeIn(0)
        end
    end)
    return true
end

fadeIn = function(duration)
    if not fadeOwned then
        return
    end
    fadeOwned = false
    fadeGeneration = fadeGeneration + 1
    if not IsScreenFadedIn() then
        DoScreenFadeIn(tonumber(duration) or 260)
    end
end

local function applyNativeDetails(ped, snapshot)
    if not isFreemodeModel(GetEntityModel(ped)) then
        return
    end

    local headBlend = snapshot.headBlend
    if type(headBlend) == 'table' then
        SetPedHeadBlendData(
            ped,
            tonumber(headBlend.shapeFirst) or 0,
            tonumber(headBlend.shapeSecond) or 0,
            tonumber(headBlend.shapeThird) or 0,
            tonumber(headBlend.skinFirst) or 0,
            tonumber(headBlend.skinSecond) or 0,
            tonumber(headBlend.skinThird) or 0,
            tonumber(headBlend.shapeMix) or 0.0,
            tonumber(headBlend.skinMix) or 0.0,
            tonumber(headBlend.thirdMix) or 0.0,
            false
        )
    end

    for index, value in ipairs(snapshot.faceFeatures or {}) do
        SetPedFaceFeature(ped, index - 1, tonumber(value) or 0.0)
    end

    for _, overlay in ipairs(snapshot.headOverlays or {}) do
        local id = tonumber(overlay.id)
        if id and id >= 0 and id <= 12 then
            SetPedHeadOverlay(ped, id, tonumber(overlay.value) or 255, tonumber(overlay.opacity) or 0.0)
            SetPedHeadOverlayColor(
                ped,
                id,
                tonumber(overlay.colorType) or 0,
                tonumber(overlay.firstColor) or 0,
                tonumber(overlay.secondColor) or 0
            )
        end
    end

    if snapshot.eyeColor ~= nil then
        SetPedEyeColor(ped, tonumber(snapshot.eyeColor) or 0)
    end

    if type(snapshot.decorations) == 'table' then
        ClearPedDecorations(ped)
        for _, decoration in ipairs(snapshot.decorations) do
            local collection = tonumber(decoration.collection)
            local overlay = tonumber(decoration.overlay)
            if collection and overlay then
                AddPedDecorationFromHashes(ped, collection, overlay)
            end
        end
    end
end

local function applyNativeStyle(ped, snapshot)
    for _, component in ipairs(snapshot.components or {}) do
        SetPedComponentVariation(ped, component.id, component.drawable, component.texture, component.palette or 0)
    end

    for _, prop in ipairs(snapshot.props or {}) do
        if prop.drawable and prop.drawable >= 0 then
            SetPedPropIndex(ped, prop.id, prop.drawable, prop.texture or 0, true)
        else
            ClearPedProp(ped, prop.id)
        end
    end

    applyNativeDetails(ped, snapshot)
    SetPedHairColor(ped, snapshot.hair or 0, snapshot.highlight or 0)
end

local function applyNativeSnapshot(snapshot, cancelled)
    if not snapshot or not snapshot.model then
        return false, false
    end
    if isFreemodeModel(snapshot.model) and snapshot.nativeComplete ~= true then
        return false, false
    end

    local hash = snapshot.model
    if not IsModelValid(hash) then
        return false, false
    end

    RequestModel(hash)
    local deadline = GetGameTimer() + Config.ModelLoadTimeout
    while not HasModelLoaded(hash) and GetGameTimer() < deadline do
        if cancelled and cancelled() then
            return false, false
        end
        Wait(0)
    end

    if not HasModelLoaded(hash) or (cancelled and cancelled()) then
        return false, false
    end

    local mutated = false
    local restored = pcall(function()
        SetPlayerModel(PlayerId(), hash)
        mutated = true
        local ped = PlayerPedId()
        applyNativeStyle(ped, snapshot)
        SetEntityMaxHealth(ped, snapshot.maxHealth or 200)
        SetEntityHealth(ped, math.min(snapshot.health or 200, GetEntityMaxHealth(ped)))
        SetPedArmour(ped, snapshot.armour or 0)
    end)
    SetModelAsNoLongerNeeded(hash)
    snapshot.heldModel = false
    return restored, mutated
end

local function applyLoadedNativeSnapshot(snapshot)
    if not snapshot or not snapshot.model or not HasModelLoaded(snapshot.model) then
        return false, false
    end
    if isFreemodeModel(snapshot.model) and snapshot.nativeComplete ~= true then
        return false, false
    end

    local mutated = false
    local restored = pcall(function()
        SetPlayerModel(PlayerId(), snapshot.model)
        mutated = true
        local ped = PlayerPedId()
        applyNativeStyle(ped, snapshot)
        SetEntityMaxHealth(ped, snapshot.maxHealth or 200)
        SetEntityHealth(ped, math.min(snapshot.health or 200, GetEntityMaxHealth(ped)))
        SetPedArmour(ped, snapshot.armour or 0)
    end)
    SetModelAsNoLongerNeeded(snapshot.model)
    snapshot.heldModel = false
    return restored, mutated
end

local function applyStoredAppearance(snapshot, cancelled)
    if cancelled and cancelled() then
        return false, false
    end

    local appearanceReady = (snapshot.adapter == 'illenium-appearance' or snapshot.adapter == 'fivem-appearance')
        and type(snapshot.external) == 'table'
        and GetResourceState(snapshot.adapter) == 'started'
    local esxReady = snapshot.adapter == 'esx_skin'
        and type(snapshot.external) == 'table'
        and GetResourceState('skinchanger') == 'started'
    if not appearanceReady and not esxReady then
        return false, false
    end

    local model = tonumber(snapshot.model)
    if not model or not IsModelInCdimage(model) or not IsModelValid(model) then
        return false, false
    end

    RequestModel(model)
    local deadline = GetGameTimer() + Config.ModelLoadTimeout
    while not HasModelLoaded(model) and GetGameTimer() < deadline do
        if cancelled and cancelled() then
            SetModelAsNoLongerNeeded(model)
            snapshot.heldModel = false
            return false, false
        end
        Wait(0)
    end

    if not HasModelLoaded(model) or (cancelled and cancelled()) then
        SetModelAsNoLongerNeeded(model)
        snapshot.heldModel = false
        return false, false
    end

    SetPlayerModel(PlayerId(), model)
    local restored = false
    if appearanceReady then
        restored = pcall(function()
            exports[snapshot.adapter]:setPedAppearance(PlayerPedId(), snapshot.external)
        end)
    elseif esxReady then
        restored = pcall(function()
            exports.skinchanger:LoadSkin(snapshot.external)
        end)
        if not restored then
            TriggerEvent('skinchanger:loadSkin', snapshot.external)
            restored = true
        end
    end

    SetModelAsNoLongerNeeded(model)
    snapshot.heldModel = false
    return restored, true
end

local function reportRestoreRequest(token, success, reason)
    local request = pendingRestoreRequest
    if not request or request.token ~= token or request.resultReady then
        return
    end

    request.resultReady = true
    request.result = success == true
    request.reason = reason
    CreateThread(function()
        local delay = 1000
        while pendingRestoreRequest == request do
            local ownerStatus = clientOwnerStatus(request.ownerKey)
            if ownerStatus == 'mismatch' or ownerStatus == 'invalid' then
                discardOwnerState()
                return
            end
            TriggerServerEvent('jrmy_peds:sv:restoreResult', token, request.result)
            Wait(delay)
            delay = math.min(delay + 1000, 10000)
        end
    end)
end

local function restoreAppearance(silent, forced, ownerKey, restoreToken)
    local serverRestore = type(restoreToken) == 'string'
        and pendingRestoreRequest
        and pendingRestoreRequest.token == restoreToken
    if type(restoreToken) == 'string' and not serverRestore then
        return
    end
    if type(ownerKey) == 'string' and ownerKey ~= '' then
        local ownerStatus = clientOwnerStatus(ownerKey)
        if ownerStatus ~= 'match' then
            SendNUIMessage({ action = 'restoreResult', ok = false })
            if (ownerStatus == 'unavailable' or ownerStatus == 'invalid') and not silent then
                notice('error', 'identity_unavailable')
            end
            if serverRestore then
                reportRestoreRequest(restoreToken, false, 'identity_unavailable')
            elseif ownerStatus == 'unavailable' then
                deferredRestore = {
                    silent = silent == true,
                    forced = forced == true,
                    ownerKey = ownerKey,
                }
            elseif activeOwnerKey == ownerKey then
                discardOwnerState()
            end
            return
        end
        adoptOwner(ownerKey)
    end
    if pedState == 'restoring' then
        if serverRestore then
            SendNUIMessage({ action = 'restoreResult', ok = false })
            if not silent then
                notice('error', 'cooldown')
            end
            reportRestoreRequest(restoreToken, false, 'cooldown')
            return
        end
        if restoringMode == 'rollback' then
            applyGeneration = applyGeneration + 1
            if type(ownerKey) == 'string' and ownerKey ~= '' then
                activeOwnerKey = ownerKey
            end
            deferredRestore = {
                silent = silent == true,
                forced = forced == true,
                ownerKey = activeOwnerKey,
            }
        end
        return
    end

    applyGeneration = applyGeneration + 1
    local generation = applyGeneration
    if deferredRollback then
        releaseSnapshotModel(deferredRollback.previousAppearance)
        deferredRollback = nil
    end
    if type(ownerKey) == 'string' and ownerKey ~= '' then
        activeOwnerKey = ownerKey
    end

    local hasLocalState = baseAppearance ~= nil or activeGrantId ~= nil or activeModel ~= nil or pendingApplied ~= nil
    if not baseAppearance and activeOwnerKey then
        local persisted = persistedAppearance(activeOwnerKey)
        if persisted then
            local currentModel = GetEntityModel(PlayerPedId())
            local persistedCustom = persisted.activeModel and GetHashKey(persisted.activeModel) or nil
            local legacyCustom = not persisted.activeModel and currentModel ~= persisted.model
            if forced == true or hasLocalState or currentModel == persistedCustom or legacyCustom or persisted.restorePending then
                baseAppearance = persisted
                activeModel = activeModel or persisted.activeModel
                hasLocalState = true
            else
                releaseSnapshotModel(persisted)
                clearPersistedForOwner(activeOwnerKey)
                activeOwnerKey = nil
            end
        elseif not hasLocalState and forced ~= true then
            activeOwnerKey = nil
        end
    end

    if serverRestore then
        local request = pendingRestoreRequest
        request.grantId = request.grantId or preferredGrantId or activeGrantId
        request.model = request.model or activeModel
        local currentMatchesActive = activeModel and GetEntityModel(PlayerPedId()) == GetHashKey(activeModel)
        if not request.previousAppearance and (pedState == 'custom' or currentMatchesActive) then
            request.previousAppearance = nativeSnapshot()
            holdSnapshotModel(request.previousAppearance)
        end
    end

    local needsRestore = baseAppearance ~= nil or activeGrantId ~= nil or activeModel ~= nil or pendingApplied ~= nil or forced == true
    if not needsRestore then
        if serverRestore then
            pedState = 'restore_pending'
            reportRestoreRequest(restoreToken, true)
            return
        end
        pedState = 'base'
        activeGrantId = nil
        activeModel = nil
        releaseSnapshotModel(pendingApplied and pendingApplied.previousAppearance)
        pendingApplied = nil
        SendNUIMessage({ action = 'restoreResult', ok = true })
        if not silent then
            notice('success', 'ped_restored')
        end
        return
    end

    local currentPed = PlayerPedId()
    if Config.BlockWhenDead and (IsEntityDead(currentPed) or IsPedFatallyInjured(currentPed)) then
        if not serverRestore then
            deferredRestore = {
                silent = silent == true,
                forced = forced == true,
                ownerKey = activeOwnerKey,
            }
        end
        SendNUIMessage({ action = 'restoreResult', ok = false })
        if not silent then
            notice('error', 'blocked_dead')
        end
        if serverRestore then
            reportRestoreRequest(restoreToken, false, 'blocked_dead')
        end
        return
    end
    if Config.BlockInVehicle and IsPedInAnyVehicle(currentPed, false) then
        if not serverRestore then
            deferredRestore = {
                silent = silent == true,
                forced = forced == true,
                ownerKey = activeOwnerKey,
            }
        end
        SendNUIMessage({ action = 'restoreResult', ok = false })
        if not silent then
            notice('error', 'blocked_vehicle')
        end
        if serverRestore then
            reportRestoreRequest(restoreToken, false, 'blocked_vehicle')
        end
        return
    end

    pedState = 'restoring'
    restoringMode = 'base'
    deferredRestore = nil
    local pendingAtStart = pendingApplied
    local snapshot = baseAppearance or {
        adapter = appearanceAdapter(),
        health = GetEntityHealth(currentPed),
        maxHealth = GetEntityMaxHealth(currentPed),
        armour = GetPedArmour(currentPed),
    }
    local health = GetEntityHealth(currentPed)
    local armour = GetPedArmour(currentPed)
    local interruptedReason = nil
    local interruptedOwnerStatus = nil
    local function restoreCancelled()
        if generation ~= applyGeneration then
            return true
        end
        if type(ownerKey) == 'string' and ownerKey ~= '' then
            local ownerStatus = clientOwnerStatus(ownerKey)
            if ownerStatus ~= 'match' then
                interruptedOwnerStatus = ownerStatus
                interruptedReason = 'identity_unavailable'
                return true
            end
        end

        local ped = PlayerPedId()
        if Config.BlockWhenDead and (IsEntityDead(ped) or IsPedFatallyInjured(ped)) then
            interruptedReason = 'blocked_dead'
            return true
        end
        if Config.BlockInVehicle and IsPedInAnyVehicle(ped, false) then
            interruptedReason = 'blocked_vehicle'
            return true
        end

        return false
    end
    local function abandonRestore()
        if generation == applyGeneration then
            return false
        end

        if restoringMode == 'base' then
            restoringMode = nil
        end
        if pedState == 'restoring' then
            pedState = (activeGrantId or activeModel) and 'custom' or 'base'
        end
        fadeIn()
        if serverRestore then
            reportRestoreRequest(restoreToken, false, 'cooldown')
        end
        return true
    end

    if serverRestore then
        pendingRestoreRequest.started = true
    end
    fadeOut()
    if abandonRestore() then
        return
    end

    local restored = false
    local externalMutation = false
    local nativeReady = snapshot.model and (not isFreemodeModel(snapshot.model) or snapshot.nativeComplete == true)
    if nativeReady then
        restored, externalMutation = applyNativeSnapshot(snapshot, restoreCancelled)
        if not restored and generation == applyGeneration and not interruptedReason and snapshot.external then
            local externalRestored, adapterMutation = applyStoredAppearance(snapshot, restoreCancelled)
            restored = externalRestored
            externalMutation = externalMutation or adapterMutation
        end
    else
        restored, externalMutation = applyStoredAppearance(snapshot, restoreCancelled)
    end
    if generation == applyGeneration and interruptedReason then
        pedState = (activeGrantId or activeModel) and 'custom' or 'base'
        restoringMode = nil
        if not serverRestore then
            if interruptedReason ~= 'identity_unavailable' or interruptedOwnerStatus == 'unavailable' then
                deferredRestore = {
                    silent = silent == true,
                    forced = forced == true,
                    ownerKey = ownerKey or activeOwnerKey,
                }
            elseif activeOwnerKey == ownerKey then
                fadeIn()
                SendNUIMessage({ action = 'restoreResult', ok = false })
                discardOwnerState()
                return
            end
        end
        fadeIn()
        SendNUIMessage({ action = 'restoreResult', ok = false })
        if not silent then
            notice('error', interruptedReason)
        end
        if serverRestore then
            reportRestoreRequest(restoreToken, false, interruptedReason)
        end
        return
    end
    if abandonRestore() then
        return
    end

    Wait(100)
    if abandonRestore() then
        return
    end

    local ped = PlayerPedId()
    local blockedDead = Config.BlockWhenDead and (IsEntityDead(ped) or IsPedFatallyInjured(ped))
    local blockedVehicle = Config.BlockInVehicle and IsPedInAnyVehicle(ped, false)
    if (restored or externalMutation) and DoesEntityExist(ped) and not blockedDead and not blockedVehicle then
        SetEntityMaxHealth(ped, math.max(snapshot.maxHealth or 200, GetEntityMaxHealth(ped)))
        SetEntityHealth(ped, math.min(math.max(health, 1), GetEntityMaxHealth(ped)))
        SetPedArmour(ped, armour)
    end

    if restored and serverRestore then
        pedState = 'restore_pending'
        restoringMode = nil
        fadeIn()
        reportRestoreRequest(restoreToken, true)
        return
    end

    if restored then
        local restoredOwnerKey = activeOwnerKey
        releaseSnapshotModel(snapshot)
        releaseSnapshotModel(pendingAtStart and pendingAtStart.previousAppearance)
        baseAppearance = nil
        activeGrantId = nil
        activeModel = nil
        pendingApplied = nil
        activeOwnerKey = nil
        clearPersistedAppearance(restoredOwnerKey)
        pedState = 'base'
    else
        if not activeModel and pendingApplied then
            activeModel = pendingApplied.model
        end
        activeModel = activeModel or snapshot.activeModel
        if externalMutation then
            pedState = 'recovery'
            persistAppearance(baseAppearance, activeOwnerKey, activeModel or snapshot.activeModel, true)
        else
            pedState = activeModel and 'custom' or 'base'
        end
    end
    restoringMode = nil
    fadeIn()
    SendNUIMessage({ action = 'restoreResult', ok = restored })

    if restored and Config.CloseOnApply and panelOpen then
        closePanel()
    end

    if not silent then
        notice(restored and 'success' or 'error', restored and 'ped_restored' or 'restore_failed')
    end
    if serverRestore then
        reportRestoreRequest(restoreToken, false, 'restore_failed')
    end
end

local function continueDeferredRestore()
    local deferred = deferredRestore
    if not deferred then
        return false
    end

    CreateThread(function()
        if deferredRestore ~= deferred then
            return
        end
        deferredRestore = nil
        restoringMode = nil
        if pedState == 'restoring' then
            pedState = (activeGrantId or activeModel) and 'custom' or 'base'
        end
        restoreAppearance(deferred.silent, deferred.forced, deferred.ownerKey)
    end)
    return true
end

local function rollbackPending()
    local pending = pendingApplied
    if not pending then
        return false
    end

    local currentPed = PlayerPedId()
    local blockedDead = Config.BlockWhenDead and (IsEntityDead(currentPed) or IsPedFatallyInjured(currentPed))
    local blockedVehicle = Config.BlockInVehicle and IsPedInAnyVehicle(currentPed, false)
    if blockedDead or blockedVehicle then
        applyGeneration = applyGeneration + 1
        deferredRollback = pending
        pendingApplied = nil
        return false
    end

    applyGeneration = applyGeneration + 1
    local generation = applyGeneration
    pendingApplied = nil
    if pending.previousState == 'custom' and pending.previousGrantId and pending.previousModel and pending.previousAppearance then
        local currentHealth = GetEntityHealth(currentPed)
        local currentMaxHealth = GetEntityMaxHealth(currentPed)
        local currentArmour = GetPedArmour(currentPed)
        pedState = 'restoring'
        restoringMode = 'rollback'
        fadeOut()
        if generation ~= applyGeneration then
            releaseSnapshotModel(pending.previousAppearance)
            if not continueDeferredRestore() then
                restoringMode = nil
                if pedState == 'restoring' then
                    pedState = (activeGrantId or activeModel) and 'custom' or 'base'
                end
                fadeIn()
            end
            return false
        end

        local interruptedReason = nil
        local restored = applyNativeSnapshot(pending.previousAppearance, function()
            if generation ~= applyGeneration then
                return true
            end

            local ped = PlayerPedId()
            if Config.BlockWhenDead and (IsEntityDead(ped) or IsPedFatallyInjured(ped)) then
                interruptedReason = 'blocked_dead'
                return true
            end
            if Config.BlockInVehicle and IsPedInAnyVehicle(ped, false) then
                interruptedReason = 'blocked_vehicle'
                return true
            end

            return false
        end)
        if generation == applyGeneration and interruptedReason then
            restoringMode = nil
            pedState = (activeGrantId or activeModel) and 'custom' or 'base'
            deferredRollback = pending
            fadeIn()
            return false
        end
        if generation ~= applyGeneration then
            releaseSnapshotModel(pending.previousAppearance)
            if not continueDeferredRestore() then
                restoringMode = nil
                if pedState == 'restoring' then
                    pedState = (activeGrantId or activeModel) and 'custom' or 'base'
                end
                fadeIn()
            end
            return false
        end

        if restored then
            restoringMode = nil
            activeGrantId = pending.previousGrantId
            activeModel = pending.previousModel
            pedState = 'custom'
            persistAppearance(baseAppearance, activeOwnerKey, pending.previousModel, false)
            local ped = PlayerPedId()
            local blockedDead = Config.BlockWhenDead and (IsEntityDead(ped) or IsPedFatallyInjured(ped))
            local blockedVehicle = Config.BlockInVehicle and IsPedInAnyVehicle(ped, false)
            if DoesEntityExist(ped) and not blockedDead and not blockedVehicle then
                SetEntityMaxHealth(ped, math.max(pending.previousAppearance.maxHealth or currentMaxHealth, currentMaxHealth, GetEntityMaxHealth(ped)))
                SetEntityHealth(ped, math.min(math.max(currentHealth, 1), GetEntityMaxHealth(ped)))
                SetPedArmour(ped, currentArmour)
            end
            fadeIn()
            return true
        end
    end

    releaseSnapshotModel(pending.previousAppearance)
    restoringMode = nil
    if pedState == 'restoring' then
        pedState = (activeGrantId or activeModel) and 'custom' or 'base'
    end
    restoreAppearance(true, false, activeOwnerKey)
    return false
end

local function queueAutoRetry()
    if autoRetryCount >= 3 or deferredAutoApply then
        return
    end

    deferredAutoApply = {
        generation = autoGeneration,
        earliest = GetGameTimer() + 8500,
    }
end

local function sendAutoApplyRequest()
    if pendingAutoRequest or not characterReady() then
        return
    end

    autoRequestSequence = autoRequestSequence + 1
    local requestId = autoRequestSequence
    pendingAutoRequest = {
        id = requestId,
        generation = autoGeneration,
    }
    TriggerServerEvent('jrmy_peds:sv:autoApply', requestId)
    SetTimeout(12000, function()
        local pending = pendingAutoRequest
        if pending and pending.id == requestId then
            pendingAutoRequest = nil
            if pending.generation == autoGeneration then
                queueAutoRetry()
            end
        end
    end)
end

local function reportEquipResult(token, success, reason)
    local pending = pendingApplied
    if not pending or pending.token ~= token then
        return
    end

    pending.resultSuccess = success == true
    pending.resultReason = reason
    TriggerServerEvent('jrmy_peds:sv:equipResult', token, pending.resultSuccess, pending.resultReason)
    if pending.resultLoop then
        return
    end

    pending.resultLoop = true
    CreateThread(function()
        local delay = 1000
        while pendingApplied == pending and pendingApplied.token == token do
            Wait(delay)
            if pendingApplied ~= pending or pendingApplied.token ~= token then
                return
            end
            local ownerStatus = clientOwnerStatus(pending.ownerKey)
            if ownerStatus == 'mismatch' or ownerStatus == 'invalid' then
                discardOwnerState()
                return
            end
            TriggerServerEvent('jrmy_peds:sv:equipResult', token, pending.resultSuccess, pending.resultReason)
            delay = math.min(delay + 1000, 10000)
        end
    end)
end

local function applyPed(data)
    if type(data) ~= 'table' or type(data.token) ~= 'string' or type(data.model) ~= 'string' then
        return
    end
    if data.automatic == true then
        pendingAutoRequest = nil
    end
    local ownerStatus = clientOwnerStatus(data.ownerKey)
    if ownerStatus ~= 'match' then
        TriggerServerEvent('jrmy_peds:sv:equipResult', data.token, false, 'identity_unavailable')
        if ownerStatus == 'unavailable' or ownerStatus == 'invalid' then
            SendNUIMessage({ action = 'applyResult', ok = false })
            if data.automatic == true then
                queueAutoRetry()
            else
                notice('error', 'identity_unavailable')
            end
        end
        return
    end
    adoptOwner(data.ownerKey)

    if pedState == 'switching'
        or pedState == 'restoring'
        or pedState == 'restore_pending'
        or pedState == 'recovery'
        or deferredRestore
        or deferredRollback
        or deferredRestoreRollback
        or pendingRestoreRequest
        or next(deferredRevocations) ~= nil
    then
        TriggerServerEvent('jrmy_peds:sv:equipResult', data.token, false, 'cooldown')
        SendNUIMessage({ action = 'applyResult', ok = false })
        notice('error', 'cooldown')
        if data.automatic == true then
            queueAutoRetry()
        end
        return
    end

    local ped = PlayerPedId()
    if Config.BlockWhenDead and (IsEntityDead(ped) or IsPedFatallyInjured(ped)) then
        TriggerServerEvent('jrmy_peds:sv:equipResult', data.token, false, 'blocked_dead')
        SendNUIMessage({ action = 'applyResult', ok = false })
        notice('error', 'blocked_dead')
        if data.automatic == true then
            queueAutoRetry()
        end
        return
    end

    if Config.BlockInVehicle and IsPedInAnyVehicle(ped, false) then
        TriggerServerEvent('jrmy_peds:sv:equipResult', data.token, false, 'blocked_vehicle')
        SendNUIMessage({ action = 'applyResult', ok = false })
        notice('error', 'blocked_vehicle')
        if data.automatic == true then
            queueAutoRetry()
        end
        return
    end

    local alreadyAssigned = GetEntityModel(ped) == GetHashKey(data.model)
    if data.automatic == true and not baseAppearance then
        local persisted = persistedAppearance(activeOwnerKey)
        if persisted then
            local currentModel = GetEntityModel(ped)
            local persistedCustom = persisted.activeModel and GetHashKey(persisted.activeModel) or nil
            local legacyCustom = not persisted.activeModel and currentModel ~= persisted.model
            if alreadyAssigned or currentModel == persistedCustom or legacyCustom or persisted.restorePending then
                baseAppearance = persisted
                if currentModel == persistedCustom then
                    activeModel = persisted.activeModel
                    pedState = 'custom'
                end
            else
                releaseSnapshotModel(persisted)
                clearPersistedForOwner(activeOwnerKey)
            end
        end
    end
    if data.automatic == true and alreadyAssigned then
        if not baseAppearance then
            baseAppearance = captureAppearance()
        end
        persistAppearance(baseAppearance, activeOwnerKey, data.model, false)
        applyGeneration = applyGeneration + 1
        pedState = 'switching'
        pendingApplied = {
            id = tonumber(data.id),
            model = data.model,
            label = data.label,
            token = data.token,
            ownerKey = data.ownerKey,
            previousState = 'base',
            automatic = true,
            phase = 'applied',
            generation = applyGeneration,
        }
        reportEquipResult(data.token, true)
        return
    end

    local previousState = pedState
    local previousGrantId = activeGrantId
    local previousModel = activeModel
    local previousAppearance = nil
    if previousState == 'custom' then
        previousAppearance = nativeSnapshot()
        holdSnapshotModel(previousAppearance)
    end
    if not baseAppearance then
        baseAppearance = captureAppearance()
    end
    persistAppearance(
        baseAppearance,
        activeOwnerKey,
        previousState == 'custom' and previousModel or nil,
        baseAppearance.restorePending == true
    )

    applyGeneration = applyGeneration + 1
    local generation = applyGeneration
    pedState = 'switching'
    pendingApplied = {
        id = tonumber(data.id),
        model = data.model,
        label = data.label,
        token = data.token,
        ownerKey = data.ownerKey,
        previousState = previousState,
        previousGrantId = previousGrantId,
        previousModel = previousModel,
        previousAppearance = previousAppearance,
        automatic = data.automatic == true,
        phase = 'loading',
        generation = generation,
    }
    SendNUIMessage({ action = 'applyPending', id = data.id })
    local valid, result = requestPedModel(data.model)
    if generation ~= applyGeneration or not pendingApplied or pendingApplied.generation ~= generation then
        if valid then
            SetModelAsNoLongerNeeded(result)
        end
        return
    end

    if not valid then
        pendingApplied.phase = 'failed'
        reportEquipResult(data.token, false, result)
        return
    end

    local hash = result
    ped = PlayerPedId()
    local blockedReason = nil
    if Config.BlockWhenDead and (IsEntityDead(ped) or IsPedFatallyInjured(ped)) then
        blockedReason = 'blocked_dead'
    elseif Config.BlockInVehicle and IsPedInAnyVehicle(ped, false) then
        blockedReason = 'blocked_vehicle'
    end
    if blockedReason then
        SetModelAsNoLongerNeeded(hash)
        pendingApplied.phase = 'failed'
        reportEquipResult(data.token, false, blockedReason)
        return
    end
    local health = GetEntityHealth(ped)
    local maxHealth = GetEntityMaxHealth(ped)
    local armour = GetPedArmour(ped)
    local heading = GetEntityHeading(ped)
    fadeOut()
    if generation ~= applyGeneration or not pendingApplied or pendingApplied.generation ~= generation then
        SetModelAsNoLongerNeeded(hash)
        if pedState ~= 'restoring' then
            fadeIn()
        end
        return
    end

    ped = PlayerPedId()
    blockedReason = nil
    if Config.BlockWhenDead and (IsEntityDead(ped) or IsPedFatallyInjured(ped)) then
        blockedReason = 'blocked_dead'
    elseif Config.BlockInVehicle and IsPedInAnyVehicle(ped, false) then
        blockedReason = 'blocked_vehicle'
    end
    if blockedReason then
        SetModelAsNoLongerNeeded(hash)
        pendingApplied.phase = 'failed'
        fadeIn()
        reportEquipResult(data.token, false, blockedReason)
        return
    end

    SetPlayerModel(PlayerId(), hash)
    persistAppearance(baseAppearance, activeOwnerKey, data.model, false)
    ped = PlayerPedId()
    SetPedDefaultComponentVariation(ped)
    SetEntityHeading(ped, heading)
    SetEntityMaxHealth(ped, maxHealth)
    SetEntityHealth(ped, math.min(health, GetEntityMaxHealth(ped)))
    SetPedArmour(ped, armour)
    SetModelAsNoLongerNeeded(hash)
    fadeIn()

    pendingApplied.phase = 'applied'
    reportEquipResult(data.token, true)
end

scheduleAutoApply = function(delay, preserveAttempts)
    if preserveAttempts ~= true then
        autoRetryCount = 0
        deferredAutoApply = nil
        pendingAutoRequest = nil
    end
    autoGeneration = autoGeneration + 1
    local generation = autoGeneration
    CreateThread(function()
        Wait(math.max(0, tonumber(delay) or Config.AutoApplyDelay))
        if generation == autoGeneration and NetworkIsPlayerActive(PlayerId()) and characterReady() then
            if pedState ~= 'base' and activeOwnerKey then
                local ownerStatus = clientOwnerStatus(activeOwnerKey)
                if ownerStatus ~= 'match' then
                    discardOwnerState()
                end
            end
            if pedState == 'base' then
                sendAutoApplyRequest()
            end
        end
    end)
end

RegisterNetEvent('jrmy_peds:cl:open', function(payload)
    if type(payload) == 'table' and (payload.mode == 'player' or payload.mode == 'admin') then
        openPanel(payload)
    end
end)

RegisterNetEvent('jrmy_peds:cl:playerData', function(payload)
    if type(payload) ~= 'table' then
        return
    end

    if not sameClientOwner(payload.ownerKey) then
        return
    end
    adoptOwner(payload.ownerKey)
    preferredGrantId = nil
    local grantedIds = {}
    local grantedModels = {}
    for _, grant in ipairs(payload.grants or {}) do
        local grantId = tonumber(grant.id)
        if grantId then
            grantedIds[grantId] = true
        end
        if type(grant.model) == 'string' then
            grantedModels[grant.model] = true
        end
        if grant.selected then
            preferredGrantId = grantId
        end
        grant.selected = pedState == 'custom' and activeGrantId == grantId
    end

    local pendingMissingGrant = pendingApplied and pendingApplied.id and not grantedIds[pendingApplied.id] and pendingApplied.id
    local activeMissingGrant = activeGrantId and not grantedIds[activeGrantId] and activeGrantId
    local missingGrant = pendingMissingGrant or activeMissingGrant
    if missingGrant and applyGrantRevocation then
        deferredRevocations[payload.ownerKey .. ':' .. tostring(missingGrant)] = nil
        applyGrantRevocation(missingGrant, activeMissingGrant ~= nil, payload.ownerKey)
        if preferredGrantId and Config.AutoApplyOnJoin then
            queueAutoRetry()
        end
    elseif activeModel
        and not grantedModels[activeModel]
        and not pendingApplied
        and pedState ~= 'switching'
        and not deferredRestore
    then
        deferredRestore = {
            silent = true,
            forced = true,
            ownerKey = payload.ownerKey,
        }
        continueDeferredRestore()
        if preferredGrantId and Config.AutoApplyOnJoin then
            queueAutoRetry()
        end
    end

    if panelOpen and panelMode == 'player' then
        SendNUIMessage({ action = 'playerData', payload = payload })
    end
end)

RegisterNetEvent('jrmy_peds:cl:requestDeclined', function(action, ownerKey, selectionKnown, selectedGrant)
    if action == 'equip' then
        SendNUIMessage({ action = 'applyResult', ok = false })
        return
    end
    if action ~= 'restore' then
        return
    end

    SendNUIMessage({ action = 'restoreResult', ok = false })
    if selectionKnown == true and type(ownerKey) == 'string' and clientOwnerStatus(ownerKey) == 'match' then
        adoptOwner(ownerKey)
        preferredGrantId = tonumber(selectedGrant)
    end
end)

RegisterNetEvent('jrmy_peds:cl:adminData', function(data)
    if type(data) ~= 'table' or not sameClientOwner(data.ownerKey) then
        return
    end
    adoptOwner(data.ownerKey)
    if panelOpen and panelMode == 'admin' then
        SendNUIMessage({ action = 'adminData', data = data })
    end
end)

RegisterNetEvent('jrmy_peds:cl:adminResult', function(operation, success)
    SendNUIMessage({
        action = 'adminResult',
        operation = operation,
        ok = success == true,
    })
end)

RegisterNetEvent('jrmy_peds:cl:notify', function(kind, key, args)
    notice(kind, key, args)
end)

RegisterNetEvent('jrmy_peds:cl:validateModel', function(token, model)
    if type(token) ~= 'string' or type(model) ~= 'string' then
        return
    end

    CreateThread(function()
        local valid, result = requestPedModel(model)
        if valid then
            SetModelAsNoLongerNeeded(result)
            TriggerServerEvent('jrmy_peds:sv:modelValidation', token, true)
        else
            TriggerServerEvent('jrmy_peds:sv:modelValidation', token, false, result)
        end
    end)
end)

RegisterNetEvent('jrmy_peds:cl:autoApplyResult', function(requestId, status, ownerKey, data)
    requestId = tonumber(requestId)
    local pending = pendingAutoRequest
    if not pending or pending.id ~= requestId then
        return
    end

    pendingAutoRequest = nil
    if pending.generation ~= autoGeneration then
        return
    end
    if status == 'retry' then
        queueAutoRetry()
    elseif status == 'none' then
        deferredAutoApply = nil
        local ownerStatus = clientOwnerStatus(ownerKey)
        if ownerStatus == 'match' then
            autoRetryCount = 0
            preferredGrantId = nil
            deferredRestore = {
                silent = true,
                forced = false,
                ownerKey = ownerKey,
            }
            continueDeferredRestore()
        elseif ownerStatus == 'unavailable' then
            queueAutoRetry()
        end
    elseif status == 'stopped' then
        deferredAutoApply = nil
        local ownerStatus = clientOwnerStatus(ownerKey)
        if ownerStatus == 'unavailable' then
            queueAutoRetry()
            return
        end
        if ownerStatus ~= 'match'
            or type(data) ~= 'table'
            or not tonumber(data.id)
            or type(data.model) ~= 'string'
            or #data.model > 64
            or not data.model:match('^[%w_%-]+$') then
            return
        end

        adoptOwner(ownerKey)
        local grantId = tonumber(data.id)
        local model = data.model
        preferredGrantId = grantId
        local currentModel = GetEntityModel(PlayerPedId())
        local persisted = persistedAppearance(ownerKey)
        local localActive = activeOwnerKey == ownerKey and baseAppearance ~= nil and activeModel == model and currentModel == GetHashKey(model)
        local legacyActive = persisted
            and not persisted.activeModel
            and currentModel == GetHashKey(model)
            and currentModel ~= persisted.model
        local persistedActive = persisted
            and persisted.restorePending ~= true
            and (persisted.activeModel == model or legacyActive)
            and currentModel == GetHashKey(model)
        if localActive or persistedActive then
            if not baseAppearance then
                baseAppearance = persisted
            else
                releaseSnapshotModel(persisted)
            end
            activeOwnerKey = ownerKey
            activeGrantId = grantId
            activeModel = model
            pedState = 'custom'
            persistAppearance(baseAppearance, ownerKey, model, false)
            SendNUIMessage({ action = 'applyResult', ok = true, id = grantId })
        elseif persisted and (
            persisted.restorePending
            or persisted.activeModel and currentModel == GetHashKey(persisted.activeModel)
            or not persisted.activeModel and currentModel ~= persisted.model
        ) then
            if baseAppearance then
                releaseSnapshotModel(baseAppearance)
            end
            baseAppearance = persisted
            activeOwnerKey = ownerKey
            activeGrantId = persisted.activeModel == model and grantId or nil
            activeModel = persisted.activeModel
            pedState = 'recovery'
            deferredRestore = {
                silent = true,
                forced = true,
                ownerKey = ownerKey,
            }
            continueDeferredRestore()
        else
            releaseSnapshotModel(persisted)
            clearPersistedAppearance(ownerKey)
            if activeOwnerKey == ownerKey and not localActive then
                activeOwnerKey = ownerKey
                activeGrantId = nil
                activeModel = nil
                pedState = 'base'
            end
            SendNUIMessage({ action = 'stateLost' })
        end
        autoRetryCount = 0
    end
end)

RegisterNetEvent('jrmy_peds:cl:applyPed', function(data)
    CreateThread(function()
        applyPed(data)
    end)
end)

RegisterNetEvent('jrmy_peds:cl:applyConfirmed', function(success, reason, data, token, ownerKey)
    if type(token) ~= 'string'
        or type(ownerKey) ~= 'string'
        or not pendingApplied
        or pendingApplied.token ~= token
        or pendingApplied.ownerKey ~= ownerKey
    then
        return
    end
    local ownerStatus = clientOwnerStatus(ownerKey)
    if ownerStatus == 'unavailable' then
        return
    end
    if ownerStatus ~= 'match' then
        discardOwnerState()
        return
    end

    if success ~= true then
        local automatic = pendingApplied.automatic == true
        local retryable = reason == 'blocked_dead' or reason == 'blocked_vehicle' or reason == 'cooldown' or reason == 'model_timeout' or reason == 'db_error'
        rollbackPending()
        if automatic and retryable then
            queueAutoRetry()
        end
        SendNUIMessage({ action = 'applyResult', ok = false })
        notice('error', reason or 'invalid_request')
        return
    end

    releaseSnapshotModel(pendingApplied.previousAppearance)
    activeGrantId = pendingApplied.id
    preferredGrantId = activeGrantId
    activeModel = pendingApplied.model
    pedState = 'custom'
    pendingApplied = nil
    deferredAutoApply = nil
    pendingAutoRequest = nil
    autoRetryCount = 0
    SendNUIMessage({
        action = 'applyResult',
        ok = true,
        id = activeGrantId,
    })

    if Config.CloseOnApply and panelOpen then
        closePanel()
    end

    if not data or not data.automatic then
        notice('success', 'ped_applied', { data and data.label or '' })
    end
end)

local function finalizeRestoreRequest(request, silent)
    pendingRestoreRequest = nil
    deferredRestoreRollback = nil
    applyGeneration = applyGeneration + 1
    local ownerKey = request.ownerKey
    local currentPreferred = tonumber(preferredGrantId)
    local completedGrant = tonumber(request.grantId)
    local preservedPreferred = currentPreferred and currentPreferred ~= completedGrant and currentPreferred or nil
    releaseSnapshotModel(request.previousAppearance)
    releaseSnapshotModel(baseAppearance)
    releaseSnapshotModel(pendingApplied and pendingApplied.previousAppearance)
    releaseSnapshotModel(deferredRollback and deferredRollback.previousAppearance)
    baseAppearance = nil
    activeGrantId = nil
    preferredGrantId = preservedPreferred
    activeModel = nil
    pendingApplied = nil
    deferredRestore = nil
    deferredRollback = nil
    restoringMode = nil
    activeOwnerKey = preservedPreferred and ownerKey or nil
    pedState = 'base'
    clearPersistedAppearance(ownerKey)
    fadeIn()
    SendNUIMessage({ action = 'restoreResult', ok = true })
    if Config.CloseOnApply and panelOpen then
        closePanel()
    end
    if not silent then
        notice('success', 'ped_restored')
    end
end

local function discardStaleRestoreRequest(request, selectedGrant)
    pendingRestoreRequest = nil
    deferredRestoreRollback = nil
    applyGeneration = applyGeneration + 1
    releaseSnapshotModel(request.previousAppearance)
    releaseSnapshotModel(baseAppearance)
    releaseSnapshotModel(pendingApplied and pendingApplied.previousAppearance)
    releaseSnapshotModel(deferredRollback and deferredRollback.previousAppearance)
    baseAppearance = nil
    activeGrantId = nil
    preferredGrantId = tonumber(selectedGrant)
    activeModel = nil
    pendingApplied = nil
    deferredRestore = nil
    deferredRollback = nil
    restoringMode = nil
    activeOwnerKey = request.ownerKey
    pedState = 'base'
    clearPersistedAppearance(request.ownerKey)
    fadeIn()
    SendNUIMessage({ action = 'restoreResult', ok = false })
end

local function reapplyRestoreRequest(request)
    local ownerStatus = clientOwnerStatus(request.ownerKey)
    if ownerStatus == 'unavailable' then
        request.retryAt = GetGameTimer() + 1500
        deferredRestoreRollback = request
        restoringMode = nil
        pedState = request.previousAppearance and 'recovery' or 'base'
        fadeIn()
        return
    end
    if ownerStatus ~= 'match' then
        releaseSnapshotModel(request.previousAppearance)
        discardOwnerState()
        return
    end

    activeOwnerKey = request.ownerKey
    preferredGrantId = request.grantId
    local snapshot = request.previousAppearance
    if not snapshot then
        restoringMode = nil
        local currentMatchesActive = request.model and GetEntityModel(PlayerPedId()) == GetHashKey(request.model)
        if currentMatchesActive then
            activeGrantId = request.previousGrantId or request.grantId
            activeModel = request.model
            pedState = 'custom'
            if baseAppearance then
                persistAppearance(baseAppearance, request.ownerKey, activeModel, false)
            end
        else
            releaseSnapshotModel(baseAppearance)
            baseAppearance = nil
            activeGrantId = nil
            activeModel = nil
            pedState = 'base'
            clearPersistedAppearance(request.ownerKey)
        end
        fadeIn()
        SendNUIMessage({ action = 'restoreResult', ok = false })
        return
    end

    activeGrantId = request.previousGrantId or request.grantId or activeGrantId
    activeModel = request.model or activeModel

    local ped = PlayerPedId()
    local blockedDead = Config.BlockWhenDead and (IsEntityDead(ped) or IsPedFatallyInjured(ped))
    local blockedVehicle = Config.BlockInVehicle and IsPedInAnyVehicle(ped, false)
    if blockedDead or blockedVehicle then
        request.retryAt = GetGameTimer() + 1500
        deferredRestoreRollback = request
        pedState = activeModel and 'recovery' or 'base'
        fadeIn()
        SendNUIMessage({ action = 'restoreResult', ok = false })
        return
    end

    applyGeneration = applyGeneration + 1
    local generation = applyGeneration
    local interrupted = false
    local ownerInterrupted = nil
    pedState = 'restoring'
    restoringMode = 'rollback'
    fadeOut()
    local restored = applyNativeSnapshot(snapshot, function()
        if generation ~= applyGeneration then
            return true
        end
        local currentOwnerStatus = clientOwnerStatus(request.ownerKey)
        if currentOwnerStatus ~= 'match' then
            ownerInterrupted = currentOwnerStatus
            return true
        end
        local currentPed = PlayerPedId()
        if Config.BlockWhenDead and (IsEntityDead(currentPed) or IsPedFatallyInjured(currentPed)) then
            interrupted = true
            return true
        end
        if Config.BlockInVehicle and IsPedInAnyVehicle(currentPed, false) then
            interrupted = true
            return true
        end
        return false
    end)

    if generation ~= applyGeneration then
        releaseSnapshotModel(snapshot)
        restoringMode = nil
        if pedState == 'restoring' then
            pedState = activeModel and 'recovery' or 'base'
        end
        fadeIn()
        continueDeferredRestore()
        return
    end
    if ownerInterrupted then
        restoringMode = nil
        if ownerInterrupted == 'unavailable' then
            request.retryAt = GetGameTimer() + 1500
            deferredRestoreRollback = request
            pedState = activeModel and 'recovery' or 'base'
            fadeIn()
        else
            releaseSnapshotModel(snapshot)
            discardOwnerState()
        end
        return
    end
    if interrupted then
        request.retryAt = GetGameTimer() + 1500
        deferredRestoreRollback = request
        restoringMode = nil
        pedState = activeModel and 'recovery' or 'base'
        fadeIn()
        SendNUIMessage({ action = 'restoreResult', ok = false })
        return
    end

    restoringMode = nil
    if restored then
        pedState = activeModel and 'custom' or 'base'
        if baseAppearance and activeModel then
            persistAppearance(baseAppearance, request.ownerKey, activeModel, false)
        end
    else
        releaseSnapshotModel(snapshot)
        pedState = activeModel and 'recovery' or 'base'
        if baseAppearance then
            persistAppearance(baseAppearance, request.ownerKey, activeModel, true)
        end
    end
    fadeIn()
    SendNUIMessage({ action = 'restoreResult', ok = false })
end

RegisterNetEvent('jrmy_peds:cl:restorePed', function(token, silent, forced, ownerKey)
    if type(token) ~= 'string' or #token > 96 or not sameClientOwner(ownerKey) or pendingRestoreRequest then
        return
    end
    if pedState == 'restoring'
        or pedState == 'switching'
        or pedState == 'restore_pending'
        or deferredRestore
        or deferredRollback
        or deferredRestoreRollback
        or next(deferredRevocations) ~= nil
    then
        TriggerServerEvent('jrmy_peds:sv:restoreResult', token, false)
        SendNUIMessage({ action = 'restoreResult', ok = false })
        return
    end
    adoptOwner(ownerKey)
        pendingRestoreRequest = {
            token = token,
            ownerKey = ownerKey,
            silent = silent == true,
            previousState = pedState,
            grantId = preferredGrantId or activeGrantId,
            previousGrantId = activeGrantId,
            model = activeModel,
        }
    CreateThread(function()
        restoreAppearance(silent == true, forced == true, ownerKey, token)
    end)
end)

RegisterNetEvent('jrmy_peds:cl:restoreConfirmed', function(token, silent, ownerKey)
    local request = pendingRestoreRequest
    if not request or request.token ~= token or request.ownerKey ~= ownerKey or clientOwnerStatus(ownerKey) ~= 'match' then
        return
    end
    finalizeRestoreRequest(request, silent == true)
end)

RegisterNetEvent('jrmy_peds:cl:restoreRejected', function(token, ownerKey, reason, selectedGrant)
    local request = pendingRestoreRequest
    if not request or request.token ~= token or request.ownerKey ~= ownerKey then
        return
    end
    local ownerStatus = clientOwnerStatus(ownerKey)
    if ownerStatus == 'unavailable' then
        return
    end
    if ownerStatus ~= 'match' then
        pendingRestoreRequest = nil
        releaseSnapshotModel(request.previousAppearance)
        discardOwnerState()
        return
    end
    pendingRestoreRequest = nil
    if reason == 'selection_changed' then
        discardStaleRestoreRequest(request, selectedGrant)
        return
    end
    applyGeneration = applyGeneration + 1
    CreateThread(function()
        reapplyRestoreRequest(request)
    end)
end)

applyGrantRevocation = function(grantId, wasSelected, ownerKey)
    adoptOwner(ownerKey)
    if preferredGrantId == grantId then
        preferredGrantId = nil
    end
    if pendingRestoreRequest and (pendingRestoreRequest.grantId == grantId or pendingRestoreRequest.previousGrantId == grantId or activeGrantId == grantId or wasSelected == true) then
        local request = pendingRestoreRequest
        pendingRestoreRequest = nil
        applyGeneration = applyGeneration + 1
        releaseSnapshotModel(request.previousAppearance)
        TriggerServerEvent('jrmy_peds:sv:restoreResult', request.token, false)
        deferredRestore = {
            silent = true,
            forced = true,
            ownerKey = ownerKey,
        }
        return
    end
    if deferredRestoreRollback and (deferredRestoreRollback.grantId == grantId or deferredRestoreRollback.previousGrantId == grantId or activeGrantId == grantId or wasSelected == true) then
        local request = deferredRestoreRollback
        deferredRestoreRollback = nil
        applyGeneration = applyGeneration + 1
        releaseSnapshotModel(request.previousAppearance)
        deferredRestore = {
            silent = true,
            forced = true,
            ownerKey = ownerKey,
        }
        return
    end
    if deferredRollback and deferredRollback.previousGrantId == grantId and deferredRollback.id ~= grantId then
        releaseSnapshotModel(deferredRollback.previousAppearance)
        deferredRollback.previousState = 'base'
        deferredRollback.previousGrantId = nil
        deferredRollback.previousModel = nil
        deferredRollback.previousAppearance = nil
    end

    if pendingApplied and pendingApplied.previousGrantId == grantId and pendingApplied.id ~= grantId then
        releaseSnapshotModel(pendingApplied.previousAppearance)
        pendingApplied.previousState = 'base'
        pendingApplied.previousGrantId = nil
        pendingApplied.previousModel = nil
        pendingApplied.previousAppearance = nil
        activeGrantId = nil
        activeModel = nil
        return
    end

    if pendingApplied and pendingApplied.id == grantId then
        local token = pendingApplied.token
        if token then
            TriggerServerEvent('jrmy_peds:sv:cancelEquip', token)
        end
        if wasSelected == true then
            deferredRestore = {
                silent = true,
                forced = true,
                ownerKey = ownerKey,
            }
            continueDeferredRestore()
        else
            CreateThread(function()
                rollbackPending()
            end)
        end
        SendNUIMessage({ action = 'applyResult', ok = false })
        return
    end

    if activeGrantId == grantId or wasSelected == true then
        deferredRestore = {
            silent = true,
            forced = true,
            ownerKey = ownerKey,
        }
        continueDeferredRestore()
    end
end

local function revocationKey(ownerKey, grantId)
    return ownerKey .. ':' .. tostring(grantId)
end

local function deferGrantRevocation(grantId, wasSelected, ownerKey)
    local key = revocationKey(ownerKey, grantId)
    local existing = deferredRevocations[key]
    deferredRevocations[key] = {
        grantId = grantId,
        wasSelected = wasSelected == true or (existing and existing.wasSelected == true) or false,
        ownerKey = ownerKey,
        requestId = existing and existing.requestId or nil,
        nextCheck = existing and existing.nextCheck or 0,
    }
end

RegisterNetEvent('jrmy_peds:cl:grantRevoked', function(grantId, wasSelected, ownerKey)
    grantId = tonumber(grantId)
    if not grantId or type(ownerKey) ~= 'string' then
        return
    end
    local ownerStatus = clientOwnerStatus(ownerKey)
    if ownerStatus == 'unavailable' then
        deferGrantRevocation(grantId, wasSelected, ownerKey)
        return
    end
    if ownerStatus ~= 'match' then
        if activeOwnerKey == ownerKey then
            discardOwnerState()
        end
        return
    end

    deferredRevocations[revocationKey(ownerKey, grantId)] = nil
    applyGrantRevocation(grantId, wasSelected == true, ownerKey)
end)

RegisterNetEvent('jrmy_peds:cl:revocationValidated', function(requestId, grantId, ownerKey, revoked, selectedGrant)
    requestId = tonumber(requestId)
    grantId = tonumber(grantId)
    if not requestId or not grantId or type(ownerKey) ~= 'string' or type(revoked) ~= 'boolean' then
        return
    end
    local key = revocationKey(ownerKey, grantId)
    local deferred = deferredRevocations[key]
    if not deferred or deferred.requestId ~= requestId then
        return
    end

    local ownerStatus = clientOwnerStatus(ownerKey)
    if ownerStatus == 'unavailable' then
        deferred.requestId = nil
        deferred.nextCheck = GetGameTimer() + 1500
        return
    end
    deferredRevocations[key] = nil
    if ownerStatus ~= 'match' then
        if activeOwnerKey == ownerKey then
            discardOwnerState()
        end
        return
    end
    selectedGrant = tonumber(selectedGrant)
    preferredGrantId = selectedGrant
    local selectionAffected = deferred.wasSelected == true and selectedGrant ~= grantId
    local hasOtherLocalGrant = pendingApplied and tonumber(pendingApplied.id) ~= grantId
        or activeGrantId and activeGrantId ~= grantId
    local restoreRevokedSelection = selectionAffected and not hasOtherLocalGrant
    if revoked or selectionAffected then
        applyGrantRevocation(grantId, restoreRevokedSelection, ownerKey)
        if selectedGrant and Config.AutoApplyOnJoin then
            queueAutoRetry()
        end
    end
end)

RegisterCommand(Config.Commands.Player, function()
    if not panelOpen then
        TriggerServerEvent('jrmy_peds:sv:openPlayer')
    end
end, false)

RegisterCommand(Config.Commands.Admin, function()
    if not panelOpen then
        TriggerServerEvent('jrmy_peds:sv:openAdmin')
    end
end, false)

local function requestRestore()
    if pendingRestoreRequest
        or pedState == 'restoring'
        or pedState == 'switching'
        or pedState == 'restore_pending'
        or deferredRestore
        or deferredRollback
        or deferredRestoreRollback
        or next(deferredRevocations) ~= nil
    then
        notice('error', 'cooldown')
        return false
    end
    TriggerServerEvent('jrmy_peds:sv:restore', false, activeOwnerKey, preferredGrantId or activeGrantId, baseAppearance ~= nil or activeModel ~= nil)
    return true
end

RegisterCommand(Config.Commands.Restore, function()
    requestRestore()
end, false)

if Config.OpenKey ~= '' then
    RegisterKeyMapping(Config.Commands.Player, Bridge.T('key_mapping'), 'keyboard', Config.OpenKey)
end

RegisterNUICallback('close', function(_, callback)
    closePanel()
    callback({ ok = true })
end)

RegisterNUICallback('ready', function(_, callback)
    if panelOpen and panelPayload then
        acquirePanelFocus()
        sendPanelOpen(panelPayload)
    else
        panelOpen = false
        panelMode = nil
        panelPayload = nil
        releasePanelFocus()
        SendNUIMessage({ action = 'reset' })
    end
    callback({ ok = true })
end)

RegisterNUICallback('equip', function(data, callback)
    local grantId = data and tonumber(data.id)
    local blocked = pendingApplied
        or pendingRestoreRequest
        or pedState == 'switching'
        or pedState == 'restoring'
        or pedState == 'restore_pending'
        or pedState == 'recovery'
        or deferredRestore
        or deferredRollback
        or deferredRestoreRollback
        or next(deferredRevocations) ~= nil
    if grantId and not blocked then
        TriggerServerEvent('jrmy_peds:sv:equip', grantId)
        callback({ accepted = true })
        return
    end

    callback({ accepted = false })
end)

RegisterNUICallback('restore', function(_, callback)
    callback({ accepted = requestRestore() })
end)

RegisterNUICallback('adminRefresh', function(_, callback)
    TriggerServerEvent('jrmy_peds:sv:adminRefresh')
    callback({ accepted = true })
end)

RegisterNUICallback('adminSave', function(data, callback)
    TriggerServerEvent('jrmy_peds:sv:adminSave', data)
    callback({ accepted = true })
end)

RegisterNUICallback('adminDelete', function(data, callback)
    local grantId = data and tonumber(data.id)
    if grantId then
        TriggerServerEvent('jrmy_peds:sv:adminDelete', grantId)
        callback({ accepted = true })
        return
    end

    callback({ accepted = false })
end)

local function loadCharacter()
    characterLoaded = true
    characterUnavailable = false
    if activeOwnerKey then
        local ownerStatus = clientOwnerStatus(activeOwnerKey)
        if ownerStatus == 'mismatch' or ownerStatus == 'invalid' then
            discardOwnerState()
        end
    end
    scheduleAutoApply()
end

RegisterNetEvent('QBCore:Client:OnPlayerLoaded', loadCharacter)
RegisterNetEvent('esx:playerLoaded', loadCharacter)
AddEventHandler('playerSpawned', function()
    if characterReady() then
        scheduleAutoApply()
    end
end)

local function resetClientState()
    autoGeneration = autoGeneration + 1
    applyGeneration = applyGeneration + 1
    if pendingApplied and pendingApplied.token then
        TriggerServerEvent('jrmy_peds:sv:cancelEquip', pendingApplied.token)
    end
    if pendingRestoreRequest and pendingRestoreRequest.token then
        TriggerServerEvent('jrmy_peds:sv:restoreResult', pendingRestoreRequest.token, false)
    end
    local resetOwnerKey = activeOwnerKey
    closePanel(true)
    fadeIn(0)
    releaseSnapshotModel(baseAppearance)
    releaseSnapshotModel(pendingApplied and pendingApplied.previousAppearance)
    releaseSnapshotModel(deferredRollback and deferredRollback.previousAppearance)
    releaseSnapshotModel(pendingRestoreRequest and pendingRestoreRequest.previousAppearance)
    releaseSnapshotModel(deferredRestoreRollback and deferredRestoreRollback.previousAppearance)
    pedState = 'base'
    baseAppearance = nil
    activeGrantId = nil
    preferredGrantId = nil
    activeModel = nil
    pendingApplied = nil
    pendingRestoreRequest = nil
    deferredRestoreRollback = nil
    deferredRestore = nil
    deferredRollback = nil
    deferredAutoApply = nil
    pendingAutoRequest = nil
    deferredRevocations = {}
    autoRetryCount = 0
    restoringMode = nil
    activeOwnerKey = nil
    clearPersistedAppearance(resetOwnerKey)
end

local function unloadCharacter()
    characterLoaded = false
    characterUnavailable = true
    resetClientState()
end

RegisterNetEvent('QBCore:Client:OnPlayerUnload', unloadCharacter)

RegisterNetEvent('qbx_core:client:playerLoggedOut', unloadCharacter)
RegisterNetEvent('esx:onPlayerLogout', unloadCharacter)

CreateThread(function()
    SendNUIMessage({ action = 'reset' })
    scheduleAutoApply()

    while true do
        Wait(1500)
        local now = GetGameTimer()
        for key, deferred in pairs(deferredRevocations) do
            local ownerStatus = clientOwnerStatus(deferred.ownerKey)
            if ownerStatus == 'mismatch' or ownerStatus == 'invalid' then
                deferredRevocations[key] = nil
                if activeOwnerKey == deferred.ownerKey then
                    discardOwnerState()
                    break
                end
            elseif ownerStatus == 'match' and now >= (deferred.nextCheck or 0) then
                revocationSequence = revocationSequence + 1
                deferred.requestId = revocationSequence
                deferred.nextCheck = now + 5000
                TriggerServerEvent('jrmy_peds:sv:validateRevocation', deferred.requestId, deferred.grantId, deferred.ownerKey)
            end
        end
        if deferredRestoreRollback
            and pedState ~= 'restoring'
            and pedState ~= 'switching'
            and GetGameTimer() >= (deferredRestoreRollback.retryAt or 0)
        then
            local deferred = deferredRestoreRollback
            CreateThread(function()
                if deferredRestoreRollback ~= deferred then
                    return
                end
                deferredRestoreRollback = nil
                reapplyRestoreRequest(deferred)
            end)
        end
        if deferredAutoApply then
            local retry = deferredAutoApply
            if retry.generation ~= autoGeneration or autoRetryCount >= 3 then
                deferredAutoApply = nil
            else
                local ped = PlayerPedId()
                local blockedDead = Config.BlockWhenDead and (IsEntityDead(ped) or IsPedFatallyInjured(ped))
                local blockedVehicle = Config.BlockInVehicle and IsPedInAnyVehicle(ped, false)
                if GetGameTimer() >= retry.earliest and NetworkIsPlayerActive(PlayerId()) and characterReady() and pedState == 'base' and not blockedDead and not blockedVehicle then
                    deferredAutoApply = nil
                    autoRetryCount = autoRetryCount + 1
                    sendAutoApplyRequest()
                end
            end
        end

        if deferredRollback and pedState ~= 'restoring' then
            local deferred = deferredRollback
            local ped = PlayerPedId()
            local blockedDead = Config.BlockWhenDead and (IsEntityDead(ped) or IsPedFatallyInjured(ped))
            local blockedVehicle = Config.BlockInVehicle and IsPedInAnyVehicle(ped, false)
            if not blockedDead and not blockedVehicle then
                CreateThread(function()
                    if deferredRollback ~= deferred then
                        return
                    end
                    deferredRollback = nil
                    pendingApplied = deferred
                    rollbackPending()
                end)
            end
        elseif deferredRestore and pedState ~= 'restoring' then
            local ped = PlayerPedId()
            local blockedDead = Config.BlockWhenDead and (IsEntityDead(ped) or IsPedFatallyInjured(ped))
            local blockedVehicle = Config.BlockInVehicle and IsPedInAnyVehicle(ped, false)
            if not blockedDead and not blockedVehicle then
                local deferred = deferredRestore
                CreateThread(function()
                    if deferredRestore ~= deferred then
                        return
                    end
                    deferredRestore = nil
                    restoreAppearance(deferred.silent, deferred.forced, deferred.ownerKey)
                end)
            end
        end

        if pedState == 'custom' and activeModel then
            local expected = GetHashKey(activeModel)
            if GetEntityModel(PlayerPedId()) ~= expected then
                local lostOwnerKey = activeOwnerKey
                local lostGrantId = activeGrantId
                preferredGrantId = lostGrantId or preferredGrantId
                applyGeneration = applyGeneration + 1
                pedState = 'base'
                releaseSnapshotModel(baseAppearance)
                releaseSnapshotModel(pendingApplied and pendingApplied.previousAppearance)
                releaseSnapshotModel(deferredRollback and deferredRollback.previousAppearance)
                baseAppearance = nil
                activeGrantId = nil
                activeModel = nil
                pendingApplied = nil
                deferredRestore = nil
                deferredRollback = nil
                activeOwnerKey = nil
                clearPersistedAppearance(lostOwnerKey)
                SendNUIMessage({ action = 'stateLost' })
                if Config.AutoApplyOnJoin then
                    scheduleAutoApply()
                else
                    preferredGrantId = nil
                    TriggerServerEvent('jrmy_peds:sv:stateLost', lostOwnerKey, lostGrantId)
                end
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then
        return
    end

    panelOpen = false
    panelMode = nil
    panelPayload = nil
    SendNUIMessage({ action = 'reset' })
    releasePanelFocus()
    fadeIn(0)
    local currentPed = PlayerPedId()
    if Config.BlockWhenDead and (IsEntityDead(currentPed) or IsPedFatallyInjured(currentPed)) then
        return
    end
    if Config.BlockInVehicle and IsPedInAnyVehicle(currentPed, false) then
        return
    end

    local currentHealth = GetEntityHealth(currentPed)
    local currentMaxHealth = GetEntityMaxHealth(currentPed)
    local currentArmour = GetPedArmour(currentPed)
    local snapshot = baseAppearance
    if not snapshot then
        return
    end

    local restored, mutated = applyLoadedNativeSnapshot(snapshot)

    if restored then
        local ped = PlayerPedId()
        if DoesEntityExist(ped) then
            SetEntityMaxHealth(ped, math.max(snapshot.maxHealth or currentMaxHealth, currentMaxHealth, GetEntityMaxHealth(ped)))
            SetEntityHealth(ped, math.min(math.max(currentHealth, 1), GetEntityMaxHealth(ped)))
            SetPedArmour(ped, currentArmour)
        end
        releaseSnapshotModel(snapshot)
    elseif mutated then
        persistAppearance(snapshot, activeOwnerKey, activeModel or snapshot.activeModel, true)
    end
end)

exports('OpenMenu', function()
    TriggerServerEvent('jrmy_peds:sv:openPlayer')
end)

exports('OpenAdmin', function()
    TriggerServerEvent('jrmy_peds:sv:openAdmin')
end)

exports('Restore', function()
    return requestRestore()
end)

exports('GetActivePed', function()
    return activeGrantId, activeModel
end)
