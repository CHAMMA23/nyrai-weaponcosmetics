local placements = require 'data.placement'
local items = require 'config.items'
local baseFor = require 'data.bases'
local shop = exports.shop
local current
local generation = 0

local function detach()
    generation = generation + 1
    if current then
        DeleteCharmObjects(current.charm)
        current.charm, current.weapon = nil, nil
    end
    exports.ui:setCharmPoint(nil)
end

local function close()
    detach()
    current = nil
end
exports('closePlacement', close)

local function open(base, id)
    local parent
    base, parent = baseFor(base)
    if not base or (id and not items[id]) then
        return false
    end
    close()
    local equipped = (LocalPlayer.state.weaponCharms or {})[base]
    local offset = equipped and equipped.id == id and equipped.offset or placements[parent].default
    current = {
        base = base,
        id = id,
        offset = { x = offset.x, y = offset.y, z = offset.z },
        normal = equipped and equipped.id == id and equipped.normal or { x = 0, y = 1, z = 0 },
    }
    return { offset = current.offset, normal = current.normal }
end
exports('openPlacement', open)

exports('previewBaseOnPed', function(base)
    base = baseFor(base)
    if not base then
        return false
    end
    shop:previewWeaponSkin(base, 'default')
    return true
end)

-- The weapon canvas mounts after placement opens. Retain its selected charm
-- across the old ped canvas unmount, using the same shop entity and camera.
exports('previewEquippedWeapon', function(base)
    base = baseFor(base)
    if not base then
        return false
    end
    if not current or current.base ~= base then
        local equipped = (LocalPlayer.state.weaponCharms or {})[base]
        open(base, equipped and equipped.id)
    end
    detach()
    local view, request = current, generation
    local context = shop:previewCosmeticWeapon(base)
    if current ~= view or generation ~= request or not context or context.type ~= 'weapon' then
        return false
    end
    view.weapon = context.entity
    if view.id then
        local charm = CreateCharmObjects(view.weapon, view.id, view.offset)
        if current ~= view or generation ~= request then
            DeleteCharmObjects(charm)
            return false
        end
        view.charm = charm
        if not charm then
            return false
        end
    end
    CreateThread(function()
        local lastX, lastY, lastVisible
        while current == view and generation == request and DoesEntityExist(view.weapon) do
            local point =
                GetOffsetFromEntityInWorldCoords(view.weapon, view.offset.x, view.offset.y, view.offset.z)
            local visible, x, y = GetScreenCoordFromWorldCoord(point.x, point.y, point.z)
            if
                visible ~= lastVisible
                or visible and (not lastX or math.abs(x - lastX) > 0.0001 or math.abs(y - lastY) > 0.0001)
            then
                exports.ui:setCharmPoint(visible and x or nil, y)
                lastX, lastY, lastVisible = x, y, visible
            end
            Wait(0)
        end
    end)
    return true
end)

local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) < math.huge
end

local function screenPoint(nx, ny, crop)
    if not finite(nx) or not finite(ny) or nx < 0 or nx > 1 or ny < 0 or ny > 1 then
        return
    end
    crop = crop or { rw = 100, rh = 100, ox = 0, oy = 0 }
    if type(crop) ~= 'table' then
        return
    end
    local rw, rh, ox, oy = crop.rw, crop.rh, crop.ox or 0, crop.oy or 0
    if
        not finite(rw)
        or not finite(rh)
        or not finite(ox)
        or not finite(oy)
        or rw <= 0
        or rw > 100
        or rh <= 0
        or rh > 100
    then
        return
    end
    local x, y = 0.5 + (nx - 0.5) * rw / 100 + ox / 100, 0.5 + (ny - 0.5) * rh / 100 + oy / 100
    if x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        return x, y
    end
end

-- Intersect rotated model bounds in weapon coordinates, also providing a
-- surface fallback for supplied weapon models without a collision mesh.
local function boundsPoint(weapon, origin, direction)
    local a = GetOffsetFromEntityGivenWorldCoords(weapon, origin.x, origin.y, origin.z)
    local endpoint = origin + direction
    local d = GetOffsetFromEntityGivenWorldCoords(weapon, endpoint.x, endpoint.y, endpoint.z) - a
    local min, max = GetModelDimensions(GetEntityModel(weapon))
    local near, far, normal = 0, 30, { x = 0, y = 0, z = 0 }
    for _, axis in ipairs({ 'x', 'y', 'z' }) do
        if math.abs(d[axis]) < 0.000001 then
            if a[axis] < min[axis] or a[axis] > max[axis] then
                return
            end
        else
            local t1, t2 = (min[axis] - a[axis]) / d[axis], (max[axis] - a[axis]) / d[axis]
            local sign = -1
            if t1 > t2 then
                t1, t2, sign = t2, t1, 1
            end
            if t1 > near then
                near, normal = t1, { x = 0, y = 0, z = 0 }
                normal[axis] = sign
            end
            far = math.min(far, t2)
            if near > far then
                return
            end
        end
    end
    if near <= 0 or near > 30 then
        return
    end
    return a + d * near, normal
end

exports('placementPointAt', function(nx, ny, crop)
    local view = current
    if not view or not view.weapon or not DoesEntityExist(view.weapon) then
        return
    end
    local x, y = screenPoint(nx, ny, crop)
    if not x then
        return
    end
    local origin, direction = GetWorldCoordFromScreenCoord(x, y)
    local offset, normal = boundsPoint(view.weapon, origin, direction)
    if not offset then
        return
    end
    view.revision = (view.revision or 0) + 1
    local revision, request = view.revision, generation
    local endpoint = origin + direction * 30
    local ray =
        StartShapeTestRay(origin.x, origin.y, origin.z, endpoint.x, endpoint.y, endpoint.z, 16, cache.ped, 7)
    for _ = 1, 3 do
        local status, hit, point, surface, entity = GetShapeTestResult(ray)
        if status ~= 1 then
            if status == 2 and hit and entity == view.weapon then
                offset = GetOffsetFromEntityGivenWorldCoords(view.weapon, point.x, point.y, point.z)
                local p = point + surface
                local n = GetOffsetFromEntityGivenWorldCoords(view.weapon, p.x, p.y, p.z) - offset
                normal = { x = n.x, y = n.y, z = n.z }
            end
            break
        end
        Wait(0)
    end
    if current ~= view or generation ~= request or view.revision ~= revision then
        return
    end
    offset = {
        x = math.clamp(offset.x, -0.6, 0.6),
        y = math.clamp(offset.y, -0.6, 0.6),
        z = math.clamp(offset.z, -0.6, 0.6),
    }
    DeleteCharmObjects(view.charm)
    view.charm = nil
    if view.id then
        local charm = CreateCharmObjects(view.weapon, view.id, offset)
        if current ~= view or generation ~= request or view.revision ~= revision then
            DeleteCharmObjects(charm)
            return
        end
        view.charm = charm
        if not charm then
            return
        end
    end
    view.offset, view.normal = offset, normal
    return offset, normal
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() or resource == 'shop' or resource == 'ui' then
        close()
    end
end)
AddEventHandler('shop:previewClosed', close)
AddEventHandler('shop:inPreview', function(active)
    if not active then
        detach()
    end
end)
