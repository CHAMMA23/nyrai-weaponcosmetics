local RING_DRAG <const> = 0.022
local PENDANT_DRAG <const> = 0.056

---@type table<string, CharmTemplate>
return {
    ['keychain'] = {
        root = 'top',

        anchor = vec3(-0.0023, -0.0114, 0.0455),

        models = {
            top = 'axiam_keychain_top',
            base = 'axiam_keychain_base',
            bottom = 'axiam_keychain_bottom',
        },

        links = {
            {
                part = 'base',
                parent = 0,
                hinge = vec3(-0.0023, -0.0042, 0.0425),
                length = 0.1105,
                damping = 2.26,
                drag = RING_DRAG,
                friction = 0.06,
                cone = vec2(math.rad(32.0), math.rad(14.0)),
            },
            {
                part = 'prop',
                parent = 1,
                hinge = vec3(-0.0031, -0.0049, 0.0075),
                length = 0.159,
                damping = 1.88,
                drag = PENDANT_DRAG,
                friction = 0.05,
                cone = vec2(math.rad(12.0), math.rad(40.0)),
                twist = { stiffness = 78.0, damping = 6.2, limit = math.rad(25.0) },
            },
        },

        blends = {
            {
                part = 'bottom',
                from = 'base',
                to = 'prop',
                hinge = vec3(-0.0025, -0.0048, 0.0153),
            },
        },
    },
}
