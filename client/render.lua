local config = require 'config.shared'
local items = require 'config.items'
local templates = require 'data.charms'
local canonicalBase = require 'data.bases'
local rendered = {}
local stopping = false

local function baseFor(hash)
    local _, name = exports.core:GetWeaponByHash(hash)
    if not name then
        return
    end
    return canonicalBase(name)
end

local function remove(entry)
    for _, object in pairs(entry.objects or {}) do
        if DoesEntityExist(object) then
            DeleteEntity(object)
        end
    end
    entry.objects = {}
end

local function offsetValid(value)
    return type(value) == 'table'
        and type(value.x) == 'number'
        and type(value.y) == 'number'
        and type(value.z) == 'number'
        and value.x == value.x
        and value.y == value.y
        and value.z == value.z
        and math.abs(value.x) <= 0.6
        and math.abs(value.y) <= 0.6
        and math.abs(value.z) <= 0.6
end

function CreateCharmObjects(weapon, itemId, offset)
    local item = items[itemId]
    if not item or not DoesEntityExist(weapon) or not offsetValid(offset) then
        return
    end
    local template = templates[item.template]
    local objects = {}
    local function request(model)
        local ok, hash = pcall(lib.requestModel, model, 3000)
        if not ok then
            for _, object in pairs(objects) do
                DeleteEntity(object)
            end
            return nil
        end
        return hash
    end
    local models = {}
    for part, model in pairs(template.models) do
        models[part] = request(model)
        if not models[part] then
            return
        end
    end
    local pendantHash = request(item.model)
    if not pendantHash then
        return
    end
    local positions = { [template.root] = vec3(offset.x, offset.y, offset.z) - template.anchor }
    local anchors, restLengths = {}, {}
    for index, link in ipairs(template.links) do
        if models[link.part] then
            local min = GetModelDimensions(models[link.part])
            -- Template length is a solver parameter, not the baked chain mesh's
            -- distal hinge. Using it left an 8 cm gap above the pendant.
            restLengths[index] = math.max(0, link.hinge.z - min.z)
        end
    end
    for index, link in ipairs(template.links) do
        local anchor = index == 1 and vec3(offset.x, offset.y, offset.z)
            or anchors[link.parent] - vec3(0, 0, restLengths[link.parent])
        anchors[index] = anchor
        positions[link.part] = anchor - link.hinge
    end
    for _, blend in ipairs(template.blends) do
        local link
        for _, candidate in ipairs(template.links) do
            if candidate.part == blend.to then
                link = candidate
                break
            end
        end
        if link then
            positions[blend.part] = positions[blend.to] + link.hinge - blend.hinge
        end
    end
    for part, hash in pairs(models) do
        if stopping or not DoesEntityExist(weapon) then
            for _, object in pairs(objects) do
                DeleteEntity(object)
            end
            return
        end
        local object = CreateObjectNoOffset(hash, 0, 0, 0, false, false, false)
        SetEntityCollision(object, false, false)
        SetEntityAsMissionEntity(object, true, true)
        local position = positions[part]
        AttachEntityToEntity(
            object,
            weapon,
            0,
            position.x,
            position.y,
            position.z,
            0,
            0,
            0,
            false,
            false,
            false,
            false,
            2,
            true
        )
        objects[part] = object
        SetModelAsNoLongerNeeded(hash)
    end
    local hash = pendantHash
    if stopping or not DoesEntityExist(weapon) then
        for _, object in pairs(objects) do
            DeleteEntity(object)
        end
        return
    end
    local pendant = CreateObjectNoOffset(hash, 0, 0, 0, false, false, false)
    SetEntityCollision(pendant, false, false)
    SetEntityAsMissionEntity(pendant, true, true)
    local pendantPosition = positions.prop
    AttachEntityToEntity(
        pendant,
        weapon,
        0,
        pendantPosition.x,
        pendantPosition.y,
        pendantPosition.z,
        0,
        0,
        0,
        false,
        false,
        false,
        false,
        2,
        true
    )
    objects.prop = pendant
    SetModelAsNoLongerNeeded(hash)
    return {
        objects = objects,
        weapon = weapon,
        itemId = itemId,
        offset = offset,
        pendantAnchor = anchors[2],
        pendantHinge = template.links[2].hinge,
        angle = 0,
        velocity = 0,
        last = GetGameTimer(),
    }
end

function DeleteCharmObjects(entry)
    if entry then
        remove(entry)
    end
end

CreateThread(function()
    while not stopping do
        Wait(750)
        local candidates, wanted = {}, {}
        local origin = GetEntityCoords(cache.ped)
        for _, player in ipairs(GetActivePlayers()) do
            local ped = GetPlayerPed(player)
            if ped ~= 0 and not IsEntityDead(ped) then
                local distance = #(GetEntityCoords(ped) - origin)
                if distance <= config.renderDistance then
                    candidates[#candidates + 1] = { player = player, ped = ped, distance = distance }
                end
            end
        end
        table.sort(candidates, function(a, b)
            return a.distance < b.distance
        end)
        for index = 1, math.min(config.maxRenderedPlayers, #candidates) do
            local candidate = candidates[index]
            local src = GetPlayerServerId(candidate.player)
            local base = baseFor(GetSelectedPedWeapon(candidate.ped))
            local state = Player(src).state.weaponCharms
            local data = base and type(state) == 'table' and state[base]
            local weapon = GetCurrentPedWeaponEntityIndex(candidate.ped)
            if
                type(data) == 'table'
                and type(data.id) == 'string'
                and items[data.id]
                and offsetValid(data.offset)
                and weapon ~= 0
                and DoesEntityExist(weapon)
            then
                wanted[src] = true
                local entry = rendered[src]
                local changed = not entry
                    or entry.weapon ~= weapon
                    or entry.itemId ~= data.id
                    or entry.offset.x ~= data.offset.x
                    or entry.offset.y ~= data.offset.y
                    or entry.offset.z ~= data.offset.z
                if changed then
                    if entry then
                        remove(entry)
                    end
                    local ok, value = pcall(CreateCharmObjects, weapon, data.id, data.offset)
                    rendered[src] = ok and value or nil
                end
                if rendered[src] then
                    rendered[src].simulate, rendered[src].ped =
                        index <= config.maxSimulatedPlayers, candidate.ped
                end
            end
        end
        for src, entry in pairs(rendered) do
            if not wanted[src] then
                remove(entry)
                rendered[src] = nil
            end
        end
    end
end)

CreateThread(function()
    while not stopping do
        local active = false
        for _, entry in pairs(rendered) do
            if entry.simulate and DoesEntityExist(entry.weapon) and DoesEntityExist(entry.objects.prop) then
                active = true
                local now = GetGameTimer()
                local dt = math.min(0.05, (now - entry.last) / 1000)
                local impulse = IsPedShooting(entry.ped) and config.shootImpulse
                    or math.min(GetEntitySpeed(entry.ped), 6)
                        * config.stepImpulseSpeedScale
                        * math.sin(now / 90)
                entry.velocity = (entry.velocity + (impulse - entry.angle * 15) * dt) * math.exp(-5 * dt)
                entry.angle = math.clamp(entry.angle + entry.velocity * dt, -0.35, 0.35)
                entry.last = now
                local hinge = entry.pendantHinge
                local sine, cosine = math.sin(entry.angle), math.cos(entry.angle)
                local offset = entry.pendantAnchor
                    - vec3(hinge.x, hinge.y * cosine - hinge.z * sine, hinge.y * sine + hinge.z * cosine)
                AttachEntityToEntity(
                    entry.objects.prop,
                    entry.weapon,
                    0,
                    offset.x,
                    offset.y,
                    offset.z,
                    math.deg(entry.angle),
                    0,
                    0,
                    false,
                    false,
                    false,
                    false,
                    2,
                    true
                )
            end
        end
        Wait(active and 16 or config.sleepDelay)
    end
end)

local function send()
    local owned, weapons = {}, {}
    for id, item in pairs(items) do
        if item.price == 0 then
            owned[#owned + 1] =
                { id = id, itemId = id, label = item.label, image = item.image, rarity = 'common' }
        end
    end
    weapons = lib.callback.await('weaponcosmetics:server:getWeapons', false)
    if not weapons then
        return
    end
    table.sort(owned, function(a, b)
        return a.label < b.label
    end)
    table.sort(weapons, function(a, b)
        return a.label < b.label
    end)
    exports.ui:setOwnedCharms(owned)
    exports.ui:setCosmeticWeapons(weapons)
    exports.ui:setEquippedCharms(LocalPlayer.state.weaponCharms or {})
end
AddEventHandler('uis:onReady', send)
RegisterNetEvent('shop:setPurchasedItems', function()
    if LocalPlayer.state.isLoaded and LocalPlayer.state.uisReady then
        send()
    end
end)
AddStateBagChangeHandler('weaponCharms', ('player:%s'):format(cache.serverId), function(_, _, value)
    exports.ui:setEquippedCharms(value or {})
end)
CreateThread(function()
    while not LocalPlayer.state.uisReady or not LocalPlayer.state.isLoaded do
        Wait(100)
    end
    send()
end)
AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then
        return
    end
    stopping = true
    for _, entry in pairs(rendered) do
        remove(entry)
    end
end)
