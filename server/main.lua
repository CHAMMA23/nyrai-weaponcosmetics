-- NYRA-I weapon cosmetics: charm ownership, placement validation and replication.
local core = exports.core
local Guard = require '@core.modules.guard'
local items = require 'config.items'
local placements = require 'data.placement'
local canonicalBase = require 'data.bases'
local weaponData = require '@core.data.weapons'

local METADATA_KEY = 'weaponCharms'
local LIMIT = 0.6

local function vector(value)
    if type(value) ~= 'table' and type(value) ~= 'vector3' then return nil end
    local x, y, z = tonumber(value.x), tonumber(value.y), tonumber(value.z)
    if not x or not y or not z or x ~= x or y ~= y or z ~= z then return nil end
    if math.abs(x) > LIMIT or math.abs(y) > LIMIT or math.abs(z) > LIMIT then return nil end
    return { x = x, y = y, z = z }
end

local function normalVector(value)
    local v = vector(value)
    if not v then return { x = 0, y = 1, z = 0 } end
    local len = math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
    if len < 1e-4 then return { x = 0, y = 1, z = 0 } end
    return { x = v.x / len, y = v.y / len, z = v.z / len }
end

local function ownsCharm(src, charmId)
    local item = items[charmId]
    if not item then return false end
    if (item.price or 0) == 0 then return true end
    local ok, owned = pcall(function() return exports.shop:IsItemOwned(src, charmId) end)
    return ok and owned == true
end

local function ownsWeapon(src, base)
    if placements[base] then return true end -- base weapons are free to customise
    local ok, owned = pcall(function() return exports.shop:IsItemOwned(src, base) end)
    return ok and owned == true
end

local function currentCharms(src)
    local player = core:GetPlayer(src)
    local charms = player and player.metadata and player.metadata[METADATA_KEY]
    return type(charms) == 'table' and charms or {}
end

local function publish(src, charms)
    core:SetMetadata(src, METADATA_KEY, charms)
    Player(src).state:set('weaponCharms', charms, true)
end

lib.callback.register('weaponcosmetics:server:equipCharm', function(source, weaponBase, charmId, offset, normal)
    if not Guard.rateLimit(source, 'equipCharm', 5, 5000) then return false end
    local base = canonicalBase(weaponBase)
    if not base or not ownsWeapon(source, base) then return false end
    local charms = currentCharms(source)
    if charmId == nil then
        charms[base] = nil
        publish(source, charms)
        return true
    end
    if type(charmId) ~= 'string' or not ownsCharm(source, charmId) then return false end
    local placement = vector(offset)
    if not placement then
        local default = placements[base] and placements[base].default
        placement = default and { x = default.x, y = default.y, z = default.z } or nil
    end
    if not placement then return false end
    charms[base] = { id = charmId, offset = placement, normal = normalVector(normal) }
    publish(source, charms)
    return true
end)

lib.callback.register('weaponcosmetics:server:getUnlockedCosmetics', function(source)
    local list = {}
    for id, item in pairs(items) do
        if ownsCharm(source, id) then list[#list + 1] = { id = id, itemId = id, label = item.label, image = item.image, rarity = item.rarity or 'common' } end
    end
    return list
end)

local CATEGORY = { pistol = 'pistols', rifle = 'rifles', smg = 'rifles' }

lib.callback.register('weaponcosmetics:server:getWeapons', function(source)
    local list = {}
    for base in pairs(placements) do
        local data = weaponData[base] or {}
        list[#list + 1] = {
            key = base, id = base, label = data.label or base:gsub('^WEAPON_', ''),
            category = CATEGORY[data.type] or 'other', image = ('weapons/%s.webp'):format(base:lower()),
        }
    end
    return list
end)

-- Restore equipped charms for other players to see.
RegisterNetEvent('core:server:onPlayerLoadedInternal', function()
    local src = source
    SetTimeout(1500, function()
        if GetPlayerPing(src) <= 0 then return end
        local charms, cleaned = currentCharms(src), {}
        for base, data in pairs(charms) do
            if type(data) == 'table' and canonicalBase(base) == base and ownsWeapon(src, base) and ownsCharm(src, data.id) and vector(data.offset) then
                cleaned[base] = { id = data.id, offset = vector(data.offset), normal = normalVector(data.normal) }
            end
        end
        Player(src).state:set('weaponCharms', cleaned, true)
    end)
end)
