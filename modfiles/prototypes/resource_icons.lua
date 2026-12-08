---@diagnostic disable

local BADGE_SIZE = 32

local shift_dist = (64 - BADGE_SIZE) / 2
local badge = {
    filename = "__core__/graphics/icons/technology/effect-constant/effect-constant-mining.png",
    x = 32, y = 32,
    width = 32, height = 32,
    scale = BADGE_SIZE / 32,
    shift = {shift_dist, -shift_dist}
}  ---@type data.Sprite

-- Sprite layers use a 64px canvas, twice the size used for prototype icon shifts
local function create_sprite(resource)
    local icons = resource.icons
    if not icons then
        if not resource.icon then return end
        icons = {{icon=resource.icon, icon_size=resource.icon_size}}
    end

    local layers = {}
    for _, icon in ipairs(icons) do
        local size = icon.icon_size or 64
        layers[#layers + 1] = {filename=icon.icon, size=size, tint=icon.tint,
            scale=icon.scale and icon.scale * 2 or 64 / size, shift=util.mul_shift(icon.shift, 2)}
    end
    layers[#layers + 1] = badge
    data:extend{{type="sprite", name="fp_resource_" .. resource.name, layers=layers, flags={"gui-icon"}}}
end

for _, resource in pairs(data.raw.resource) do
    create_sprite(resource)
end
