local _cursor = {}

---@alias BlueprintMetadata {label: string, icons: BlueprintSignalIcon[], description: string}

---@param player LuaPlayer
---@param text LocalisedString
function _cursor.create_flying_text(player, text)
    player.create_local_flying_text{text=text, create_at_cursor=true}
end


---@param player LuaPlayer
---@param blueprint_entities BlueprintEntity[]
---@param metadata BlueprintMetadata?
local function set_cursor_blueprint(player, blueprint_entities, metadata)
    local script_inventory = game.create_inventory(1)
    local blank_slot = script_inventory[1]

    blank_slot.set_stack{name="blueprint"}
    blank_slot.set_blueprint_entities(blueprint_entities)

    if metadata then
        blank_slot.label = metadata.label
        if next(metadata.icons) then blank_slot.preview_icons = metadata.icons end
        blank_slot.blueprint_description = metadata.description
    end

    player.clear_cursor()
    player.add_to_clipboard(blank_slot)
    player.activate_paste()
    script_inventory.destroy()
end


---@param proto FPMachinePrototype | FPBeaconPrototype
---@return boolean
function _cursor.can_set_entity(proto)
    local entity_prototype = prototypes.entity[proto.name]
    return not entity_prototype.has_flag("not-blueprintable") and entity_prototype.has_flag("player-creation")
        and proto.built_by_item_name ~= nil
end

---@param player LuaPlayer
---@param line Line
---@param object Machine | Beacon
---@return boolean success
function _cursor.set_entity(player, line, object)
    local entity_prototype = prototypes.entity[object.proto.name]
    if not _cursor.can_set_entity(object.proto--[[@as FPMachinePrototype | FPBeaconPrototype]]) then
        _cursor.create_flying_text(player, {"fp.pipette_failed", entity_prototype.localised_name})
        return false
    end

    local items_list, slot_index = {}, 0
    if object.class == "Beacon" or object:uses_effects() then
        local inventory = defines.inventory[object.proto.prototype_category .. "_modules"]
        for module in object.module_set:iterator() do
            local inventory_list = {}
            for i = 1, module.amount do
                table.insert(inventory_list, {
                    inventory = inventory,
                    stack = slot_index
                })
                slot_index = slot_index + 1
            end

            table.insert(items_list, {
                id = {
                    name = module.proto.name,
                    quality = module.quality_proto.name
                },
                items = {
                    in_inventory = inventory_list
                }
            })
        end
    end

    -- Put item directly into the cursor if it's simple
    if #items_list == 0 and object.proto.prototype_category ~= "crafter" then
        player.cursor_ghost = {
            name = object.proto.built_by_item_name,
            quality = object.quality_proto.name
        }  ---@as ItemIDAndQualityIDPair
    else  -- if it's more complex, it needs a blueprint
        local blueprint_entity = {
            entity_number = 1,
            name = object.proto.name,
            position = {0, 0},
            quality = object.quality_proto.name,
            items = items_list,
            recipe = (object.class == "Machine") and line.recipe.proto.name or nil,
            recipe_quality = object.class == "Machine" and line.recipe.quality_proto and line.recipe.quality_proto.name or nil,
        }
        set_cursor_blueprint(player, {blueprint_entity})
    end

    return true
end


---@param player LuaPlayer
---@param factory Factory
---@param purpose string
---@return string
function _cursor.describe_factory_combinator(player, factory, purpose)
    local attach_products = lib.globals.preferences(player).attach_factory_products
    local name = factory:tostring(attach_products, true)  ---@cast name string
    return (name ~= "") and (name .. "  ·  " .. purpose) or purpose
end


---@param player LuaPlayer
---@param item_filters BlueprintLogisticFilter[]
---@param description string?
---@param metadata BlueprintMetadata?
function _cursor.set_item_combinator(player, item_filters, description, metadata)
    local slot_index = 1
    for _, filter in pairs(item_filters) do
        -- Make sure amounts < 1 are not excluded, and the int32 limit is not exceeded
        filter.count = math.min(math.max(filter.count, 1)--[[@cast -nil]], 2^31 - 1)
        filter.index = slot_index
        slot_index = slot_index + 1
    end

    local blueprint_entity = {
        entity_number = 1,
        name = "constant-combinator",
        player_description = description,
        position = {0, 0},
        control_behavior = {
            sections = {
                sections = {
                    {
                        index = 1,
                        filters = item_filters
                    }
                }
            }
        }
    }

    set_cursor_blueprint(player, {blueprint_entity}, metadata)
end


---@param player LuaPlayer
---@param blueprint_entity BlueprintEntity?
---@param item SimpleItem
local function add_to_item_combinator(player, blueprint_entity, item)
    local timescale = lib.globals.preferences(player).timescale
    local item_signals, filter_matched = {}, false
    local item_proto = item.proto  ---@as FPItemPrototype | FPFuelPrototype
    local item_name = item_proto.base_name or item_proto.name
    local quality = (item.quality_proto) and item.quality_proto.name or "normal"
    local amount = item.amount
    local description

    do
        if not blueprint_entity then goto skip_cursor end
        if blueprint_entity.name ~= "constant-combinator" then goto skip_cursor end

        local control_behavior = blueprint_entity.control_behavior
        if not control_behavior then goto skip_cursor end

        local sections = control_behavior.sections
        if not (sections and sections.sections and #sections.sections == 1) then goto skip_cursor end

        local section = sections--[[@cast -nil]].sections--[[@cast -nil]][1]
        if section--[[@cast -nil]].group then goto skip_cursor end

        description = blueprint_entity.player_description
        for _, filter in pairs(section--[[@cast -nil]].filters or {}) do
            ---@cast filter BlueprintLogisticFilter
            if item_proto.type == (filter.type or "item") and item_name == filter.name
                    and quality == (filter.quality or "normal") then
                filter.count = filter.count + (amount * timescale)  ---@as int32
                filter_matched = true
            end
            table.insert(item_signals, filter)
        end

        ::skip_cursor::
    end

    if not filter_matched then
        table.insert(item_signals, {
            type = item_proto.type,
            name = item_name,
            quality = quality,
            comparator = "=",
            count = math.ceil(amount * timescale - MAGIC_NUMBERS.margin_of_error)
        })
    end

    _cursor.set_item_combinator(player, item_signals, description)
end


---@param player LuaPlayer
---@param blueprint_entity BlueprintEntity
local function update_filtered_blueprint(player, blueprint_entity)
    if not player.cursor_stack_temporary or player.cursor_record then
        set_cursor_blueprint(player, {blueprint_entity})
        return
    end

    -- Edit the temporary blueprint in place to keep its preview rotation
    local cursor = player.cursor_stack  ---@cast cursor -nil
    cursor.set_blueprint_entities({blueprint_entity}, false)

    -- Adding a blueprint to the clipboard consumes the supplied stack
    local inventory = game.create_inventory(1)
    inventory[1].set_stack(cursor)
    player.add_to_clipboard(inventory[1])
    inventory.destroy()
end


---@param player LuaPlayer
---@param cursor_entity CursorEntityData
---@param item_proto FPItemPrototype | FPFuelPrototype
local function filter_inserter(player, cursor_entity, item_proto)
    local entity_proto = (cursor_entity.type == "entity") and cursor_entity.entity
        or prototypes.entity[cursor_entity.entity--[[@cast -nil]].name]  ---@as LuaEntityPrototype

    if item_proto.type ~= "item" then
        local message = {"fp.entity_wrong_type", entity_proto.localised_name, item_proto.localised_name}
        _cursor.create_flying_text(player, message--[[@as LocalisedString]])
        return
    elseif (entity_proto.filter_count or 0) == 0 then
        local message = {"fp.entity_has_no_filters", entity_proto.localised_name}
        _cursor.create_flying_text(player, message--[[@as LocalisedString]])
        return
    end

    local new_filter = {
        index = 1,
        name = item_proto.name,
        quality = "normal",
        comparator = "="
    }

    if cursor_entity.type == "blueprint" then
        local blueprint_entity = cursor_entity.entity  ---@as BlueprintEntity
        blueprint_entity.filters = blueprint_entity.filters or {}
        blueprint_entity.use_filters = true

        local filter_count = #blueprint_entity.filters
        if filter_count == entity_proto.filter_count then
            local message = {"fp.entity_filter_limit_reached", entity_proto.localised_name}
            _cursor.create_flying_text(player, message--[[@as LocalisedString]])
        else
            -- Silently drop any duplicates
            for _, filter in pairs(blueprint_entity.filters) do
                if filter.name == item_proto.name then return end
            end

            new_filter.index = filter_count + 1
            table.insert(blueprint_entity.filters, new_filter)
            update_filtered_blueprint(player, blueprint_entity)
        end
    else
        set_cursor_blueprint(player, {
            {
                entity_number = 1,
                name = entity_proto.name,
                position = {0, 0},
                quality = cursor_entity.quality,
                use_filters = true,
                filters = { new_filter }
            }
        })
    end
end

---@param player LuaPlayer
---@param cursor_entity CursorEntityData
---@param item_proto FPItemPrototype | FPFuelPrototype
local function filter_splitter(player, cursor_entity, item_proto)
    local entity_proto = (cursor_entity.type == "entity") and cursor_entity.entity
        or prototypes.entity[cursor_entity.entity--[[@cast -nil]].name]  ---@as LuaEntityPrototype

    if item_proto.type ~= "item" then
        local message = {"fp.entity_wrong_type", entity_proto.localised_name, item_proto.localised_name}
        _cursor.create_flying_text(player, message--[[@as LocalisedString]])
        return
    end

    local new_filter = {
        index = 1,
        name = item_proto.name,
        quality = "normal",
        comparator = "="
    }

    if cursor_entity.type == "blueprint" then
        local blueprint_entity = cursor_entity.entity  ---@as BlueprintEntity
        blueprint_entity.filter = new_filter
        update_filtered_blueprint(player, blueprint_entity)
    else
        set_cursor_blueprint(player, {
            {
                entity_number = 1,
                name = entity_proto.name,
                position = {0, 0},
                quality = cursor_entity.quality,
                filter = new_filter
            }
        })
    end
end

---@param player LuaPlayer
---@param cursor_entity CursorEntityData
---@param item_proto FPItemPrototype | FPFuelPrototype
local function filter_mining_drill(player, cursor_entity, item_proto)
    local entity_proto = (cursor_entity.type == "entity") and cursor_entity.entity
        or prototypes.entity[cursor_entity.entity--[[@cast -nil]].name]  ---@as LuaEntityPrototype

    local entity_equivalent = prototypes.entity[item_proto.name]
    if not entity_equivalent then
        local message = {"fp.item_no_equivalent_entity", item_proto.localised_name, {"fp.resource"}}
        _cursor.create_flying_text(player, message--[[@as LocalisedString]])
        return
    elseif entity_equivalent.type ~= "resource" then
        local message = {"fp.entity_wrong_type", entity_proto.localised_name, item_proto.localised_name}
        _cursor.create_flying_text(player, message--[[@as LocalisedString]])
        return
    elseif (entity_proto.filter_count or 0) == 0 then
        local message = {"fp.entity_has_no_filters", entity_proto.localised_name}
        _cursor.create_flying_text(player, message--[[@as LocalisedString]])
        return
    end

    local new_filter = {
        index = 1,
        name = entity_equivalent.name
    }

    if cursor_entity.type == "blueprint" then
        local blueprint_entity = cursor_entity.entity  ---@as BlueprintEntity
        blueprint_entity.filter = blueprint_entity.filter or {}
        blueprint_entity.filter.filters = blueprint_entity.filter.filters or {}

        local filter_count = #blueprint_entity.filter.filters
        if filter_count == entity_proto.filter_count then
            local message = {"fp.entity_filter_limit_reached", entity_proto.localised_name}
            _cursor.create_flying_text(player, message--[[@as LocalisedString]])
        else
            -- Silently drop any duplicates
            for _, filter in pairs(blueprint_entity.filter.filters) do
                if filter.name == entity_equivalent.name then return end
            end

            new_filter.index = filter_count + 1
            table.insert(blueprint_entity.filter.filters, new_filter)
            update_filtered_blueprint(player, blueprint_entity)
        end
    else
        set_cursor_blueprint(player, {
            {
                entity_number = 1,
                name = entity_proto.name,
                position = {0, 0},
                quality = cursor_entity.quality,
                filter = { filters = { new_filter } }
            }
        })
    end
end

---@param player LuaPlayer
---@param cursor_entity CursorEntityData
---@param item_proto FPItemPrototype | FPFuelPrototype
local function filter_asteroid_collector(player, cursor_entity, item_proto)
    local entity_proto = (cursor_entity.type == "entity") and cursor_entity.entity
        or prototypes.entity[cursor_entity.entity--[[@cast -nil]].name]  ---@as LuaEntityPrototype

    local entity_equivalent = prototypes.asteroid_chunk[item_proto.name]
    if not entity_equivalent then
        local message = {"fp.item_no_equivalent_entity", item_proto.localised_name, {"fp.asteroid"}}
        _cursor.create_flying_text(player, message--[[@as LocalisedString]])
        return
    end

    local new_filter = {
        index = 1,
        name = entity_equivalent.name
    }

    if cursor_entity.type == "blueprint" then
        local blueprint_entity = cursor_entity.entity  ---@as BlueprintEntity
        blueprint_entity["chunk-filter"] = blueprint_entity["chunk-filter"] or {}

        local filter_count = #blueprint_entity["chunk-filter"]
        if filter_count == entity_proto.filter_count then
            local message = {"fp.entity_filter_limit_reached", entity_proto.localised_name}
            _cursor.create_flying_text(player, message--[[@as LocalisedString]])
        else
            -- Silently drop any duplicates
            for _, filter in pairs(blueprint_entity["chunk-filter"]) do
                if filter.name == entity_equivalent.name then return end
            end

            new_filter.index = filter_count + 1
            table.insert(blueprint_entity["chunk-filter"], new_filter)
            update_filtered_blueprint(player, blueprint_entity)
        end
    else
        set_cursor_blueprint(player, {
            {
                entity_number = 1,
                name = entity_proto.name,
                position = {0, 0},
                quality = cursor_entity.quality,
                ["chunk-filter"] = { new_filter }
            }
        })
    end
end

---@param player LuaPlayer
---@param cursor_entity CursorEntityData
---@param item_proto FPItemPrototype | FPFuelPrototype
local function filter_pump(player, cursor_entity, item_proto)
    local entity_proto = (cursor_entity.type == "entity") and cursor_entity.entity
        or prototypes.entity[cursor_entity.entity--[[@cast -nil]].name]  ---@as LuaEntityPrototype

    if item_proto.type ~= "fluid" then
        local message ={"fp.entity_wrong_type", entity_proto.localised_name, item_proto.localised_name}
        _cursor.create_flying_text(player, message--[[@as LocalisedString]])
        return
    end

    local new_filter = item_proto.base_name or item_proto.name

    if cursor_entity.type == "blueprint" then
        local blueprint_entity = cursor_entity.entity  ---@as BlueprintEntity
        blueprint_entity.fluid_filter = new_filter
        update_filtered_blueprint(player, blueprint_entity)
    else
        set_cursor_blueprint(player, {
            {
                entity_number = 1,
                name = entity_proto.name,
                position = {0, 0},
                quality = cursor_entity.quality,
                fluid_filter = new_filter
            }
        })
    end
end



---@param player LuaPlayer
---@return LuaItemPrototype?
---@return LuaQualityPrototype?
function _cursor.parse_cursor_item(player)
    if player.is_cursor_empty() then return nil end
    local cursor = player.cursor_stack  ---@cast cursor -nil

    local valid_for_read, cursor_ghost = cursor.valid_for_read, player.cursor_ghost  ---@as ItemIDAndQualityIDPair
    local prototype = (valid_for_read) and cursor.prototype or cursor_ghost.name  ---@as LuaItemPrototype
    local quality = valid_for_read and cursor.quality or cursor_ghost.quality  ---@as LuaQualityPrototype

    return prototype, quality
end

---@alias CursorEntityType "none" | "blueprint" | "entity"
---@alias CursorEntity BlueprintEntity | LuaEntityPrototype
---@alias CursorEntityData { type: CursorEntityType, entity: CursorEntity?, quality: string? }

---@param player LuaPlayer
---@return CursorEntityData cursor_entity
local function parse_cursor_entity(player)
    local no_entity = {type="none", entity=nil, quality=nil}

    local cursor = player.cursor_stack
    local record = player.cursor_record
    if record and (record.type ~= "blueprint" or record.is_preview) then return no_entity end

    local blueprint = record or (cursor and cursor.is_blueprint and cursor)
    if blueprint then
        local entities = blueprint.get_blueprint_entities()
        local entity = (entities and #entities == 1) and entities[1] or nil
        if not entity then return no_entity end
        return {type="blueprint", entity=entity, quality=entity.quality}
    end

    local stack = (cursor and cursor.valid_for_read) and cursor or nil
    local ghost = player.cursor_ghost
    local prototype = stack and stack.prototype or ghost and ghost.name
    local place_result = prototype and prototype.place_result
    if not place_result then return no_entity end

    local quality = stack and stack.quality or ghost and ghost.quality
    return {type="entity", entity=place_result, quality=quality and quality.name}
end

---@param player LuaPlayer
---@param item_proto FPItemPrototype | FPFuelPrototype
function _cursor.filter_entity(player, item_proto)
    local cursor_entity = parse_cursor_entity(player)
    if cursor_entity.type == "none" then
        _cursor.create_flying_text(player, {"fp.no_filterable_cursor"})
        return
    end
    local entity_proto  ---@type LuaEntityPrototype

    if cursor_entity.type == "entity" then
        ---@cast cursor_entity.entity LuaEntityPrototype
        entity_proto = cursor_entity.entity
    elseif cursor_entity.type == "blueprint" then
        ---@cast cursor_entity.entity BlueprintEntity
        entity_proto = prototypes.entity[cursor_entity.entity.name]
    end  ---@cast entity_proto -nil

    local type = entity_proto.type
    if type == "inserter" or type == "loader" or type == "loader-1x1" then
        filter_inserter(player, cursor_entity, item_proto)
    elseif type == "splitter" or type == "lane-splitter" then
        filter_splitter(player, cursor_entity, item_proto)
    elseif type == "mining-drill" then
        filter_mining_drill(player, cursor_entity, item_proto)
    elseif type == "asteroid-collector" then
        filter_asteroid_collector(player, cursor_entity, item_proto)
    elseif type == "pump" then
        filter_pump(player, cursor_entity, item_proto)
    else
        _cursor.create_flying_text(player, {"fp.no_filterable_cursor"})
    end
end

---@param player LuaPlayer
---@param item SimpleItem
function _cursor.pipette_item(player, item)
    local item_proto = item.proto  ---@as FPItemPrototype | FPFuelPrototype
    local name = item_proto.base_name or item_proto.name
    local prototype = (item_proto.type == "item") and prototypes.item[name]
        or (item_proto.type == "fluid") and prototypes.fluid[name] or nil
    if not prototype then return end

    local quality = (item.quality_proto) and item.quality_proto.name or "normal"
    player.pipette(prototype, quality, true)
end

---@param player LuaPlayer
---@param item SimpleItem
function _cursor.put_into_combinator(player, item)
    local cursor_entity = parse_cursor_entity(player)

    local blueprint_entity = (cursor_entity.type == "blueprint") and cursor_entity.entity or nil
    add_to_item_combinator(player, blueprint_entity--[[@as BlueprintEntity?]], item)
end

return _cursor
