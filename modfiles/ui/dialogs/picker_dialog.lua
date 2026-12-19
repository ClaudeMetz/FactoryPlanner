local FactoryItem = require("backend.data.FactoryItem")
local SimpleItem = require("backend.data.SimpleItem")

local GROUP_MAX_ROWS = 3

---@class PickerDialogModalData: ModalData
---@field item_id ObjectID?
---@field item_category ItemCategory
---@field create_factory boolean?
---@field item FactoryItem?
---@field timescale Timescale
---@field belts_or_lanes BeltsOrLanes
---@field amount_defined_by ItemDefinitionType
---@field item_proto FPItemPrototype?
---@field belt_proto FPBeltPrototype?
---@field quality_proto FPQualityPrototype?
---@field quality_blacklist table<string, true>
---@field quality_callback fun()
---@field belt_stack integer
---@field selected_group_id integer?

-- ** ITEM PICKER **
---@param modal_data PickerDialogModalData
---@param new_group_id integer
local function select_item_group(modal_data, new_group_id)
    modal_data.selected_group_id = new_group_id

    for group_id, group_elements in pairs(modal_data.modal_elements.groups) do
        local selected_group = (group_id == new_group_id)
        group_elements.button.toggled = selected_group
        group_elements.scroll_pane.visible = selected_group
    end
end

---@param player LuaPlayer
---@param search_term string
local function apply_item_filter(player, search_term)
    local modal_data = lib.globals.modal_data(player)  ---@as PickerDialogModalData
    local modal_elements = modal_data.modal_elements
    local show_unresearched = lib.globals.preferences(player).show_unresearched_items

    -- Groups are indexed continuously, so using ipairs here is fine
    local first_visible_group_id = nil
    for group_id, group in ipairs(modal_elements.groups) do
        local any_item_visible = false

        for _, subgroup_table in pairs(group.subgroup_tables) do
            for item_data, element in pairs(subgroup_table) do
                local matches_search = (search_term == item_data.name)
                    or (string.find(item_data.translated_name, search_term, 1, true) ~= nil)
                local visible = matches_search and (show_unresearched or item_data.unlocked)

                element.visible = visible
                any_item_visible = any_item_visible or visible
            end
        end

        group.button.visible = any_item_visible
        first_visible_group_id = first_visible_group_id or ((any_item_visible) and group_id or nil)
    end

    local any_result_found = (first_visible_group_id ~= nil)
    modal_elements.warning_label.visible = not any_result_found
    modal_elements.filter_frame.visible = any_result_found

    if first_visible_group_id ~= nil then
        local selected_group_id = modal_data.selected_group_id
        local is_selected_group_visible = modal_elements.groups[selected_group_id].button.visible
        local group_id_to_select = is_selected_group_visible and selected_group_id or first_visible_group_id
        select_item_group(modal_data, group_id_to_select)
    end
end

---@param parent_flow LuaGuiElement
---@param player LuaPlayer
---@param selected_group_name string?
local function add_item_picker(parent_flow, player, selected_group_name)
    local player_table = lib.globals.player_table(player)
    local modal_data = player_table.ui_state.modal_data  ---@as PickerDialogModalData
    local modal_elements = modal_data.modal_elements
    local translations = player_table.search_translations
    -- Share prototype queries across items and custom recipes; buttons retain the results for this dialog
    local unlock_cache = {}  ---@type PrototypeUnlockCache
    local force = player.force  ---@as LuaForce

    local label_warning = parent_flow.add{type="label", caption={"fp.error_message", {"fp.no_item_found"}}}
    label_warning.style.font = "heading-2"
    label_warning.style.margin = 12
    label_warning.visible = false  -- There can't be a warning upon first opening of the dialog
    modal_elements["warning_label"] = label_warning

    -- Item picker (optimized for performance, so not everything is done in the obvious way)
    local groups_per_row, items_per_row = 6, 10
    local tabs_width = 71 * groups_per_row

    -- Adjusted when this is actually supposed to scroll
    local scroll_pane_groups = parent_flow.add{type="scroll-pane", style="fp_scroll-pane_group_tabs",
        horizontal_scroll_policy="never"}
    scroll_pane_groups.style.width = tabs_width
    scroll_pane_groups.style.maximal_height = GROUP_MAX_ROWS * 76

    local table_item_groups = scroll_pane_groups.add{type="table", column_count=groups_per_row}
    table_item_groups.style.width = tabs_width
    table_item_groups.style.horizontal_spacing = 0
    table_item_groups.style.vertical_spacing = 0

    local frame_filters = parent_flow.add{type="frame", style="filter_frame"}
    modal_elements["filter_frame"] = frame_filters

    if QUALITY_ENABLED then
        local subfooter = parent_flow.add{type = "frame", style = "subfooter_frame"}
        subfooter.style.horizontally_stretchable = true

        quality_selector.add_flow(subfooter, modal_data)
    end

    local group_id_cache, group_flow_cache, subgroup_table_cache = {}, {}, {}
    modal_elements.groups = {}

    local existing_items = {}  ---@type table<SolverItemKey, ItemCategory>
    if not modal_data.create_factory then  -- check if this is for a new factory or not
        local factory = lib.context.get(player, "Factory")  ---@as Factory
        for item in factory:iterator() do
            existing_items[solver.util.pack_item(item)] = item.category
        end
    end

    local current_item_rows, max_item_rows = 0, 0
    local current_items_in_table_count = 0
    for _, item_proto in ipairs(SORTED_ITEMS[modal_data.item_category]) do
        local group_name = item_proto.group.name
        local group_id = group_id_cache[group_name]
        local flow_subgroups  ---@type LuaGuiElement
        local subgroup_tables  ---@type table<string, table<SubgroupKey, LuaGuiElement>>

        if group_id == nil then
            local cache_count = table_size(group_id_cache) + 1
            group_id_cache[group_name] = cache_count
            group_id = cache_count

            ---@class SelectPickerItemGroupTags
            ---@field group_id integer
            local tags = {mod="fp", on_gui_click="select_picker_item_group", group_id=group_id}
            local button_group = table_item_groups.add{type="sprite-button", tags=tags,
                sprite=("item-group/" .. group_name), style="fp_sprite-button_group_tab",
                tooltip=item_proto.group.localised_name, mouse_button_filter={"left"}}

            -- This only exists when button_group also exists
            local scroll_pane_subgroups = frame_filters.add{type="scroll-pane", style="shallow_scroll_pane"}
            scroll_pane_subgroups.style.vertically_stretchable = true

            local frame_subgroups = scroll_pane_subgroups.add{type="frame", style="slot_button_deep_frame"}
            frame_subgroups.style.vertically_stretchable = true

            -- This flow is only really needed to set the correct vertical spacing
            flow_subgroups = frame_subgroups.add{type="flow", name="flow_group", direction="vertical"}
            flow_subgroups.style.vertical_spacing = 0
            group_flow_cache[group_id] = flow_subgroups

            modal_elements.groups[group_id] = {
                name = group_name,
                button = button_group,
                frame = frame_subgroups,
                scroll_pane = scroll_pane_subgroups,
                subgroup_tables = {}
            }
            subgroup_tables = modal_elements.groups[group_id].subgroup_tables

            -- Catch up on adding the last item flow's row count
            current_item_rows = current_item_rows + math.ceil(current_items_in_table_count / items_per_row)
            current_items_in_table_count = 0

            max_item_rows = math.max(current_item_rows, max_item_rows)
            current_item_rows = 0
        else
            flow_subgroups = group_flow_cache[group_id]
            subgroup_tables = modal_elements.groups[group_id].subgroup_tables
        end
        ---@cast flow_subgroups -nil

        local subgroup_name = item_proto.subgroup.name
        local subgroup_key = group_name .. "/" .. subgroup_name
        local table_subgroup = subgroup_table_cache[subgroup_key]
        local subgroup_table = nil

        if table_subgroup == nil then
            table_subgroup = flow_subgroups.add{type="table", column_count=items_per_row,
                style="filter_slot_table"}
            table_subgroup.style.horizontally_stretchable = true
            subgroup_table_cache[subgroup_key] = table_subgroup

            subgroup_tables[subgroup_name] = {}
            subgroup_table = subgroup_tables[subgroup_name]

            current_item_rows = current_item_rows + math.ceil(current_items_in_table_count / items_per_row)
            current_items_in_table_count = 0
        else
            subgroup_table = subgroup_tables[subgroup_name]
        end

        current_items_in_table_count = current_items_in_table_count + 1

        local item_name = item_proto.name
        local quality = modal_data.quality_proto and modal_data.quality_proto.name
        local item = {name=item_name, type=item_proto.type, quality=quality, amount=0}  ---@type SolverItem
        local existing_category = existing_items[solver.util.pack_item(item)]
        local existing_quality = {}  ---@type table<string, true>

        for _, quality_proto in ipairs(storage.prototypes.qualities) do
            item.quality = quality_proto.name
            existing_quality[quality_proto.name] = existing_items[solver.util.pack_item(item)] ~= nil or nil
        end

        local name = (item_proto.temperature) and item_proto.base_name or item_name
        local elem_tooltip = (item_proto.type ~= "entity") and {type=item_proto.type, name=name} or nil
        local unlocked = lib.availability.is_item_unlocked(force, item_proto, modal_data.item_category, unlock_cache)
        local button_style = "fflib_slot_button_default"
        local status_tooltip = nil  ---@type LocalisedString?
        local enabled = not existing_category or (QUALITY_ENABLED and item_proto.type == "item")
        if existing_category or next(existing_quality) then
            button_style = "fflib_slot_button_blue"
            status_tooltip = existing_category and {"fp.picker_already_selected_" .. existing_category}
        elseif not unlocked then
            button_style = "fflib_slot_button_red"
            status_tooltip = {"fp.picker_unresearched_tt"}
        end

        local tooltip = item_proto.tooltip  ---@type LocalisedString?
        if status_tooltip then
            tooltip = {"", item_proto.tooltip or "", (item_proto.tooltip) and "\n\n" or "", status_tooltip}
        end

        ---@class SelectPickerItemTags: Tags
        ---@field item_id integer
        ---@field category_id integer
        ---@field quality string?
        ---@field enabled boolean
        ---@field existing_category ItemCategory?
        ---@field existing_quality table<string, true>
        local tags = {mod="fp", on_gui_click="select_picker_item", item_id=item_proto.id, category_id=item_proto.category_id,
            quality=quality, enabled=enabled, existing_category=existing_category, existing_quality=existing_quality,
            flags={cursor=(item_proto.type ~= "entity"), factoriopedia=(lib.get_factoriopedia_proto(item_proto) ~= nil)}}
        local button_item = table_subgroup.add{type="sprite-button", tags=tags, sprite=item_proto.sprite,
            style=button_style, elem_tooltip=elem_tooltip,
            mouse_button_filter={DEVELOPER_MODE and "left-and-right" or "left"}}
        button_item.tooltip = tooltip

        local translated_name = (translations) and translations[item_proto.type][item_name] or item_name

        ---@class SubgroupKey
        ---@field name string
        ---@field translated_name string
        ---@field unlocked boolean
        local subgroup_key = {name=item_name, translated_name=translated_name, unlocked=unlocked}
        subgroup_table[subgroup_key] = button_item
    end

    -- Catch up on addding the last item flow and groups row counts
    current_item_rows = current_item_rows + math.ceil(current_items_in_table_count / items_per_row)
    max_item_rows = math.max(current_item_rows, max_item_rows)
    frame_filters.style.natural_height = max_item_rows * 40 + (2*12)

    -- Narrow the tabs down when they scroll, so the scrollbar lines up
    local group_rows = math.ceil(#modal_elements.groups / groups_per_row)
    if group_rows > GROUP_MAX_ROWS then
        local scrolling_width = items_per_row * 40 + 12
        scroll_pane_groups.style = "fp_scroll-pane_group_tabs_scrolling"
        local scroll_pane_style = scroll_pane_groups.style  ---@as LuaStyle
        scroll_pane_style.width = scrolling_width
        scroll_pane_style.maximal_height = GROUP_MAX_ROWS * 76
        table_item_groups.style.width = scrolling_width
    end

    -- Select the previously selected item group if possible
    local group_to_select = (selected_group_name and group_id_cache[selected_group_name])
        or player_table.ui_state.last_selected_picker_group
    if group_to_select == nil or modal_elements.groups[group_to_select] == nil then group_to_select = 1 end
    select_item_group(modal_data, group_to_select)
end


-- ** PICKER DIALOG **
---@param modal_data PickerDialogModalData
local function set_appropriate_focus(modal_data)
    if modal_data.amount_defined_by == "machines" then
        lib.gui.select_all(modal_data.modal_elements["machine_count_textfield"])
    elseif modal_data.amount_defined_by == "amount" then
        lib.gui.select_all(modal_data.modal_elements["item_amount_textfield"])
    else  -- "belts"
        lib.gui.select_all(modal_data.modal_elements["belt_amount_textfield"])
    end
end

---@param modal_data PickerDialogModalData
local function refresh_definition_controls(modal_data)
    local modal_elements = modal_data.modal_elements
    local machines = (modal_data.amount_defined_by == "machines")
    local belts = (modal_data.belt_proto ~= nil)

    modal_elements.item_amount_textfield.enabled = not machines and not belts
    modal_elements.belt_choice_button.enabled = not machines
        and modal_data.item_proto ~= nil and modal_data.item_proto.type == "item"
    modal_elements.belt_amount_textfield.enabled = not machines and belts
    modal_elements.belt_stack_dropdown.enabled = not machines and belts
    modal_elements.machine_count_textfield.enabled = machines
end

-- Synchronizes the amount fields when a belt is selected
---@param modal_data PickerDialogModalData
local function sync_amounts(modal_data)
    local modal_elements = modal_data.modal_elements

    local belt_amount = lib.gui.parse_expression_field(modal_elements.belt_amount_textfield, true)
    if belt_amount == nil then
        modal_elements.item_amount_textfield.text = ""
    else
        local belt_proto = modal_data.belt_proto  ---@cast belt_proto -nil
        local throughput = belt_proto.throughput * ((modal_data.belts_or_lanes == "belts") and 1 or 0.5)
        local item_amount = belt_amount * throughput * modal_data.timescale * modal_data.belt_stack
        modal_elements.item_amount_textfield.text = lib.format.number(item_amount, 6)
    end
end

---@param modal_data PickerDialogModalData
---@param belt_proto FPBeltPrototype?
local function set_belt_proto(modal_data, belt_proto)
    modal_data.belt_proto = belt_proto

    local modal_elements = modal_data.modal_elements
    if modal_data.amount_defined_by ~= "machines" then
        modal_data.amount_defined_by = (belt_proto ~= nil) and "belts" or "amount"
    end

    if belt_proto == nil then
        modal_elements.belt_choice_button.elem_value = nil
        modal_elements.belt_amount_textfield.text = ""
    else
        -- Might double set the choice button, but it doesn't matter
        modal_elements.belt_choice_button.elem_value = belt_proto.name

        local item_amount = lib.gui.parse_expression_field(modal_elements.item_amount_textfield, true)
        if item_amount ~= nil then
            local throughput = belt_proto.throughput * ((modal_data.belts_or_lanes == "belts") and 1 or 0.5)
            local belt_amount = item_amount / throughput / modal_data.timescale / modal_data.belt_stack
            modal_elements.belt_amount_textfield.text = lib.format.number(belt_amount, 6)
        end
        sync_amounts(modal_data)
    end
end

---@param modal_data PickerDialogModalData
---@param item_proto FPItemPrototype?
local function set_item_proto(modal_data, item_proto)
    local modal_elements = modal_data.modal_elements
    modal_data.item_proto = item_proto

    local item_choice_button = modal_elements.item_choice_button
    item_choice_button.sprite = (item_proto) and item_proto.sprite or nil
    item_choice_button.set_tag("flags", {cursor=(item_proto ~= nil and item_proto.type ~= "entity"),
        factoriopedia=(item_proto ~= nil and lib.get_factoriopedia_proto(item_proto) ~= nil)})

    if item_proto then
        local name = (item_proto.temperature) and item_proto.base_name or item_proto.name
        item_choice_button.elem_tooltip = (item_proto.type ~= "entity") and {type=item_proto.type, name=name} or nil
        item_choice_button.tooltip = item_proto.tooltip
    else
        item_choice_button.elem_tooltip = nil
        item_choice_button.tooltip = nil
    end

    -- Disable definition by belt for non-items
    local is_item = (item_proto and item_proto.type == "item") or false
    if not is_item then set_belt_proto(modal_data, nil) end
end

---@param modal_data PickerDialogModalData
local function update_dialog_submit_button(modal_data)
    local modal_elements = modal_data.modal_elements
    local item_amount = lib.gui.parse_expression_field(modal_elements.item_amount_textfield, true)

    local message  ---@type LocalisedString
    if not modal_data.item_proto then
        message = {"fp.picker_issue_select_item"}
    elseif modal_elements.quality_buttons and modal_data.item_proto.type == "item" and not modal_data.quality_proto then
        message = {"fp.picker_issue_select_quality"}
    elseif modal_elements.machine_count_checkbox.state then
        local machine_count = lib.gui.parse_expression_field(modal_elements.machine_count_textfield, true)
        if machine_count == nil then message = {"fp.picker_issue_enter_machine_count"} end
    elseif item_amount == nil then
        -- The item amount will be filled even if the item is defined_by ~= "amount"
        message = {"fp.picker_issue_enter_amount"}
    end

    modal_dialog.set_submit_button_state(modal_elements, (message == nil), message)
end


---@param parent_flow LuaGuiElement
---@param modal_data PickerDialogModalData
---@param item FactoryItem?
local function add_item_pane(parent_flow, modal_data, item)
    local function create_flow()
        local flow = parent_flow.add{type="flow", direction="horizontal"}
        flow.style.vertical_align = "center"
        flow.style.horizontal_spacing = 8
        flow.style.bottom_margin = 6
        return flow
    end

    local modal_elements = modal_data.modal_elements
    local defined_by = (item) and item.definition.type or "amount"
    modal_data.amount_defined_by = defined_by

    local flow_amount = create_flow()
    local item_choice_button = flow_amount.add{type="sprite-button", style="fp_sprite-button_inset",
        tags={mod="fp", on_gui_click="picker_item_choice"},
        mouse_button_filter={DEVELOPER_MODE and "left-and-right" or "left"}}
    item_choice_button.style.size = 40
    item_choice_button.style.right_margin = 12
    modal_elements["item_choice_button"] = item_choice_button

    local timescale_string = {"fp." .. lib.gui.timescale_as_string(modal_data.timescale)}
    flow_amount.add{type="label", caption={"fp.amount_per", timescale_string}}

    local item_amount = ""
    if item and item.definition.type == "amount" then
        local definition = item.definition  ---@as AmountItemDefinition
        if item.proto.special then
            if lib.is_special_power_item(item.proto.name) then
                item_amount = tostring(definition.amount / 1e6) .. "M"
            else  -- any of the emission types
                item_amount = tostring(definition.amount)
            end
        else
            item_amount = tostring(definition.amount * modal_data.timescale)
        end
    end

    local textfield_amount = flow_amount.add{type="textfield", text=item_amount,
        tags={mod="fp", on_gui_text_changed="picker_amount_changed", on_gui_confirmed="picker_amount",
        width=80}, tooltip={"fp.expression_textfield"}}
    textfield_amount.style.width = 80
    modal_elements["item_amount_textfield"] = textfield_amount


    local flow_belts = create_flow()
    local belts_or_lanes = {"fp.pl_" .. modal_data.belts_or_lanes:sub(1, -2), 1}
    flow_belts.add{type="label", caption={"fp.amount_by", belts_or_lanes}}

    local choose_belt_button = flow_belts.add{type="choose-elem-button", elem_type="entity",
        tags={mod="fp", on_gui_elem_changed="picker_choose_belt"}, elem_filters=lib.gui.compile_elem_filter("belts"),
        style="fp_sprite-button_inset"}
    modal_elements["belt_choice_button"] = choose_belt_button

    flow_belts.add{type="label", caption="x"}

    -- Products are stored in belts, so they need to be converted for display as lanes
    local lane_multiplier = (modal_data.belts_or_lanes == "lanes") and 2 or 1
    local belt_amount = (item and item.definition.type == "belts")
        and tostring(item.definition.belt_count * lane_multiplier) or ""
    local belt_width = 50
    local textfield_belts = flow_belts.add{type="textfield", text=belt_amount,
        tags={mod="fp", on_gui_text_changed="picker_belt_amount", on_gui_confirmed="picker_amount",
        width=belt_width}, tooltip={"fp.expression_textfield"}}
    textfield_belts.style.width = belt_width
    modal_elements["belt_amount_textfield"] = textfield_belts

    flow_belts.add{type="label", caption="x"}

    local belt_stack_dropdown = flow_belts.add{type="drop-down", items=lib.preferences.belt_stack_options,
        tags={mod="fp", on_gui_selection_state_changed="picker_choose_belt_stack"},
        selected_index=modal_data.belt_stack}
    belt_stack_dropdown.style.minimal_width = 0
    modal_elements["belt_stack_dropdown"] = belt_stack_dropdown
    flow_belts.add{type="label", caption={"fp.pl_stack", 2}}

    parent_flow.add{type="line", direction="horizontal"}.style.bottom_margin = 6

    local flow_machines = create_flow()
    flow_machines.style.horizontal_spacing = 12
    modal_elements["machine_count_checkbox"] = flow_machines.add{type="checkbox", state=(defined_by == "machines"),
        tags={mod="fp", on_gui_checked_state_changed="picker_toggle_machines"},
        caption={"fp.info_label", {"fp.picker_machine_count"}},
        tooltip={"fp.picker_machine_count_tt"}}

    local machine_width = 50
    local machine_count = (item and item.definition.type == "machines") and tostring(item.definition.machine_count) or ""
    local textfield_machines = flow_machines.add{type="textfield", text=machine_count,
        tags={mod="fp", on_gui_text_changed="picker_amount_changed", on_gui_confirmed="picker_amount", width=machine_width},
        tooltip={"fp.expression_textfield"}}
    textfield_machines.style.width = machine_width
    modal_elements["machine_count_textfield"] = textfield_machines

    local item_proto = (item) and item.proto or nil
    set_item_proto(modal_data, item_proto--[[@as FPItemPrototype?]])

    local belt_proto = (item and item.definition.type == "belts") and item.definition.belt_proto or nil
    set_belt_proto(modal_data, belt_proto--[[@as FPBeltPrototype?]])
    refresh_definition_controls(modal_data)

    if (item) then set_appropriate_focus(modal_data)
    else modal_elements.search_textfield.focus() end
    update_dialog_submit_button(modal_data)
end


---@param player LuaPlayer
---@param tags SelectPickerItemTags
local function handle_item_pick(player, tags, _)
    local modal_data = lib.globals.modal_data(player)  ---@as PickerDialogModalData
    local item_proto = prototyper.util.find("items", tags.item_id, tags.category_id)  ---@as FPItemPrototype

    if tags.existing_category and not (QUALITY_ENABLED and item_proto.type == "item") then
        lib.cursor.create_flying_text(player, {"fp.item_already_defined_" .. tags.existing_category})
        return
   end

    set_item_proto(modal_data, item_proto)  -- no need for sync in this case
    refresh_definition_controls(modal_data)

    modal_data.quality_proto = prototyper.util.find("qualities", tags.quality)
    modal_data.quality_blacklist = tags.existing_quality

    set_appropriate_focus(modal_data)
    quality_selector.refresh_element(modal_data)
    update_dialog_submit_button(modal_data)
end

---@param player LuaPlayer
---@param event EventData.on_gui_elem_changed
local function handle_belt_pick(player, _, event)
    local belt_name = event.element.elem_value  ---@as string
    local belt_proto = prototyper.util.find("belts", belt_name, nil)  ---@as FPBeltPrototype

    local modal_data = lib.globals.modal_data(player)  ---@as PickerDialogModalData
    set_belt_proto(modal_data, belt_proto)  -- syncs amounts itself
    refresh_definition_controls(modal_data)

    set_appropriate_focus(modal_data)
    update_dialog_submit_button(modal_data)
end

---@param player LuaPlayer
---@param event EventData.on_gui_selection_state_changed
local function handle_belt_stack_change(player, _, event)
    local modal_data = lib.globals.modal_data(player)  ---@as PickerDialogModalData
    modal_data.belt_stack = event.element.selected_index  ---@as integer

    set_appropriate_focus(modal_data)
    sync_amounts(modal_data)
end


---@param player LuaPlayer
---@param modal_data PickerDialogModalData
local function open_picker_dialog(player, modal_data)
    local modal_elements = modal_data.modal_elements
    local preferences = lib.globals.preferences(player)
    modal_data.timescale = preferences.timescale
    modal_data.belts_or_lanes = preferences.belts_or_lanes
    modal_data.belt_stack = preferences.belt_stack
    modal_data.quality_callback = function() update_dialog_submit_button(modal_data) end  -- it's not pretty, but it works

    if modal_data.item_id then
        modal_data.item = OBJECT_INDEX[modal_data.item_id]  ---@as FactoryItem
        local definition = modal_data.item.definition
        if definition.type == "belts" then modal_data.belt_stack = definition.belt_stack end
    end

    local content_frame = modal_elements.content_frame
    content_frame.style.minimal_width = 325
    content_frame.style.bottom_padding = 6
    local item_pane = content_frame.add{type="flow", direction="vertical"}
    item_pane.style.horizontally_stretchable = false
    add_item_pane(item_pane, modal_data, modal_data.item)

    local titlebar_flow = modal_elements.titlebar_flow
    titlebar_flow.visible = true

    -- The item picker only needs to show when adding a new item
    if modal_data.item then
        modal_elements.active_button = titlebar_flow.add{type="sprite-button",
            sprite="utility/check_mark_white", style="fp_button_frame",
            tooltip={"fp.toggle_target", {"fp.pl_" .. modal_data.item_category, 1}},
            auto_toggle=true, toggled=modal_data.item.active, mouse_button_filter={"left"}}
        modal_elements.active_button.style.padding = -3
    else
        titlebar_flow.add{type="sprite-button", sprite="utility/tip_icon", style="fp_button_frame",
            tooltip={"factoriopedia.show-unresearched"}, auto_toggle=true, toggled=preferences.show_unresearched_items,
            tags={mod="fp", on_gui_click="toggle_picker_unresearched"}, mouse_button_filter={"left"}}

        modal_elements.subheader_label.style.right_margin = 8
        modal_elements.subheader.add{type="switch",
            switch_state=(modal_data.item_category == "product") and "left" or "right",
            left_label_caption={"fp.pu_product", 1}, right_label_caption={"fp.pu_ingredient", 1},
            left_label_tooltip={"fp.picker_product_tt"}, right_label_tooltip={"fp.picker_ingredient_tt"},
            tags={mod="fp", on_gui_switch_state_changed="picker_change_category"}}

        local auxiliary_flow = modal_elements.auxiliary_flow
        local picker_frame = auxiliary_flow.add{type="frame", direction="vertical", style="inside_deep_frame"}
        picker_frame.style.top_margin = 8
        modal_elements.picker_frame = picker_frame

        add_item_picker(picker_frame, player)
        apply_item_filter(player, "")
    end
end

---@param player LuaPlayer
---@param action GUICloseAction
local function close_picker_dialog(player, action)
    local ui_state = lib.globals.ui_state(player)
    local modal_data = ui_state.modal_data  ---@as PickerDialogModalData
    local factory = lib.context.get(player, "Factory")  ---@as Factory

    if action == "submit" then
        local defined_by = modal_data.amount_defined_by
        local relevant_textfield_name = (defined_by == "machines") and "machine_count_textfield"
            or (((defined_by == "amount") and "item" or "belt") .. "_amount_textfield")
        local amount_textfield = modal_data.modal_elements[relevant_textfield_name]

        local relevant_amount = lib.gui.parse_expression_field(amount_textfield, true) or 0
        if defined_by == "amount" then
            -- Special items are entered in their own fixed unit, so they ignore the timescale
            if not modal_data.item_proto--[[@as FPItemPrototype]].special then
                relevant_amount = relevant_amount / modal_data.timescale
            end
            relevant_amount = math.max(relevant_amount, MAGIC_NUMBERS.margin_of_error * 10)
        elseif defined_by == "belts" and modal_data.belts_or_lanes == "lanes" then
            relevant_amount = relevant_amount * 0.5  -- lanes are stored as belts
        end

        local definition ---@type ItemDefinition
        if defined_by == "amount" then
            definition = {type="amount", amount=relevant_amount}
        elseif defined_by == "machines" then
            definition = {type="machines", machine_count=relevant_amount}
        else
            definition = {
                type="belts",
                belt_count=relevant_amount,
                belt_proto=modal_data.belt_proto--[[@as FPBeltPrototype]],
                belt_stack=modal_data.belt_stack
            }
        end

        if modal_data.item ~= nil then  -- ie. this is an edit
            modal_data.item.definition = definition
            modal_data.item.active = modal_data.modal_elements.active_button.toggled
        else
            local item_proto = modal_data.item_proto
            local top_level_item = FactoryItem.init(modal_data.item_category,
                item_proto, modal_data.quality_proto)
            top_level_item.definition = definition

            if modal_data.create_factory then  -- if this flag is set, create a factory to put the item into
                factory = factory_list.add_factory(player, nil, item_proto)
            end

            factory:insert(top_level_item)
            lib.gui.run_refresh(player, "factory_list")  -- for product icons
        end

        solver.update(player, factory)
        main_dialog.toggle_districts_view(player, true)
        lib.gui.run_refresh(player, "factory")

    elseif action == "delete" then  ---@cast modal_data.item -nil
        factory:remove(modal_data.item)
        solver.update(player, factory)
        lib.gui.run_refresh(player, "factory_list")  -- for product icons
        lib.gui.run_refresh(player, "production")
    end

    -- Remember selected group so it can be re-applied when the dialog is re-opened
    ui_state.last_selected_picker_group = modal_data.selected_group_id
end


-- ** EVENTS **
local listeners = {}  ---@type ListenerDefinitions

listeners.gui = {
    on_gui_switch_state_changed = {
        {
            name = "picker_change_category",
            handler = function(player, _, event)
                ---@cast event EventData.on_gui_switch_state_changed
                local modal_data = lib.globals.modal_data(player)  ---@as PickerDialogModalData
                local modal_elements = modal_data.modal_elements
                local category = (event.element.switch_state == "left") and "product" or "ingredient"
                modal_data.item_category = category

                local item_proto = modal_data.item_proto
                if item_proto and not lib.availability.can_define_factory_item(item_proto, category) then
                    set_item_proto(modal_data, nil)
                    refresh_definition_controls(modal_data)
                    update_dialog_submit_button(modal_data)
                end

                local selected_group = modal_elements.groups[modal_data.selected_group_id]
                local selected_group_name = selected_group and selected_group.name
                modal_elements.picker_frame.clear()
                add_item_picker(modal_elements.picker_frame, player, selected_group_name)
                modal_dialog.run_search(player)
            end
        }
    },
    on_gui_checked_state_changed = {
        {
            name = "picker_toggle_machines",
            handler = function(player, _, event)
                ---@cast event EventData.on_gui_checked_state_changed
                local modal_data = lib.globals.modal_data(player)  ---@as PickerDialogModalData
                local modal_elements = modal_data.modal_elements
                modal_data.amount_defined_by = event.element.state and "machines" or "amount"

                if event.element.state then
                    modal_elements.item_amount_textfield.text = ""
                    set_belt_proto(modal_data, nil)
                    modal_data.belt_stack = lib.globals.preferences(player).belt_stack
                    modal_elements.belt_stack_dropdown.selected_index = modal_data.belt_stack
                    lib.gui.update_expression_field(modal_elements.item_amount_textfield, true)
                    lib.gui.update_expression_field(modal_elements.belt_amount_textfield, true)
                else
                    modal_elements.machine_count_textfield.text = ""
                    lib.gui.update_expression_field(modal_elements.machine_count_textfield, true)
                end

                refresh_definition_controls(modal_data)
                set_appropriate_focus(modal_data)
                update_dialog_submit_button(modal_data)
            end
        }
    },
    on_gui_click = {
        {
            name = "toggle_picker_unresearched",
            handler = function(player, _, event)
                ---@cast event EventData.on_gui_click
                local preferences = lib.globals.preferences(player)
                preferences.show_unresearched_items = event.element.toggled
                modal_dialog.run_search(player)
            end
        },
        {
            name = "picker_item_choice",
            actions_table = {
                select = {shortcut="left"},
                pipette = {input="pipette", enable=lib.actions.can_pipette},
                factoriopedia = {shortcut="alt-left", enable=lib.actions.can_open_factoriopedia},
                prototype_explorer = {show=lib.actions.show_prototype_explorer}
            },
            handler = function(player, _, action)
                if action ~= "select" then
                    local modal_data = lib.globals.modal_data(player)  ---@as PickerDialogModalData
                    local item_proto = modal_data.item_proto
                    if not item_proto then return end
                    if action == "pipette" then
                        local simple_item = SimpleItem.init(nil, item_proto, modal_data.quality_proto)
                        lib.cursor.pipette_item(player, simple_item)
                    elseif action == "factoriopedia" or action == "prototype_explorer" then
                        lib.open_prototype_gui(player, item_proto, action)
                    end
                    return
                end

                local cursor_item, cursor_quality = lib.cursor.parse_cursor_item(player)
                if cursor_item == nil then return end

                local item_proto = prototyper.util.find("items", cursor_item.name, "item")  ---@as FPItemPrototype?
                local quality = cursor_quality and cursor_quality.name
                local modal_data = lib.globals.modal_data(player)  ---@as PickerDialogModalData
                if item_proto == nil or not lib.availability.can_define_factory_item(item_proto, modal_data.item_category) then
                    local name = (item_proto) and item_proto.localised_name or {"fp.this"}
                    lib.cursor.create_flying_text(player, {"fp.picker_invalid_product", name,
                        {"fp.pl_" .. modal_data.item_category, 1}})
                else
                    local factory = lib.context.get(player, "Factory")  ---@as Factory
                    local existing_item = nil  ---@type FactoryItem?
                    local existing_quality = {}  ---@type table<string, true>

                    if not modal_data.create_factory then
                        for factory_item in factory:iterator({proto=item_proto}) do
                            local item_quality = factory_item.quality_proto and factory_item.quality_proto.name or "normal"
                            if item_quality == (quality or "normal") then existing_item = factory_item end
                            existing_quality[item_quality] = true
                        end
                    end

                    local existing_category = (existing_item) and existing_item.category or nil
                    local enabled = not existing_item or (QUALITY_ENABLED and item_proto.type == "item")
                    local tags = {item_id=item_proto.id, category_id=item_proto.category_id,
                        enabled=enabled, existing_category=existing_category, existing_quality=existing_quality}
                    handle_item_pick(player, tags--[[@as SelectPickerItemTags]])
                end
            end
        },
        {
            name = "select_picker_item_group",
            handler = function(player, tags, _)
                ---@cast tags SelectPickerItemGroupTags
                local modal_data = lib.globals.modal_data(player)  ---@as PickerDialogModalData
                select_item_group(modal_data, tags.group_id)
            end
        },
        {
            name = "select_picker_item",
            actions_table = {
                select = {shortcut="left"},
                pipette = {input="pipette", enable=lib.actions.can_pipette},
                factoriopedia = {shortcut="alt-left", enable=lib.actions.can_open_factoriopedia},
                prototype_explorer = {show=lib.actions.show_prototype_explorer}
            },
            handler = function(player, tags, action)
                ---@cast tags SelectPickerItemTags
                if action == "select" then
                    handle_item_pick(player, tags)
                else
                    local item_proto = prototyper.util.find("items", tags.item_id, tags.category_id)  ---@as FPItemPrototype
                    if action == "pipette" then
                        local simple_item = SimpleItem.init(nil, item_proto)
                        lib.cursor.pipette_item(player, simple_item)
                    elseif action == "factoriopedia" or action == "prototype_explorer" then
                        lib.open_prototype_gui(player, item_proto, action)
                    end
                end
            end
        }
    },
    on_gui_elem_changed = {
        {
            name = "picker_choose_belt",
            handler = handle_belt_pick
        }
    },
    on_gui_selection_state_changed = {
        {
            name = "picker_choose_belt_stack",
            handler = handle_belt_stack_change
        }
    },
    on_gui_text_changed = {
        {
            name = "picker_amount_changed",
            handler = function(player, _, event)
                ---@cast event EventData.on_gui_text_changed
                local amount = lib.gui.parse_expression_field(event.element, true)
                lib.gui.update_expression_field(event.element, amount ~= nil)

                update_dialog_submit_button(lib.globals.modal_data(player)--[[@as PickerDialogModalData]])
            end
        },
        {
            name = "picker_belt_amount",
            handler = function(player, _, event)
                ---@cast event EventData.on_gui_text_changed
                local belt_amount = lib.gui.parse_expression_field(event.element, true)
                lib.gui.update_expression_field(event.element, belt_amount ~= nil)

                local modal_data = lib.globals.modal_data(player)  ---@as PickerDialogModalData
                sync_amounts(modal_data)  -- defined_by ~= "amount"
                update_dialog_submit_button(modal_data)
            end
        }
    },
    on_gui_confirmed = {
        {
            name = "picker_amount",
            handler = function(player, _, event)
                ---@cast event EventData.on_gui_confirmed
                local confirmed = lib.gui.confirm_expression_field(event.element, true)

                local item_proto = lib.globals.modal_data(player)--[[@as PickerDialogModalData]].item_proto
                local power_item = (item_proto) and lib.is_special_power_item(item_proto.name) or false

                if confirmed or power_item then lib.gui.close_dialog(player, "submit") end
            end
        }
    }
}  ---@as GUIListenerDefinition

listeners.dialog = {
    dialog = "picker",
    metadata = function(modal_data)
        ---@cast modal_data PickerDialogModalData
        local caption = modal_data.item_id
            and {"", {"fp.edit"}, " ", {"fp.pl_" .. modal_data.item_category, 1}}
            or {"fp.add_target"}
        return {
            caption = caption,
            subheader_text = (not modal_data.item_id) and {"fp.picker_add_as"} or nil,
            search_handler_name = (not modal_data.item_id) and "apply_item_filter" or nil,
            disable_scroll_pane = true,
            show_submit_button = true,
            show_delete_button = (modal_data.item_id ~= nil)
        }  ---@as ModalDialogSettings
    end,
    open = open_picker_dialog,
    close = close_picker_dialog
}

listeners.global = {
    apply_item_filter = apply_item_filter
}

return { listeners }
