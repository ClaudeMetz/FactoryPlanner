---@class UtilityDialogModalData: ModalData
---@field recalculate boolean
---@field required_items ComponentItem[]
---@field factory_index ObjectID[]
---@field productivity_recipes table<string, boolean>

---@alias ComponentItem {name: string, quality: string, required_amount: integer, missing_amount: number}

-- ** LOCAL UTIL **
---@alias UtilityBoxType "components" | "blueprints" | "notes" | "productivity_boni"

-- Adds a box with title and optional scope switch for the given type of utility
---@param player LuaPlayer
---@param modal_elements table
---@param type UtilityBoxType
---@param show_tooltip boolean
---@param show_switch boolean
---@return LuaGuiElement bordered_frame
---@return LuaGuiElement flow_custom
---@return LuaGuiElement? scope_switch
local function add_utility_box(player, modal_elements, type, show_tooltip, show_switch)
    local bordered_frame = modal_elements.content_frame.add{type="frame", direction="vertical",
        style="fp_frame_bordered_stretch"}
    modal_elements[type .. "_box"] = bordered_frame

    local flow_title_bar = bordered_frame.add{type="flow", direction="horizontal"}
    flow_title_bar.style.vertical_align = "center"
    flow_title_bar.style.margin = {2, 0, 4, 0}

    -- Title
    local caption = (show_tooltip) and {"fp.info_label", {"fp.utility_title_".. type}} or {"fp.utility_title_".. type}
    local tooltip = (show_tooltip) and {"fp.utility_title_" .. type .. "_tt"}
    local label_title = flow_title_bar.add{type="label", caption=caption, tooltip=tooltip, style="caption_label"}
    label_title.style.top_margin = -2

    -- Empty flow for custom controls
    flow_title_bar.add{type="empty-widget", style="fflib_horizontal_pusher"}
    local flow_custom = flow_title_bar.add{type="flow"}
    flow_custom.style.right_margin = 12

    -- Scope switch
    local scope_switch  ---@type LuaGuiElement?
    if show_switch then
        local utility_scope = lib.globals.preferences(player).utility_scopes[type--[[@cast -nil]]]
        local switch_state = (utility_scope == "Factory") and "left" or "right"

        ---@class UtilityChangeScopeTags
        ---@field utility_type UtilityBoxType
        local tags = {mod="fp", on_gui_switch_state_changed="utility_change_scope", utility_type=type}
        scope_switch = flow_title_bar.add{type="switch", tags=tags, switch_state=switch_state,
            left_label_caption={"fp.pu_factory", 1}, right_label_caption={"fp.pu_floor", 1}}
    end

    return bordered_frame, flow_custom, scope_switch
end


-- Sums up what the crafting queue will still add to the inventory
---@param player LuaPlayer
---@return table<string, integer>
local function queued_craft_amounts(player)
    local amounts = {}  ---@type table<string, integer>
    if not player.character then return {} end
    for _, entry in pairs(player.crafting_queue or {}) do
        if not entry.prerequisite then  -- prerequisites are transitory, so ignore
            for _, product in pairs(prototypes.recipe[entry.recipe].products) do
                -- Products without a fixed amount are random, so they can't be counted on
                local amount = (product.type == "item") and (product.amount or 0) * entry.count--[[@as integer]] or 0
                if amount > 0 then amounts[product.name] = (amounts[product.name] or 0) + amount end
            end
        end
    end
    return amounts
end


local utility_structures = {}
local SLOT_SIZE = 40
local COMPONENTS_PER_ROW = 8

---@param player LuaPlayer
---@param modal_data UtilityDialogModalData
---@param inventory_only boolean?
function utility_structures.components(player, modal_data, inventory_only)
    local preferences = lib.globals.preferences(player)
    local scope = preferences.utility_scopes.components
    local skip_done = (preferences.done_column == true)
    local modal_elements = modal_data.modal_elements

    if modal_elements.components_box == nil then
        local components_box, custom_flow, scope_switch = add_utility_box(player, modal_elements,
            "components", true, true)
        modal_elements.components_box = components_box
        modal_elements.scope_switch = scope_switch

        ---@param sprite SpritePath
        ---@param action "utility_item_combinator" | "utility_request_items"
        ---@return LuaGuiElement
        local function action_button(sprite, action)
            local button = custom_flow.add{type="sprite-button", sprite=sprite, tags={mod="fp", on_gui_click=action},
                style="fp_sprite-button_rounded_sprite", mouse_button_filter={"left"}}
            button.style.size = 29
            button.style.padding = 0
            return button
        end
        modal_elements.combinator_button = action_button("item/constant-combinator", "utility_item_combinator")
        modal_elements.request_button = action_button("item/logistic-robot", "utility_request_items")

        local table_components = components_box.add{type="table", column_count=2}
        table_components.style.horizontal_spacing = 8
        table_components.style.vertical_spacing = 8

        ---@param type "machine" | "module"
        local function add_component_row(type)
            local label = table_components.add{type="label", caption={"fp.pu_" .. type, 2}, style="semibold_label"}

            local frame = table_components.add{type="frame", style="fp_frame_light_slots"}
            frame.style.width = COMPONENTS_PER_ROW * SLOT_SIZE
            frame.style.minimal_height = SLOT_SIZE
            modal_elements["components_" .. type .. "_table"] = frame.add{type="table",
                column_count=COMPONENTS_PER_ROW, style="filter_slot_table"}
        end

        add_component_row("machine")
        add_component_row("module")
    end

    local relevant_object = lib.context.get(player, scope)
    if scope == "Factory" then relevant_object = relevant_object--[[@as Factory]].top_floor end
    local component_data = relevant_object--[[@as Floor]]:get_component_data(skip_done, nil)

    local any_missing_items = false

    ---@param type "machine" | "module"
    local function refresh_component_table(type)
        local table_components = modal_elements["components_" .. type .. "_table"]
        if not inventory_only then table_components.clear() end

        local main_inventory = player.get_main_inventory()
        local queued_amounts = queued_craft_amounts(player)

        for key, component in pairs(component_data[type .. "s"]) do  ---@cast component ComponentDataSet
            if component.amount > 0 then
                local proto, quality_proto, required_amount = component.proto, component.quality_proto, component.amount
                ---@type ItemIDAndQualityIDPair
                local item_id = {name = proto.name--[[@as string]], quality = quality_proto.name}
                local amount_in_inventory = (main_inventory) and main_inventory.get_item_count(item_id) or 0
                local missing_amount = required_amount - amount_in_inventory

                -- Handcrafting always produces normal quality, so it can't satisfy any other one
                local normal_quality = (quality_proto.name == "normal")
                local amount_queued = (normal_quality) and queued_amounts[proto.name] or 0

                table.insert(modal_data.required_items, {
                    name = proto.name,
                    quality = quality_proto.name,
                    required_amount = required_amount,
                    missing_amount = missing_amount
                })
                if missing_amount > 0 then any_missing_items = true end

                -- Queued crafts count towards the demand, since they'll arrive on their own
                local amount_covered = amount_in_inventory + amount_queued
                local button_style = nil
                if amount_covered == 0 then button_style = "fflib_slot_button_red"
                elseif amount_covered < required_amount then button_style = "fflib_slot_button_yellow"
                else button_style = "fflib_slot_button_green" end

                local title_line = (not quality_proto.always_show) and {"fp.tt_title", proto.localised_name}
                    or {"fp.tt_title_with_note", proto.localised_name, quality_proto.rich_text}
                local breakdown = (amount_queued > 0) and {"fp.components_breakdown_tt", amount_in_inventory, amount_queued} or ""
                local handcraft_line = (normal_quality) and {"fp.components_handcraft_tt"} or ""
                local tooltip = {"", {"fp.components_required_tt", title_line, amount_covered, required_amount},
                    breakdown, handcraft_line}

                if inventory_only then
                    -- Keep the button alive between mouse-down and mouse-up
                    local button = table_components[key]
                    button.secondary_number = amount_covered
                    button.tooltip = tooltip
                    button.style = button_style
                else
                    ---@class UtilityCraftItemsTags
                    ---@field item_name string
                    ---@field quality string
                    ---@field required_amount integer
                    local tags = {mod="fp", on_gui_click="utility_craft_items", item_name=proto.name,
                        quality=quality_proto.name, required_amount=required_amount}
                    table_components.add{type="sprite-button", name=key, tags=tags, sprite=("item/" .. proto.name),
                        number=required_amount, secondary_number=amount_covered,
                        tooltip=tooltip, quality=quality_proto.name, style=button_style,
                        mouse_button_filter={"left-and-right"}}
                end
            end
        end
    end

    modal_data.required_items = {}  -- a flat structure works because there is no overlap between machines and modules
    refresh_component_table("machine")
    refresh_component_table("module")

    local no_items_necessary = {"fp.utility_no_items_necessary", {"fp.pl_" .. scope:lower(), 1}}

    ---@param name "combinator" | "request"
    ---@param enabled boolean
    local function configure_button(name, enabled)
        local button = modal_elements[name .. "_button"]
        button.enabled = enabled
        button.tooltip = (enabled) and {"fp.utility_" .. name .. "_tt"} or no_items_necessary
    end
    configure_button("combinator", next(modal_data.required_items) ~= nil)
    configure_button("request", any_missing_items)
end

---@param player LuaPlayer
---@param modal_data UtilityDialogModalData
function utility_structures.blueprints(player, modal_data)
    local modal_elements = modal_data.modal_elements
    local blueprints_box = add_utility_box(player, modal_elements, "blueprints", true, false)
    blueprints_box.style.margin = {4, 0}
    local flow_blueprints = blueprints_box.add{type="flow", direction="horizontal"}
    flow_blueprints.style.horizontal_spacing = 0

    -- Disable all actions besides transfer (trash is disabled by default)
    local inventory_blueprints = flow_blueprints.add{type="inventory", slots_per_row=MAGIC_NUMBERS.blueprint_limit,
        tags={mod="fp", on_gui_inventory_action="utility_blueprints"}, handle_cursor_split=false,
        handle_open_item=false, handle_open_mod_item=false}

    local factory = lib.context.get(player, "Factory")  ---@as Factory
    -- Let the inventory background draw one empty slot before the button
    inventory_blueprints.style.width = (MAGIC_NUMBERS.blueprint_limit + 1) * SLOT_SIZE
    inventory_blueprints.inventory = factory.blueprints_inventory

    local button_blueprints = flow_blueprints.add{type="sprite-button", sprite="item/blueprint",
        style="slot_button", tags={mod="fp", on_gui_click="utility_item_combinator", blueprint=true},
        tooltip={"fp.utility_create_blueprint"}, enabled=factory.valid, mouse_button_filter={"left"}}
    button_blueprints.style.padding = 3
end

---@param player LuaPlayer
---@param modal_data UtilityDialogModalData
function utility_structures.notes(player, modal_data)
    local utility_box = add_utility_box(player, modal_data.modal_elements, "notes", false, false)

    local notes = lib.context.get(player, "Factory")--[[@as Factory]].notes
    local text_box = utility_box.add{type="text-box", text=notes,
        tags={mod="fp", on_gui_text_changed="factory_notes"}}
    text_box.style.vertically_stretchable = true
    text_box.style.height = 250
    text_box.style.maximal_width = 0  -- remove the default textbox width limit
    text_box.style.horizontally_stretchable = true
    text_box.word_wrap = true
end

---@param floor Floor
---@param force LuaForce
---@param recipes table<string, boolean>
local function collect_productivity_recipes(floor, force, recipes)
    for line in floor:iterator() do
        if line.class == "Floor" then  ---@cast line Floor
            collect_productivity_recipes(line, force, recipes)
        else
            local name = line.recipe:get_productivity_recipe()
            if name and PRODUCTIVITY_RECIPES[name] and not recipes[name] then
                local recipe = force.recipes[name]
                if not recipe or recipe.enabled then recipes[name] = true end
            end
        end
    end
end

---@param player LuaPlayer
---@param modal_data UtilityDialogModalData
function utility_structures.productivity_boni(player, modal_data)
    local current_factory = lib.context.get(player, "Factory")  ---@as Factory
    ---@cast player.force LuaForce
    if not modal_data.modal_elements["productivity_boni_table"] then
        modal_data.productivity_recipes = {}
        collect_productivity_recipes(current_factory.top_floor, player.force, modal_data.productivity_recipes)
        if not next(modal_data.productivity_recipes) then return end

        local boni_box, custom_flow = add_utility_box(player, modal_data.modal_elements,
            "productivity_boni", true, false)
        boni_box.style.top_margin = 4
        custom_flow.style.right_margin = 0

        local attach_factory_products = lib.globals.preferences(player).attach_factory_products
        local factory_names = {}
        modal_data.factory_index = {}  -- used to find the factory later
        for factory in current_factory.parent:iterator() do
            if factory.id ~= current_factory.id then
                local factory_name = factory:tostring(attach_factory_products, true)
                table.insert(factory_names, factory_name)
                table.insert(modal_data.factory_index, factory.id)  -- will match dropdown index
            end
        end
        if #factory_names > 0 then
            local import_button = custom_flow.add{type="sprite-button", sprite="utility/import",
                tooltip={"fp.import_from_tt"}, style="tool_button", mouse_button_filter={"left"},
                tags={mod="fp", on_gui_click="toggle_productivity_import"}}
            import_button.style.size = 24
            import_button.style.padding = 1
            modal_data.modal_elements.import_button = import_button

            local import_section = boni_box.add{type="flow", direction="vertical", visible=false}
            import_section.style.horizontally_stretchable = true
            modal_data.modal_elements.import_section = import_section

            local flow_import = import_section.add{type="flow", direction="horizontal"}
            flow_import.style.vertical_align = "center"
            flow_import.add{type="empty-widget", style="fflib_horizontal_pusher"}
            flow_import.add{type="label", caption={"fp.import_from"}}.style.right_margin = 4

            local dropdown_factory = flow_import.add{type="drop-down", items=factory_names, selected_index=1}
            dropdown_factory.style.maximal_width = 200
            modal_data.modal_elements["factory_dropdown"] = dropdown_factory

            flow_import.add{type="sprite-button", tags={mod="fp", on_gui_click="import_productivity_boni"},
                style="fflib_tool_button_light_green", tooltip={"fp.import_from_tt"},
                sprite="utility/check_mark", mouse_button_filter={"left"}}

            import_section.add{type="line", direction="horizontal"}.style.margin = {4, 0}
        end

        local reset_button = custom_flow.add{type="sprite-button", sprite="utility/reset",
            tooltip={"fp.reset_toggle_tt"}, style="tool_button_red", mouse_button_filter={"left"},
            tags={mod="fp", on_gui_click="reset_productivity_boni"}}
        reset_button.style.size = 24
        reset_button.style.padding = 1

        local bonus_table = boni_box.add{type="table", column_count=3}
        bonus_table.style.column_alignments--[[@cast -nil]][2] = "center"
        bonus_table.style.column_alignments--[[@cast -nil]][3] = "center"
        bonus_table.style.horizontal_spacing = 16
        modal_data.modal_elements["productivity_boni_table"] = bonus_table
    end
    local table = modal_data.modal_elements["productivity_boni_table"]
    table.clear()

    local recipe_header = table.add{type="label", caption={"fp.pu_recipe", 1}, style="bold_label"}
    recipe_header.style.horizontally_stretchable = true
    table.add{type="label", caption={"fp.current"}, style="bold_label"}
    table.add{type="label", caption={"fp.custom"}, style="bold_label"}

    for recipe_name, _ in pairs(PRODUCTIVITY_RECIPES) do
        if modal_data.productivity_recipes[recipe_name] then
            local caption
            if recipe_name == "custom-mining" then
                caption = {"", "[img=fp_mining_productivity]  ", {"fp.mining_recipes"}}
            elseif recipe_name == "custom-research" then
                caption = {"", "[img=fp_research_productivity]  ", {"fp.research_recipes"}}
            else
                caption = {"", "[recipe=" .. recipe_name .. "]  ", prototypes.recipe[recipe_name].localised_name}
            end
            table.add{type="label", caption=caption}.style.horizontally_stretchable = true

            local recipe_productivity = lib.effects.get_recipe_productivity(player.force, recipe_name)
            local percentage = recipe_productivity * 100 / MAGIC_NUMBERS.effect_precision
            table.add{type="label", caption=(("%+d"):format(percentage) .. "%")}

            local current_bonus = current_factory.productivity_boni[recipe_name]  ---@as number
            if current_bonus then current_bonus = current_bonus * 100 / MAGIC_NUMBERS.effect_precision end

            ---@class ProductivityBonusTags
            ---@field recipe_name string
            local tags = {mod="fp", on_gui_text_changed="productivity_bonus", recipe_name=recipe_name}
            local textfield_bonus = table.add{type="textfield", tags=tags, text=current_bonus}
            lib.gui.setup_numeric_textfield(textfield_bonus, true, false)
            textfield_bonus.style.width = 68
            textfield_bonus.style.horizontal_align = "center"
        end
    end
end


---@param player LuaPlayer
---@param tags UtilityChangeScopeTags
---@param event EventData.on_gui_switch_state_changed
local function handle_scope_change(player, tags, event)
    local utility_scope = (event.element.switch_state == "left") and "Factory" or "Floor"
    lib.globals.preferences(player).utility_scopes[tags.utility_type--[[@cast -nil]]] = utility_scope

    local modal_data = lib.globals.modal_data(player)  ---@as UtilityDialogModalData
    utility_structures.components(player, modal_data)
end


---@class UtilityItemCombinatorTags
---@field blueprint boolean?

---@param player LuaPlayer
---@param tags UtilityItemCombinatorTags
---@param event EventData.on_gui_click
local function handle_item_combinator(player, tags, event)
    local modal_data = lib.globals.modal_data(player)  ---@as UtilityDialogModalData
    local preferences = lib.globals.preferences(player)
    local factory = lib.context.get(player, "Factory")  ---@as Factory
    local item_filters = {}

    for _, item in pairs(modal_data.required_items) do
        if event.shift and item.missing_amount <= 0 then goto skip_item end
        table.insert(item_filters, {
            type = "item",
            name = item.name,
            quality = item.quality,
            comparator = "=",
            count = (event.shift) and item.missing_amount or item.required_amount
        })
        ::skip_item::
    end

    local purpose = event.shift and "Missing components" or "Required components"
    local combinator_description = lib.cursor.describe_factory_combinator(player, factory, purpose)

    local metadata
    if tags.blueprint then
        local timescale = preferences.timescale
        local description = {}

        ---@param direction string
        ---@param proto FPItemPrototype
        ---@param amount number
        local function describe_item(direction, proto, amount)
            local precision = MAGIC_NUMBERS.formatting_precision
            local formatted_amount
            if proto.special then
                local unit = lib.is_special_power_item(proto.name) and "W" or "E/m"
                formatted_amount = lib.format.SI_string(amount, unit, precision)
            elseif proto.fixed_unit then
                formatted_amount = lib.format.number(amount, precision)
            else
                local unit = (timescale == 1) and "/s" or "/m"
                formatted_amount = lib.format.number(amount * timescale, precision) .. unit
            end
            local icon = (proto.type == "entity") and "[img=" .. proto.sprite .. "]"
                or "[" .. proto.type .. "=" .. (proto.base_name or proto.name) .. "]"
            local temperature = proto.temperature and " (" .. proto.temperature .. "°C)" or ""
            table.insert(description, direction .. " " .. icon .. temperature .. " " .. formatted_amount)
        end

        local icons = {}  ---@type BlueprintSignalIcon[]
        local described_ingredients = {}  ---@type table<FPItemPrototype, boolean>
        for item in factory:iterator() do
            local proto = item.proto  ---@as FPItemPrototype
            local ingredient = (item.category == "ingredient")
            describe_item(ingredient and "←" or "→", proto, item.amount)
            if ingredient then described_ingredients[proto] = true end
            if #icons < 4 and proto.type ~= "entity" then
                table.insert(icons, {index=#icons + 1, signal={type=proto.type, name=proto.base_name or proto.name}})
            end
        end
        local separate_ingredients = (#description > 0)
        for _, ingredient in ipairs(factory.top_floor.ingredients) do
            if not described_ingredients[ingredient.proto] then
                if separate_ingredients then
                    table.insert(description, "")
                    separate_ingredients = false
                end
                describe_item("←", ingredient.proto--[[@as FPItemPrototype]], ingredient.amount)
            end
        end
        if factory.notes ~= "" then
            if next(description) then table.insert(description, "") end
            table.insert(description, factory.notes)
        end
        metadata = {label=factory.name, icons=icons, description=table.concat(description, "\n")}
    end
    lib.cursor.set_item_combinator(player, item_filters, combinator_description, metadata)

    lib.gui.close_dialog(player, "cancel")
    main_dialog.toggle(player)
end

---@param player LuaPlayer
local function handle_item_request(player, _, _)
    local fly_text = lib.cursor.create_flying_text

    if not player.force.character_logistic_requests then
        fly_text(player, {"fp.utility_logistics_not_researched"})
    elseif player.character == nil then  -- happens when the editor is active for example
        fly_text(player, {"fp.utility_logistics_no_character"})
    else
        local requester_point = player.character.get_requester_point()  ---@cast requester_point -nil
        local new_section = requester_point.add_section()  ---@cast new_section -nil

        local modal_data = lib.globals.modal_data(player)  ---@as UtilityDialogModalData
        local index = 1
        for _, item in pairs(modal_data.required_items) do
            if item.missing_amount <= 0 then goto skip_item end
            new_section.set_slot(index, {
                value = {
                    name = item.name,
                    quality = item.quality,
                    comparator = "="
                },
                min = item.required_amount
            })
            index = index + 1
            ::skip_item::
        end

        fly_text(player, {"fp.utility_logistics_request_set"})
    end
end

-- Collects the recipes producing the given item that the player could craft by hand, in a stable order
---@param player LuaPlayer
---@param item FPItemPrototype
---@return FPRecipePrototype[]
local function handcraftable_recipes(player, item)
    local candidates = {}  ---@type FPRecipePrototype[]
    local force_recipes = player.force--[[@as LuaForce]].recipes

    for recipe_id, _ in pairs(RECIPE_MAPS["produce"][item.category_id][item.id] or {}) do
        local recipe = prototyper.util.find("recipes", recipe_id, nil)  ---@as FPRecipePrototype
        local force_recipe = (not recipe.custom) and force_recipes[recipe.name] or nil
        -- Custom recipes have no actual prototype, so they can't be crafted at all
        if force_recipe and force_recipe.enabled and not force_recipe.prototype.hidden_from_player_crafting then
            table.insert(candidates, recipe)
        end
    end

    table.sort(candidates, function(a, b)
        local a_main = (a.main_product ~= nil and a.main_product.name == item.name)
        local b_main = (b.main_product ~= nil and b.main_product.name == item.name)
        if a_main ~= b_main then return a_main end
        return a.order < b.order
    end)

    return candidates
end

---@param player LuaPlayer
---@param tags UtilityCraftItemsTags
---@param event EventData.on_gui_click
local function handle_item_handcraft(player, tags, event)
    local fly_text = lib.cursor.create_flying_text

    -- Only characters can handcraft (no editor)
    if not player.character then fly_text(player, {"fp.utility_no_character"}); return end

    local main_inventory = player.get_main_inventory()
    if not main_inventory then fly_text(player, {"fp.utility_crafting_no_inventory"}); return end

    local permissions = player.permission_group
    local forbidden = (permissions and not permissions.allows_action(defines.input_action.craft))
    if forbidden then fly_text(player, {"fp.utility_no_crafting"}); return end

    -- Handcrafting can only ever produce normal quality
    if tags.quality ~= "normal" then fly_text(player, {"fp.utility_no_quality_crafting"}); return end

    local amount_to_craft = 1  ---@type integer
    if event.button == defines.mouse_button_type.right then
        amount_to_craft = 5
    elseif event.shift then
        -- Only Shift-click is limited to the remaining demand
        local item_id = {name=tags.item_name, quality="normal"}  ---@type ItemIDAndQualityIDPair
        local outstanding = tags.required_amount - main_inventory.get_item_count(item_id)
            - (queued_craft_amounts(player)[tags.item_name] or 0)
        if outstanding <= 0 then fly_text(player, {"fp.utility_no_demand"}); return end
        amount_to_craft = math.min(outstanding, 2^31 - 1)  -- amounts can get arbitrarily large
    end

    local item = prototyper.util.find("items", tags.item_name, "item")  ---@as FPItemPrototype
    if not item then fly_text(player, {"fp.utility_no_recipes"}); return end
    local candidates = handcraftable_recipes(player, item)
    if not next(candidates) then fly_text(player, {"fp.utility_no_recipes"}); return end

    -- Let the game figure out whether a recipe can actually be crafted, so intermediates work like vanilla
    local crafted_amount = 0
    for _, recipe in ipairs(candidates) do  -- ipairs to actually respect the order they were sorted into
        local started = player.begin_crafting{count=amount_to_craft,
            recipe=recipe.name--[[@as RecipeID]], silent=true}
        crafted_amount, amount_to_craft = crafted_amount + started, amount_to_craft - started
        if amount_to_craft <= 0 then break end
    end

    if crafted_amount == 0 then fly_text(player, {"fp.utility_no_resources"}) end
end

---@param player LuaPlayer
local function handle_inventory_change(player)
    local ui_state = lib.globals.ui_state(player)

    if ui_state.modal_dialog_type == "utility" then
        utility_structures.components(player, ui_state.modal_data--[[@as UtilityDialogModalData]], true)
    end
end


---@param player LuaPlayer
---@param event EventData.on_gui_inventory_action
local function handle_blueprint_inventory_change(player, _, event)
    -- Most actions are disabled, leaving only transfer actions, which are fine
    -- Just need to make sure only blueprints and blueprint books are stored
    local item = event.element.inventory--[[@cast -nil]][event.slot]  ---@as LuaItemStack
    if not item.valid_for_read then return end

    if not item.is_blueprint and not item.is_blueprint_book then
        player.cursor_stack--[[@cast -nil]].swap_stack(item)
        lib.cursor.create_flying_text(player, {"fp.utility_not_blueprint"})
    end
end


---@param player LuaPlayer
local function toggle_productivity_import(player)
    local elements = lib.globals.modal_elements(player)
    local flow = elements.import_section
    flow.visible = not flow.visible
    elements.import_button.toggled = flow.visible
end

---@param player LuaPlayer
local function import_productivity_boni(player, _, _)
    local modal_data = lib.globals.modal_data(player)  ---@as UtilityDialogModalData
    local selected_index = modal_data.modal_elements.factory_dropdown.selected_index
    local factory_id = modal_data.factory_index[selected_index]  ---@as ObjectID
    local export_factory = OBJECT_INDEX[factory_id]  ---@as Factory

    local import_factory = lib.context.get(player, "Factory")  ---@as Factory
    import_factory.productivity_boni = lib.flib.deep_copy(export_factory.productivity_boni)

    toggle_productivity_import(player)
    utility_structures.productivity_boni(player, modal_data)
    modal_data.recalculate = true

    lib.cursor.create_flying_text(player, {"fp.utility_productivity_imported"})
end

---@param player LuaPlayer
local function reset_productivity_boni(player)
    local modal_data = lib.globals.modal_data(player)  ---@as UtilityDialogModalData
    local factory = lib.context.get(player, "Factory")  ---@as Factory
    for name in pairs(modal_data.productivity_recipes) do
        factory.productivity_boni[name] = nil
    end

    utility_structures.productivity_boni(player, modal_data)
    modal_data.recalculate = true
end

---@param player LuaPlayer
---@param tags ProductivityBonusTags
---@param event EventData.on_gui_text_changed
local function handle_productivity_bonus_change(player, tags, event)
    local factory = lib.context.get(player, "Factory")  ---@as Factory
    local bonus = tonumber(event.element.text)  -- nil if invalid or empty
    if bonus then bonus = math.floor(bonus / 100 * MAGIC_NUMBERS.effect_precision + 1e-4) end
    factory.productivity_boni[tags.recipe_name] = bonus
    lib.globals.modal_data(player)--[[@as UtilityDialogModalData]].recalculate = true
end


---@param player LuaPlayer
---@param modal_data UtilityDialogModalData
local function open_utility_dialog(player, modal_data)
    utility_structures.components(player, modal_data)
    utility_structures.productivity_boni(player, modal_data)
    utility_structures.blueprints(player, modal_data)
    utility_structures.notes(player, modal_data)
end

---@param player LuaPlayer
local function close_utility_dialog(player, _)
    local modal_data = lib.globals.modal_data(player)  ---@as UtilityDialogModalData
    if modal_data.recalculate then
        solver.update(player, nil, true)
        lib.gui.run_refresh(player, "production")
    end
end


-- ** EVENTS **
local listeners = {}  ---@type ListenerDefinitions

listeners.gui = {
    on_gui_click = {
        {
            name = "utility_item_combinator",
            timeout = 20,
            handler = handle_item_combinator
        },
        {
            name = "utility_request_items",
            timeout = 20,
            handler = handle_item_request
        },
        {
            name = "utility_craft_items",
            handler = handle_item_handcraft
        },
        {
            name = "toggle_productivity_import",
            handler = toggle_productivity_import
        },
        {
            name = "import_productivity_boni",
            handler = import_productivity_boni
        },
        {
            name = "reset_productivity_boni",
            handler = reset_productivity_boni
        }
    },
    on_gui_switch_state_changed = {
        {
            name = "utility_change_scope",
            handler = handle_scope_change
        }
    },
    on_gui_text_changed = {
        {
            name = "factory_notes",
            handler = function(player, _, event)
                ---@cast event EventData.on_gui_text_changed
                local factory = lib.context.get(player, "Factory")  ---@as Factory
                factory.notes = event.element.text
            end
        },
        {
            name = "productivity_bonus",
            handler = handle_productivity_bonus_change
        }
    },
    on_gui_inventory_action = {
        {
            name = "utility_blueprints",
            handler = handle_blueprint_inventory_change
        }
    }
}  ---@as GUIListenerDefinition

listeners.player = {
    on_player_main_inventory_changed = handle_inventory_change
}

listeners.dialog = {
    dialog = "utility",
    metadata = function(_)
        return {
            caption = {"fp.utilities"}
        }  ---@as ModalDialogSettings
    end,
    open = open_utility_dialog,
    close = close_utility_dialog
}

return { listeners }
