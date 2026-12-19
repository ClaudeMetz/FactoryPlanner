local sequential_engine = require("backend.calculation.sequential_engine")
local gaussian_engine = require("backend.calculation.gaussian_engine")
local simplex_engine = require("backend.calculation.simplex_engine")
local structures = require("backend.calculation.structures")
local SimpleItem = require("backend.data.SimpleItem")

local MINIMUM_ENERGY = 0.001  -- Lower bound for recipe energy

---@alias SolverName "sequential" | "simplex" | "gaussian"

solver = {
    util = require("backend.calculation.solver_util"),
    choices = {"sequential", "simplex", "gaussian"}  ---@type SolverName[]
}


-- ** LOCAL UTIL **
---@param factory Factory
---@return SolverItem[] products
---@return SolverItem[] ingredients
local function get_factory_items(factory)
    local products = {}  ---@type SolverItem[]
    local ingredients = {}  ---@type SolverItem[]
    for factory_item in factory:iterator() do
        ---@cast factory_item.proto.type -nil
        local amount = factory_item:get_defined_amount()
        if factory_item.active and amount ~= nil then  -- skip machine-defined targets
            local item = {
                name = factory_item.proto.name,
                type = factory_item.proto.type,
                quality = factory_item.quality_proto and factory_item.quality_proto.name,
                amount = amount
            }  ---@type SolverItem
            if factory_item.category == "product" then
                table.insert(products, item)
            else
                table.insert(ingredients, item)
            end
        end
    end
    return products, ingredients
end

---@param recipe Recipe
---@return SolverItem[]
local function line_ingredients(recipe)
    local ingredients = {}  ---@type SolverItem[]
    for _, ingredient in pairs(recipe.ingredients) do
        ---@cast recipe.quality_proto FPQualityPrototype?
        local quality_proto = solver.util.determine_item_quality(recipe.quality_proto, ingredient)
        local item = {
            name = recipe:get_name_with_temperature(ingredient),
            type = ingredient.type,
            quality = quality_proto and quality_proto.name,
            amount = ingredient.amount,
            temperature = recipe:get_temperature(ingredient)  -- don't need min/max temperatures here
        }  ---@as SolverItem
        table.insert(ingredients, item)
    end
    return ingredients
end

-- Subfloors are solved per machine of their defining recipe, then scaled by the parent
---@param line Line
---@return boolean
function solver.can_fix_machine_count(line)
    local floor = line.parent
    return line.recipe.proto.energy > MINIMUM_ENERGY
        and (floor.level == 1 or (floor.level == 2 and floor.first == line))
end

---@class MachineRequirement
---@field count number
---@field from_machine boolean?

-- Resolve the first usable match in displayed order, including subfloors' defining recipes
---@param factory Factory
---@return table<ObjectID, MachineRequirement>
local function resolve_machine_requirements(factory)
    local first_lines = {product={}, ingredient={}}  ---@type table<ItemCategory, table<SolverItemKey, ObjectID>>

    for line_object in factory.top_floor:iterator() do
        local line = (line_object.class == "Floor") and line_object.first or line_object  ---@cast line Line

        -- Skip over lines that are blocked or don't calculate machine counts at all
        local blocker = line:get_blocker()
        if solver.can_fix_machine_count(line) and (not blocker or blocker == "disabled") then
            ---@cast line.recipe.quality_proto FPQualityPrototype?
            local recipe_items = {product=line.recipe.products, ingredient=line.recipe.ingredients}
            for category, items in pairs(recipe_items) do
                for _, item in pairs(items) do
                    local quality_proto = solver.util.determine_item_quality(line.recipe.quality_proto, item)
                    local quality = quality_proto and quality_proto.name
                    local name = (category == "ingredient") and line.recipe:get_name_with_temperature(item) or item.name
                    local key = structures.pack_item{name=name, type=item.type, quality=quality, amount=0}
                    first_lines[category][key] = first_lines[category][key] or line.id
                end
            end
        end
    end

    local requirements = {}  ---@type table<ObjectID, MachineRequirement>
    for item in factory:iterator() do
        local definition = item.definition
        if item.active and definition.type == "machines" then
            ---@cast definition MachineItemDefinition
            local line_id = first_lines[item.category][structures.pack_item(item)]
            if line_id and not requirements[line_id] then
                requirements[line_id] = {count=definition.machine_count}  ---@type MachineRequirement
            end
        end
    end
    return requirements
end

---@class LineData
---@field id ObjectID
---@field floor_id ObjectID
---@field crafts_per_second number
---@field products SolverMap
---@field ingredients SolverMap
---@field fuel_item SolverItem?
---@field priority_item SolverItem?
---@field machine_requirement MachineRequirement?

--- Applies all effects on the machine of the line and returns how many
--- products/ingredients are produced/consumed per second by one machine
--- Emmisions, fuel, power and heat are also included
---@param player LuaPlayer
---@param factory Factory
---@param line Line
---@param requirement MachineRequirement?
---@return LineData
local function generate_line_data(player, factory, line, requirement)
    local products = {}  ---@type SolverMap
    local ingredients = {}  ---@type SolverMap
    local machine_amount = 1

    local machine_proto = line.machine.proto  ---@as FPMachinePrototype
    local recipe_proto = line.recipe.proto  ---@as FPRecipePrototype
    local machine_speed = line.machine:get_speed()
    local recipe_energy = recipe_proto.energy  ---@as number

    -- Update line effects
    local force = player.force  ---@as LuaForce
    local mod_changed = line.machine:update_mod_effects(force)
    local recipe_changed = line.recipe:update_effects(force, factory)
    if mod_changed or recipe_changed then line.machine:summarize_effects() end

    -- Lab speed bonus is multiplicative, not additive to effects
    if machine_proto.prototype_category == "lab" then
        machine_speed = machine_speed * (1 + force.laboratory_speed_modifier)
    end

    -- Get boiler energy
    if machine_proto.prototype_category == "boiler" then
        local goal_temperature = recipe_proto.products[1]--[[@cast -nil]].temperature  ---@as float
        local input_temperature = line.recipe:get_temperature(recipe_proto.ingredients[1]--[[@cast -nil]])  ---@as float
        recipe_energy = (goal_temperature - input_temperature) * recipe_proto.heat_capacity  ---@as number
    end

    -- Get amount of crafts in 1 second
    local fuel_performance, wasted_share = line.machine:get_fuel_performance()
    local speed_multiplier = machine_speed * fuel_performance * (1 + (line.total_effects.speed / MAGIC_NUMBERS.effect_precision))
    local energy = math.max(recipe_energy, MINIMUM_ENERGY)
    local crafts_per_second = machine_amount * speed_multiplier / energy

    -- Get simple products
    ---@cast line.recipe.quality_proto FPQualityPrototype?
    for _, item in pairs(line.recipe.products) do
        local amount = crafts_per_second * solver.util.determine_prodded_amount(item, line.total_effects)
        local quality_proto = solver.util.determine_item_quality(line.recipe.quality_proto, item)

        if quality_proto then  -- only set for items when quality is enabled
            local distribution = solver.util.determine_quality_ditribuiton(line.total_effects, quality_proto)
            for quality_name, probability in pairs(distribution) do
                local product = {
                    name = item.name,
                    type = item.type,
                    quality = quality_name,
                    amount = amount * probability
                }  ---@type SolverItem
                structures.map.add(products, product)
            end
        else
            structures.map.add(products, item, amount)
        end
    end

    -- Get simple ingredients
    for _, item in pairs(line_ingredients(line.recipe)) do
        local amount = item.amount * crafts_per_second * (item.type ~= "fluid" and line.machine:get_resource_drain_rate() or 1)
        structures.map.add(ingredients, item, amount)
    end

    -- Get fuel
    local fuel_proto = nil
    local fuel_name = nil
    local fuel_value = nil
    local fuel_quality = nil
    if machine_proto.burner then
        ---@cast line.machine.fuel -nil
        fuel_proto = line.machine.fuel.proto  ---@as AnyFPFuelPrototype
        fuel_name = line.machine.fuel:get_name_with_temperature()
        fuel_value = line.machine.fuel:get_fuel_value()
        fuel_quality = line.machine.fuel.quality_proto and line.machine.fuel.quality_proto.name
    end

    local power = 0.0
    local emissions = 0.0
    local calculate_emissions = lib.globals.preferences(player).calculate_emissions
    local pollutant_type = (calculate_emissions) and factory.parent.location_proto.pollutant_type

    local fuel_amount = 0.0
    local power_amount = 0.0
    local heat_amount = 0.0
    local heating_amount = 0.0

    if energy > MINIMUM_ENERGY then
        -- Get power
        local consumption_multiplier = 1 + (line.total_effects.consumption / MAGIC_NUMBERS.effect_precision)
        -- A fuel-starved machine only draws what it can get, and pollutes proportionally less
        local machine_power = machine_amount * (line.machine:get_energy_usage() * 60) * consumption_multiplier * fuel_performance
        -- Drain follows the exact machine count rather than the whole machines that'd actually be
        -- built, so that power stays proportional to it. The matrix solver relies on that to balance
        -- power against the machines producing it, since it works in amounts for a single machine.
        local machine_drain = machine_amount * (machine_proto.energy_drain * 60)
        power = machine_power + machine_drain

        -- Get emissions
        if pollutant_type then
            local fuel_multiplier = fuel_proto and fuel_proto.emissions_multiplier or 1
            local pollution_multiplier = 1 + (line.total_effects.pollution / MAGIC_NUMBERS.effect_precision)
            local total_multiplier = fuel_multiplier * pollution_multiplier * recipe_proto.emissions_multiplier

            -- Pollution comes from the fuel that's burned, not the energy the machine puts to use: an
            -- effectivity below 1 burns extra, and a source that doesn't scale its usage burns its full
            -- amount even when the machine can't use all of it
            local burned_energy = machine_power
            if machine_proto.burner then
                burned_energy = burned_energy / machine_proto.burner.effectivity
                if wasted_share > 0 and wasted_share < 1 then burned_energy = burned_energy / (1 - wasted_share) end
            end

            local emissions_per_joule = burned_energy * (machine_proto.emissions_per_joule[pollutant_type] or 0)
            local emissions_per_second = machine_amount * (machine_proto.emissions_per_second[pollutant_type] or 0)
            local emissions_per_craft = (recipe_proto.emissions_per_craft) and
                crafts_per_second * (recipe_proto.emissions_per_craft[pollutant_type] or 0) or 0
            emissions = (emissions_per_joule + emissions_per_second + emissions_per_craft) * total_multiplier * 60
        end

        -- Get fuel/power/heat energy requirements
        if machine_proto.burner then
            local fluid_usage_per_tick = line.machine:get_fluid_usage_per_tick()

            if fluid_usage_per_tick and not machine_proto.burner.scale_fluid_usage then
                -- Without scaling, the source always moves its full usage, wasting any energy beyond demand
                fuel_amount = machine_amount * fluid_usage_per_tick * 60
            else
                -- Power is already reduced by the fuel performance, so this collapses to the usage per tick
                -- when the source can't keep up, and to the demanded amount when it can
                fuel_amount = (power / machine_proto.burner.effectivity) / fuel_value  ---@as number
            end
        elseif machine_proto.energy_type == "electric" then
            power_amount = power
        elseif machine_proto.energy_type == "heat" then
            heat_amount = power
        end  -- else "void", but we don't care
    end

    -- Get beacon power
    power_amount = power_amount + (line.beacon and line.beacon:get_power_per_machine() or 0)

    -- Get heat requirements (frozen surfaces e.g. Aquillo)
    if factory.parent.location_proto.entities_require_heating then
        heating_amount = machine_proto.heating_energy
    end

    -- Add fuel to the ingredients
    local fuel_item = nil  ---@type SolverItem?
    if machine_proto.burner then
        ---@cast fuel_name -nil
        ---@cast fuel_proto -nil
        fuel_item = {
            name = fuel_name,
            type = fuel_proto.type,
            quality = fuel_quality,
            amount = fuel_amount
        }  ---@type SolverItem
        structures.map.add(ingredients, fuel_item)

        -- Add burnt result
        if fuel_proto.burnt_result then
            local burnt_item = {
                name = fuel_proto.burnt_result,
                type = "item",
                quality = fuel_quality,
                amount = fuel_amount
            }  ---@type SolverItem
            structures.map.add(products, burnt_item)
        end

        -- Add spent fluid
        local spent_fluid = machine_proto.burner.produces_spent_fluid and (machine_proto.burner.spent_fluid or fuel_proto.spent_fluid)
        if spent_fluid then
            local spent_fluid_item = {
                name = lib.temperature.name_with(spent_fluid.name, spent_fluid.temperature),
                type = "fluid",
                amount = fuel_amount * spent_fluid.amount
            }  ---@type SolverItem
            structures.map.add(products, spent_fluid_item)
        end
    end

    -- Add other special categories
    if power_amount > 0 then
        local item = {name="custom-electric-power", type="entity", amount=power_amount}
        structures.map.add(ingredients, item)
    end
    if heat_amount > 0 then
        local item = {name="custom-heat-power", type="entity", amount=heat_amount}
        structures.map.add(ingredients, item)
    end
    if heating_amount > 0 then
        local item = {name="custom-heating-power", type="entity", amount=heating_amount}
        structures.map.add(ingredients, item)
    end
    if pollutant_type and emissions ~= 0 then
        local item = {name="custom-"..pollutant_type, type="entity", amount=math.abs(emissions)}
        if emissions > 0 then
            structures.map.add(products, item)
        else
            structures.map.add(ingredients, item)
        end
    end

    -- Get the priority product
    local priority_item = nil
    if line.recipe.priority_item then
        ---@cast line.recipe.priority_item FPItemPrototype
        local quality_proto = solver.util.determine_item_quality(line.recipe.quality_proto, line.recipe.priority_item)
        priority_item = {
            name = line.recipe.priority_item.name,
            type = line.recipe.priority_item.type--[[@cast -nil]],
            quality = quality_proto and quality_proto.name,
            amount = 0
        }  ---@type SolverItem
    end

    -- Needed to reduce looped fuel + safeguard
    structures.map.reduce_items(products, ingredients)

    return {
        id = line.id,
        floor_id = line.parent.id,
        crafts_per_second = crafts_per_second,
        products = products,
        ingredients = ingredients,
        fuel_item = fuel_item,
        priority_item = priority_item,
        machine_requirement = requirement,
    }  ---@type LineData
end

---@alias FloorResultMap table<ObjectID, FloorResult>
---@alias LineResultMap table<ObjectID, LineResult>
---@alias SolverStatus SequentialSolverStatus | SimplexSolverStatus | GaussianSolverStatus

---@class FloorResult
---@field status SolverStatus
---@field id ObjectID
---@field products SolverMap
---@field ingredients SolverMap
---@field line_result_map LineResultMap
---@field cache_invalid boolean?
---@field gaussian_free_items SimpleItem[]?  -- gaussian
---@field linear_dependence_data LinearDependanceData?  -- gaussian

---@class LineResult
---@field id ObjectID
---@field machine_amount number
---@field is_invalid boolean?

---@param factory_data FactoryData
---@param floor_id ObjectID
---@param subfloor_result FloorResult
local function generate_line_data_from_result(factory_data, floor_id, subfloor_result)
    if subfloor_result.status ~= "solved" then return end
    local subfloor_data = factory_data.floor_data_map[subfloor_result.id]
    local subfloor_line = factory_data.line_data_map[subfloor_data.line_ids[1]--[[@cast -nil]]]
    factory_data.line_data_map[subfloor_result.id] = {
        id = subfloor_result.id,
        floor_id = floor_id,
        crafts_per_second = 1,
        products = subfloor_result.products,
        ingredients = subfloor_result.ingredients,
        priority_item = subfloor_line.priority_item,
        machine_requirement = subfloor_line.machine_requirement,
    }
end

--- Use unscaled flows so lines with zero current demand still have dependencies
---@param player LuaPlayer
---@param factory Factory
---@param line_object LineObject
---@return SolverMap products
---@return SolverMap ingredients
function solver.get_line_flows(player, factory, line_object)
    if line_object.class == "Floor" then
        local result = line_object.solver_result_cache
        if result and result.status == "solved" then
            return result.products, result.ingredients
        end
    else  ---@cast line_object Line
        if line_object:get_blocker() then return {}, {} end
        local data = generate_line_data(player, factory, line_object)
        return data.products, data.ingredients
    end

    return {}, {}
end

---@class FloorData
---@field id ObjectID
---@field level integer
---@field solver_choice SolverName
---@field line_ids ObjectID[]
---@field gaussian_free_items SimpleItem[]
---@field result_cache FloorResult?
---@field simplex_item_weights SolverMap

---@alias FloorDataMap table<ObjectID, FloorData>
---@alias LineDataMap table<ObjectID, LineData>

--- Generates structured data of the given floor for calculation
---@param player LuaPlayer
---@param factory Factory
---@param floor Floor
---@param machine_requirements table<ObjectID, MachineRequirement>
---@return FloorDataMap
---@return LineDataMap
local function generate_floor_data(player, factory, floor, machine_requirements)
    local free_items = floor.gaussian_free_items
    local floor_data = {
        id = floor.id,
        level = floor.level,
        solver_choice = floor.solver,
        line_ids = {},
        gaussian_free_items = free_items,
        result_cache = floor.solver_result_cache,
        simplex_item_weights = {},
    }  ---@type FloorData

    local floor_data_map = {}  ---@type FloorDataMap
    local line_data_map = {}  ---@type LineDataMap

    for _, item_weight in ipairs(floor.simplex_item_weights) do
        ---@cast item_weight.proto FPItemPrototype
        local item = {
            name = item_weight.proto.name,
            type = item_weight.proto.type,
            quality = item_weight.quality_proto and item_weight.quality_proto.name,
            amount = 0
        }  ---@as SolverItem
        floor_data.simplex_item_weights[structures.pack_item(item)] = item_weight.weight
    end

    for line_object in floor:iterator() do
        if line_object.class == "Floor" then
            local subfloor_floor_map, subfloor_line_map
            subfloor_floor_map, subfloor_line_map = generate_floor_data(player, factory, line_object, machine_requirements)
            if subfloor_floor_map[line_object.id] then table.insert(floor_data.line_ids, line_object.id) end
            for k, v in pairs (subfloor_floor_map) do floor_data_map[k] = v end
            for k, v in pairs (subfloor_line_map) do line_data_map[k] = v end
        else  -- Line
            if line_object:get_blocker() then
                -- A blocked defining recipe disables the entire subtree
                if line_object == floor.first and floor.level > 1 then break end
            else
                local requirement = machine_requirements[line_object.id]
                local fixed_count = line_object.machine.fixed_count
                if not requirement and fixed_count and solver.can_fix_machine_count(line_object) then
                    requirement = {count=fixed_count, from_machine=true}
                end

                table.insert(floor_data.line_ids, line_object.id)
                line_data_map[line_object.id] = generate_line_data(player, factory, line_object, requirement)
            end
        end
    end

    if #floor_data.line_ids > 0 then floor_data_map[floor.id] = floor_data end
    return floor_data_map, line_data_map
end

---@class FactoryData
---@field player_index uint32
---@field factory_id ObjectID
---@field products SolverItem[]
---@field ingredients SolverItem[]
---@field floor_data_map FloorDataMap
---@field line_data_map LineDataMap

--- Returns a table containing all the data needed to run the calculations for the given factory
---@param player LuaPlayer
---@param factory Factory
---@return FactoryData
local function generate_factory_data(player, factory)
    local machine_requirements = resolve_machine_requirements(factory)
    local floor_data_map, line_data_map =
        generate_floor_data(player, factory, factory.top_floor, machine_requirements)

    local products, ingredients = get_factory_items(factory)

    local factory_data = {
        player_index = player.index,
        factory_id = factory.id,
        products = products,
        ingredients = ingredients,
        floor_data_map = floor_data_map,
        line_data_map = line_data_map,
    }  ---@type FactoryData

    return factory_data
end


---@alias SolverItemCategory "products" | "ingredients"

---@param a SimpleItem
---@param b SimpleItem
---@return boolean
local function item_comparator(a, b)
    local a_type, b_type = a.proto.type, b.proto.type
    if a_type < b_type then return false
    elseif a_type > b_type then return true
    elseif a.amount < b.amount then return false
    elseif a.amount > b.amount then return true end
    return false
end

---@param object LineObject
---@param item_category SolverItemCategory
---@param item_results SolverMap
local function update_object_items(object, item_category, item_results)
    local item_list = {}

    for _, item_result in pairs(structures.map.list(item_results)) do
        local item_proto = prototyper.util.find("items", item_result.name, item_result.type)  ---@as FPItemPrototype
        local quality_proto = item_result.quality and prototyper.util.find("qualities", item_result.quality)  ---@as FPQualityPrototype?

        -- Floor items keep their temperature, since they can't be configured from there
        if object.class ~= "Floor" and item_category == "ingredients" and item_proto.base_name then
            item_proto = prototyper.util.find("items", item_proto.base_name, "fluid")  ---@as FPItemPrototype
        end

        if object.class ~= "Floor" or item_proto.type ~= "entity" or item_proto.special then
            table.insert(item_list, SimpleItem.init(object, item_proto, quality_proto, item_result.amount))
        end
    end

    table.sort(item_list, item_comparator)
    object[item_category] = item_list
end

---@param line Line
---@param item_category SolverItemCategory
---@param items FormattedProduct[] | Ingredient[]
local function set_zeroed_items(line, item_category, items)
    local item_list = {}

    ---@cast line.recipe.quality_proto FPQualityPrototype?
    for _, item in pairs(items) do
        local item_proto = prototyper.util.find("items", item.name, item.type)  ---@as FPItemPrototype
        local quality_proto = solver.util.determine_item_quality(line.recipe.quality_proto, item)
        table.insert(item_list, SimpleItem.init(line, item_proto, quality_proto))
    end

    line[item_category] = item_list
end


-- Allocate each floor's targets locally and pass parent requirements to its subfloors
---@param floor Floor
---@param category SolverItemCategory
local function update_item_allocations(floor, category)
    local opposite_category = (category == "products") and "ingredients" or "products"
    local target_flow = {}  ---@type SolverMap
    for _, item in pairs(floor[category]) do
        structures.map.add(target_flow, item, item.required_amount or 0)
    end

    ---@param line_object LineObject
    ---@param item SimpleItem
    ---@return SolverItem
    local function flow_item(line_object, item)
        local name = (line_object.class == "Floor") and item.proto.name
            or line_object.recipe--[[@cast -nil]]:get_name_with_temperature(item.proto)
        local quality = item.quality_proto and item.quality_proto.name
        return {type=item.proto.type, name=name, quality=quality, amount=item.amount}  ---@type SolverItem
    end

    local total_flow = lib.flib.shallow_copy(target_flow)
    for line_object in floor:iterator() do
        for _, item in pairs(line_object[opposite_category]) do
            structures.map.add(total_flow, flow_item(line_object, item))
        end

        if category == "products" and line_object.class == "Line" and line_object.machine.fuel then
            local fuel = line_object.machine.fuel
            ---@cast fuel.proto FPFuelPrototype
            structures.map.add(total_flow, {type=fuel.proto.type, name=fuel:get_name_with_temperature(),
                amount=fuel.amount})
        end
    end

    -- Allocate from the bottom up when several lines produce or consume the same item
    for line_object in floor:iterator(nil, floor:find_last(), "previous") do
        for _, item in pairs(line_object[category]) do
            local flow = flow_item(line_object, item)
            local key = structures.pack_item(flow)
            local supplied = math.min(total_flow[key] or 0, item.amount)
            local desired = math.min(target_flow[key] or 0, supplied)
            item.target_amount = desired
            item.required_amount = supplied
            structures.map.subtract(total_flow, flow, supplied)
            structures.map.subtract(target_flow, flow, desired)
        end
        if line_object.class == "Floor" then update_item_allocations(line_object, category) end
    end
end

---@param items SolverMap
---@param scale_factor number
---@return SolverMap
local function scale_item_map(items, scale_factor)
    local result = {}  ---@type SolverMap
    for key, amount in pairs(items) do
        local scaled_amount = amount * scale_factor
        if scaled_amount ~= 0 then result[key] = scaled_amount end
    end
    return result
end

---@param line_id ObjectID
---@param line_data LineData?
---@param result LineResult?
---@param scale_factor number
---@return number machine_amount
local function update_line(line_id, line_data, result, scale_factor)
    local line = OBJECT_INDEX[line_id]  ---@as Line

    local machine_amount = 0.0
    local crafts_per_second = 0.0

    local product_result = {}  ---@type SolverMap
    local ingredient_result = {}  ---@type SolverMap

    local fuel_amount = 0.0

    if line_data and result then
        -- Update the machine
        machine_amount = scale_factor * result.machine_amount
        crafts_per_second = machine_amount * line_data.crafts_per_second

        product_result = scale_item_map(line_data.products, machine_amount)
        ingredient_result = scale_item_map(line_data.ingredients, machine_amount)

        -- Update the fuel
        if line_data.fuel_item then
            fuel_amount = line_data.fuel_item.amount * machine_amount
            structures.map.subtract(ingredient_result, line_data.fuel_item, fuel_amount)
        end

        structures.map.reduce_items(product_result, ingredient_result, true)
    end

    line.machine.amount = machine_amount
    -- Workaround for recipes with 0 energy
    if line.recipe.proto.energy <= MINIMUM_ENERGY then line.machine.amount = 0 end

    -- Infinite resources use MINIMUM_ENERGY per craft, so rescale the solved count to the actual mining time
    local mining_time = line.recipe.proto.infinite_mining_time
    line.machine.required_yield = mining_time and machine_amount * mining_time / MINIMUM_ENERGY

    line.production_ratio = crafts_per_second
    if line.machine.fuel ~= nil then line.machine.fuel.amount = fuel_amount end

    line.machine_requirement = line_data and line_data.machine_requirement
    line.is_linearly_dependent = nil
    line.is_result_invalid = nil

    if line.production_ratio == 0 then
        set_zeroed_items(line, "products", line.recipe.products)
        set_zeroed_items(line, "ingredients", line.recipe.ingredients)
    else
        update_object_items(line, "products", product_result)
        update_object_items(line, "ingredients", ingredient_result)
    end

    return machine_amount
end

---@param factory_data FactoryData
---@param result_map FloorResultMap
---@param floor_id ObjectID
---@param scale_factor number
---@return integer machine_amount
local function update_floor(factory_data, result_map, floor_id, scale_factor)
    local floor = OBJECT_INDEX[floor_id]  ---@as Floor
    local result = result_map[floor_id]
    local floor_machines = 0

    for line_object in floor:iterator(nil, floor:find_last(), "previous") do
        local line_result = result and result.status == "solved" and result.line_result_map[line_object.id] or nil
        if line_object.class == "Line" then
            local line_data = factory_data.line_data_map[line_object.id]
            local line_machines = update_line(line_object.id, line_data, line_result, scale_factor)
            floor_machines = floor_machines + math.ceil(line_machines - MAGIC_NUMBERS.margin_of_error)
        else  -- Floor
            local blank_result = {
                status = "solved",
                id = line_object.id,
                products = {},
                ingredients = {},
                line_result_map = {}
            }  ---@type FloorResult
            local subfloor_result = result_map[line_object.id] or blank_result
            local subfloor_scale_factor = (line_result and line_result.machine_amount or 0) * scale_factor

            local product_result = scale_item_map(subfloor_result.products, subfloor_scale_factor)
            local ingredient_result = scale_item_map(subfloor_result.ingredients, subfloor_scale_factor)

            update_object_items(line_object, "products", product_result)
            update_object_items(line_object, "ingredients", ingredient_result)

            local subfloor_machines = update_floor(factory_data, result_map, line_object.id, subfloor_scale_factor)
            line_object.machine_amount = subfloor_machines
            floor_machines = floor_machines + subfloor_machines
        end
    end

    floor.is_linearly_dependent = nil
    if result then
        floor.gaussian_free_items = result.gaussian_free_items or floor.gaussian_free_items
        floor.linear_dependence_data = result.linear_dependence_data
        floor.solver_result_cache = result

        if result.linear_dependence_data then
            for line_object in floor:iterator() do
                if result.linear_dependence_data.linearly_dependent_lines[line_object.id] then
                    line_object.is_linearly_dependent = true
                end
            end
        end

        if result.status == "result_invalid" then
            for line_object in floor:iterator() do
                local line_result = result.line_result_map[line_object.id]
                if line_result and line_result.is_invalid then line_object.is_result_invalid = true end
            end
        end

        floor.solver_error = result.status ~= "solved" and result.status or nil
    else
        floor.linear_dependence_data = nil
        floor.solver_result_cache = nil
        floor.solver_error = nil
    end

    return floor_machines
end

---@param factory_data FactoryData
---@param result_map FloorResultMap
local function update_factory(factory_data, result_map)
    local factory = OBJECT_INDEX[factory_data.factory_id]  ---@as Factory

    local top_floor_result = result_map[factory.top_floor.id]
    local product_result = top_floor_result and top_floor_result.products or {}
    local ingredient_result = top_floor_result and top_floor_result.ingredients or {}

    update_floor(factory_data, result_map, factory.top_floor.id, 1)

    if factory.parent then factory.parent.needs_refresh = true end

    update_object_items(factory.top_floor, "products", product_result)
    update_object_items(factory.top_floor, "ingredients", ingredient_result)

    for category, result in pairs{product=product_result, ingredient=ingredient_result} do
        local requested_items = {}  ---@type SolverMap
        for item in factory:iterator({category=category}) do
            item.amount = result[structures.pack_item(item)] or 0
            if item.active then
                -- Machine targets use the calculated net production or consumption
                structures.map.add(requested_items, item, item:get_defined_amount() or item.amount)
            end
        end

        for _, item in pairs(factory.top_floor[category .. "s"]) do
            item.target_amount = math.min(item.amount, requested_items[structures.pack_item(item)] or 0)
            item.required_amount = item.target_amount
        end
    end

    update_item_allocations(factory.top_floor, "products")
    update_item_allocations(factory.top_floor, "ingredients")
end


-- ** TOP LEVEL **
--- Updates the whole factory calculations from top to bottom.
--- Clears the selected floor and its ancestors, plus its descendants when subfloors are folded out.
--- A full cache clear can be requested for changes affecting the entire factory.
---@param player LuaPlayer
---@param factory Factory?
---@param flush_cache boolean?
function solver.update(player, factory, flush_cache)
    factory = factory or lib.context.get(player, "Factory")  ---@as Factory
    local floor = lib.context.get(player, "Floor")--[[@as Floor?]] or factory.top_floor

    -- Early exit
    if not (factory and factory.valid) then return end

    -- Cancel any pending update as it'll be running right now
    if factory.tick_of_solver_update then
        lib.nth_tick.cancel(factory.tick_of_solver_update)
        factory.tick_of_solver_update = nil
    end

    factory.search_index = nil

    -- Clear solver caches
    if flush_cache then
        factory.top_floor:clear_solver_cache("bottom")
    else
        if lib.globals.preferences(player).fold_out_subfloors then
            floor:clear_solver_cache("bottom")
        end
        floor:clear_solver_cache("top")
    end

    local factory_data = generate_factory_data(player, factory)
    local result_map = {}  ---@type FloorResultMap

    ---@param floor_id ObjectID
    local function solve_floor(floor_id)
        -- Recurse the floor tree from the leaves to the top floor (root)
        local floor_data = factory_data.floor_data_map[floor_id]
        if not floor_data then return end
        for _, line_object_id in pairs(floor_data.line_ids) do
            if factory_data.floor_data_map[line_object_id] then
                solve_floor(line_object_id)
            end
        end

        local result = nil
        if floor_data.result_cache then
            result = floor_data.result_cache
        elseif floor_data.solver_choice == "sequential" then
            result = sequential_engine.solve_floor(factory_data, floor_id)
        elseif floor_data.solver_choice == "simplex" then
            result = simplex_engine.solve_floor(factory_data, floor_id)
        elseif floor_data.solver_choice == "gaussian" then
            result = gaussian_engine.solve_floor(factory_data, floor_id)
        end

        if result then
            result_map[floor_id] = result
            if floor_data.level > 1 then  -- no need to do this for the top floor
                generate_line_data_from_result(factory_data, floor_id, result)
            end
        end
    end

    solve_floor(factory.top_floor.id)
    update_factory(factory_data, result_map)
end


-- ** EVENTS **
local listeners = {}  ---@type ListenerDefinitions

listeners.global = {
    update_solver = function(metadata)
        ---@cast metadata UpdateSolverMetadata
        local player = game.get_player(metadata.player_index)  ---@as LuaPlayer
        local factory = OBJECT_INDEX[metadata.factory_id]
        solver.update(player, factory, true)

        -- Scheduled updates run without user interaction, so the interface needs a refresh
        if lib.context.get(player, "Factory") == factory then
            local compact_view = lib.globals.ui_state(player).compact_view
            lib.gui.run_refresh(player, (compact_view) and "compact_factory" or "production")
        end
    end
}

return { listeners }
