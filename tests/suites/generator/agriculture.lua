---@diagnostic disable

local helpers = require("helpers")
local generator = script and require("__factoryplanner__.backend.handlers.generator")

local function empty() return {} end

-- Agricultural towers require Space Age, so supply just the prototype data the generators read
local function agriculture_prototypes()
    local items, entities = {}, {}
    for _, name in ipairs{"fish", "crop", "orphan"} do
        local plant_name = "test-plant-" .. name
        entities[plant_name] = {
            type="plant", name=plant_name, localised_name=plant_name, order=name,
            hidden=name ~= "crop", growth_ticks=12000,
            mineable_properties={products={{type="item", name="raw-fish", amount=5}}},
            autoplace_specification=name == "crop" and {tile_restriction={{first="dirt-1"}}} or nil
        }
        if name ~= "orphan" then
            local seed_name = "test-seed-" .. name
            items[seed_name] = {name=seed_name, plant_result={name=plant_name}, get_spoil_ticks=function() return 0 end}
        end
    end

    for _, variant in ipairs{
        {name="all"}, {name="fish", seeds={"test-seed-fish"}},
        {name="crop", seeds={"test-seed-crop"}},
        {name="both", seeds={"test-seed-fish", "test-seed-crop"}}, {name="none", seeds={}}
    } do
        local name = "test-tower-" .. variant.name
        entities[name] = {
            type="agricultural-tower", name=name, localised_name=name,
            agricultural_tower_radius=3, crane_energy_usage=100, energy_usage=100,
            get_crafting_speed=function() end, get_max_energy_usage=function() end,
            items_to_place_this={{name="raw-fish"}}, fluidbox_prototypes={}, heating_energy=0,
            accepted_seeds=variant.seeds,
            surface_conditions=variant.name ~= "all" and {{property="pressure", min=1001, max=math.huge}} or nil
        }
    end

    local function filter_entities(filters)
        local result = {}
        for name, entity in pairs(entities) do
            local included
            for _, filter in ipairs(filters) do
                local matches
                if filter.filter == "hidden" then
                    matches = entity.hidden == true
                else
                    assert(filter.filter == "type", "Unexpected entity filter: " .. filter.filter)
                    matches = entity.type == filter.type
                end
                if filter.invert then matches = not matches end
                if filter.mode == "and" then included = included and matches
                else included = included or matches end
            end
            if included then result[name] = entity end
        end
        return result
    end

    return {
        item=items, item_group=prototypes.item_group, item_subgroup=prototypes.item_subgroup,
        tile=prototypes.tile, quality=prototypes.quality,
        get_entity_filtered=filter_entities, get_recipe_filtered=empty,
        get_technology_filtered=empty, get_tile_filtered=empty
    }
end

return {
    check = function(context)
        context.set(_G, "prototypes", agriculture_prototypes())
        local generation = {
            tile_can_have_plant={}, research_sets={}, recipe_surface_conditions={}, machine_surface_conditions={}
        }
        local recipes = generator.recipes.generate(generation)
        context.set(storage.prototypes, "recipes", recipes)
        local machines = generator.machines.generate(generation)
        generator.machines.second_pass(machines, generation)

        local c = helpers.collector()
        for _, name in ipairs{"fish", "crop"} do
            local recipe = recipes["impostor-test-plant-" .. name]
            c.check(recipe ~= nil, name .. ": planting recipe missing")
            if recipe then
                c.check(recipe.energy == 200, name .. ": incorrect growth time")
                c.check(recipe.products[1].name == "raw-fish" and recipe.products[1].amount == 5,
                    name .. ": incorrect harvest")
                c.check(recipe.ingredients[1].name == "test-seed-" .. name
                    and recipe.ingredients[1].amount == 1, name .. ": incorrect seed input")
                c.check(recipe.location_restricted == (name == "crop"),
                    name .. ": incorrect planting location restriction")
                c.check(recipe.categories["agricultural-tower-test-tower-" .. name],
                    name .. ": matching tower category missing")
                c.check(recipe.categories["agricultural-tower-test-tower-both"],
                    name .. ": shared tower category missing")
                c.check(recipe.categories["agricultural-tower-test-tower-all"],
                    name .. ": unrestricted tower category missing")
                local category = machines[recipe.combined_category]
                assert(category, name .. ": no matching towers")
                local matching = category.members["test-tower-" .. name]
                local unrestricted = category.members["test-tower-all"]
                c.check(table_size(category.members) == 3, name .. ": expected exactly three compatible towers")
                c.check(category.members["test-tower-both"], name .. ": shared tower missing")
                c.check(matching and matching.speed == 48 and matching.prototype_category == "agricultural_tower",
                    name .. ": incorrect matching tower")
                c.check(matching and matching.compatible_locations.nauvis == false,
                    name .. ": tower pressure restriction lost")
                c.check(unrestricted and unrestricted.compatible_locations.nauvis == true,
                    name .. ": unrestricted tower unavailable on Nauvis")
            end
        end
        c.check(not recipes["impostor-test-plant-orphan"],
            "hidden plant without a seed should not produce a recipe")
        c.done()
    end
}
