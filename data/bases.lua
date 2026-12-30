local placements = require 'data.placement'
local aliases = {
    WEAPON_COMBATPISTOL = 'WEAPON_NVMCOMBATPISTOL',
    WEAPON_CARBINERIFLE = 'WEAPON_NVMCARBINERIFLE',
    WEAPON_APPISTOL = 'WEAPON_NVMAPPISTOL',
    WEAPON_STONE_HATCHET = 'WEAPON_NVMSTONEHATCHET',
}

return function(base)
    if type(base) ~= 'string' or not base:match('^WEAPON_[A-Z0-9_]+$') then
        return
    end
    base = aliases[base] or base
    if placements[base] then
        return base, base
    end
    local item = exports.shop:GetAvailableItem(base)
    local weapon = item and exports.shop:GetWeaponSkinById(base)
    local parent = weapon and (aliases[weapon.baseWeapon] or weapon.baseWeapon)
    if parent and placements[parent] then
        return base, parent
    end
end
