local FactoryItem = require("backend.data.FactoryItem")
local SimpleItem = require("backend.data.SimpleItem")

-- ** LOCAL UTIL **
---@param player LuaPlayer
---@param tags SaveDistrictNameTags
local function save_district_name(player, tags, _)
    local main_elements = lib.globals.main_elements(player)
    local district_elements = main_elements.districts_box[tags.district_id]

    local district = OBJECT_INDEX[tags.district_id]  ---@as District
    district.name = district_elements.name_textfield.text
    district_elements.name_label.caption = district.name  -- saves the refresh

    district_elements.edit_flow.visible = false
    district_elements.name_flow.visible = true

    lib.gui.run_refresh(player, "district_list")
end

---@param player LuaPlayer
---@param tags ChangeDistrictLocationTags
---@param event EventData.on_gui_selection_state_changed
local function change_district_location(player, tags, event)
    local district = OBJECT_INDEX[tags.district_id]  ---@as District
    local location_proto_id = event.element.selected_index
    district.location_proto = prototyper.util.find("locations", location_proto_id, nil)  ---@as FPLocationPrototype

    for factory in district:iterator() do
        factory.top_floor:reset_location()
        solver.update(player, factory, true)
    end
    lib.gui.run_refresh(player, "all")
end

---@param player LuaPlayer
---@param tags HandleItemButtonClickTags
---@param action string
local function handle_item_button_click(player, tags, action)
    local item = OBJECT_INDEX[tags.item_id]  ---@as DistrictItem
    local simple_item = SimpleItem.init(nil, item.proto, item.quality_proto, item.abs_diff)

    if action == "create_producing_factory" or action == "create_consuming_factory" then
        local factory = factory_list.add_factory(player, nil, item.proto)
        local category = (item.overall == "production") and "ingredient" or "product"
        local top_level_item = FactoryItem.init(category, item.proto, item.quality_proto)
        top_level_item.definition = {type="amount", amount=item.abs_diff}
        factory:insert(top_level_item)
        solver.update(player, factory, true)

        main_dialog.toggle_districts_view(player, true)
        lib.gui.run_refresh(player, "all")

    elseif action == "copy" then  -- copy as SimpleItems makes most sense
        local copyable_item = SimpleItem.init(nil, item.proto, item.quality_proto, item.abs_diff)
        lib.clipboard.copy(player, copyable_item)

    elseif action == "pipette" then
        lib.cursor.pipette_item(player, simple_item)

    elseif action == "put_into_combinator" then
        lib.cursor.put_into_combinator(player, simple_item)

    elseif action == "factoriopedia" or action == "prototype_explorer" then
        lib.open_prototype_gui(player, item.proto, action)
    end
end


---@param player LuaPlayer
---@param parent LuaGuiElement
---@param district District
local function build_items_flow(player, parent, district)
    local padding, spacing = 12, 4
    local items_flow = parent.add{type="flow", direction="horizontal"}
    items_flow.style.padding = {6, padding, 12, padding}
    items_flow.style.horizontal_spacing = spacing

    -- Fit two grids alongside the four pushers, accounting for padding and all five gaps
    local available_width = main_dialog.get_content_width(player) - (2 * padding) - (5 * spacing)
    local column_count = math.max(1, math.floor(available_width / (2 * MAGIC_NUMBERS.item_button_size)))

    ---@param category "product" | "ingredient
    ---@return LuaGuiElement
    local function build_item_flow(category)
        local item_flow = items_flow.add{type="flow", direction="vertical"}
        item_flow.add{type="label", caption={"fp.pu_" .. category, 2}, style="caption_label"}

        local item_frame = item_flow.add{type="frame", style="slot_button_deep_frame"}
        item_frame.style.width = (column_count * MAGIC_NUMBERS.item_button_size)  ---@as int32
        item_frame.style.minimal_height = MAGIC_NUMBERS.item_button_size
        local table_items = item_frame.add{type="table", column_count=column_count, style="filter_slot_table"}

        return table_items
    end

    items_flow.add{type="empty-widget", style="fflib_horizontal_pusher"}
    local prod_table = build_item_flow("product")
    items_flow.add{type="empty-widget", style="fflib_horizontal_pusher"}
    items_flow.add{type="empty-widget", style="fflib_horizontal_pusher"}
    local ingr_table = build_item_flow("ingredient")
    items_flow.add{type="empty-widget", style="fflib_horizontal_pusher"}

    local tooltips = lib.globals.ui_state(player).tooltips
    local color_map = {
        production = {half="fflib_slot_button_cyan", full="fflib_slot_button_blue"},
        consumption = {half="fflib_slot_button_yellow", full="fflib_slot_button_red"}
    }

    for item in district.item_set:iterator() do
        local relevant_table = (item.overall == "production") and prod_table or ingr_table
        local total_amount = item[item.overall].amount

        local special = (item.proto.type == "entity" and item.proto.special)
        local flags = {
            consume = (item.overall == "production"),
            special = special,
            cursor = (item.proto.type ~= "entity"),
            can_produce = lib.availability.has_productive_recipe(item.proto, "produce"),
            can_consume = lib.availability.has_productive_recipe(item.proto, "consume"),
            factoriopedia = (lib.get_factoriopedia_proto(item.proto) ~= nil)
        }
        ---@class HandleItemButtonClickTags
        ---@field item_id ObjectID
        ---@field context "districts_box"
        ---@field flags GUIActionFlags
        local tags = {mod="fp", item_id=item.id, on_gui_click="act_on_district_item",
            on_gui_hover="set_tooltip", context="districts_box", flags=flags}

        local diff_number, amount_tooltip, secondary_number
        local total_tooltip = nil

        if flags.special then
            diff_number, amount_tooltip = lib.format.special_amount(item.proto.name, item.abs_diff)
            _, total_tooltip = lib.format.special_amount(item.proto.name, total_amount)
        else
            diff_number, amount_tooltip, secondary_number = item_views.process_item(player, item.proto,
                item.abs_diff, nil, ", ")
            _, total_tooltip = item_views.process_item(player, item.proto, total_amount, nil, ", ")
        end

        local colors = color_map[item.overall]
        local style = (item.abs_diff ~= total_amount) and colors.half or colors.full

        local title_line = {"fp.tt_title", item.proto.localised_name}
        local diff_line = {"fp.item_amount_" .. item.overall, amount_tooltip}
        local total_line = {"fp.item_amount_total", total_tooltip}
        local tooltip = {"", title_line, diff_line, total_line}
        local quality = item.quality_proto and item.quality_proto.name

        local button = relevant_table.add{type="sprite-button", number=diff_number, secondary_number=secondary_number,
            style=style, sprite=item.proto.sprite, quality=quality, tags=tags, raise_hover_events=true,
            mouse_button_filter={"left-and-right"}}
        tooltips.districts_box[button.index] = tooltip
        item_highlights.register(player, button, item)
    end

    local max_count = math.max(#prod_table.children, #ingr_table.children)
    local height = math.ceil(max_count / column_count) * MAGIC_NUMBERS.item_button_size
    prod_table.style.height = height; ingr_table.style.height = height
end

---@param player LuaPlayer
---@param district District
---@param location_items LocalisedString[]
---@param held_district District?
---@param passed_held boolean
local function build_district_frame(player, district, location_items, held_district, passed_held)
    district:refresh()  -- refreshes its data if necessary

    local elements = lib.globals.main_elements(player).districts_box
    elements[district.id] = {}

    local window_frame = elements.main_flow.add{type="frame", direction="vertical", style="inside_shallow_frame"}
    local subheader = window_frame.add{type="frame", direction="horizontal", style="subheader_frame"}
    subheader.style.top_padding = 6

    -- Interaction button
    local move_button  ---@type LuaGuiElement

    if held_district ~= nil and held_district ~= district then
        -- Buttons above the held district place it above their frame, ones below place below
        ---@class PlaceDistrictTags
        ---@field direction "previous" | "next"
        ---@field district_id ObjectID
        local tags = {mod="fp", on_gui_click="place_district",
            direction=(passed_held) and "next" or "previous", district_id=district.id}
        move_button = subheader.add{type="sprite-button", tags=tags,
            tooltip={"fp.place_object_" .. ((passed_held) and "below" or "above"), {"fp.pl_district", 1}},
            sprite=(passed_held) and "fp_arrow_down" or "fp_arrow_up",
            mouse_button_filter={"left"}, style="fp_sprite-button_move"}
        move_button.style.padding = 1
    else
        local movable = (district.parent:count() > 1)

        ---@class PickUpDistrictTags
        ---@field district_id ObjectID
        local tags = {mod="fp", on_gui_click="pick_up_district", district_id=district.id}
        move_button = subheader.add{type="sprite-button", tags=tags, enabled=movable,
            tooltip=(movable) and {"fp.pick_up_object", {"fp.pl_district", 1}} or nil,
            toggled=(held_district == district), sprite="fp_pick_up",
            mouse_button_filter={"left"}, style="fp_sprite-button_move"}
        move_button.style.padding = -1
    end

    move_button.style.size = {20, 28}
    move_button.style.left_margin = 2

    local selected = lib.context.get(player, "District") == district
    local selection_caption = (selected) and {"fp.u_selected"} or {"fp.u_select"}
    local select_tags = {mod="fp", on_gui_click="select_district", district_id=district.id}
    local select_button = subheader.add{type="button", tags=select_tags, caption=selection_caption,
        style="list_box_item", enabled=(not selected), mouse_button_filter={"left"}}
    select_button.style.font = "default-bold"
    select_button.style.width = 72
    select_button.style.padding = {0, 4}
    select_button.style.horizontal_align = "center"

    -- Name
    subheader.add{type="label", caption={"", {"fp.name"}, ": "}, style="subheader_caption_label"}

    local flow_name = subheader.add{type="flow", direction="horizontal"}
    flow_name.style.vertical_align = "center"
    elements[district.id]["name_flow"] = flow_name
    local label_name = flow_name.add{type="label", caption=district.name, style="bold_label"}
    elements[district.id]["name_label"] = label_name

    ---@class EditDistrictNameTags
    ---@field district_id ObjectID
    local edit_tags = {mod="fp", on_gui_click="edit_district_name", district_id=district.id}
    flow_name.add{type="sprite-button", tags=edit_tags, style="mini_button_aligned_to_text_vertically_when_centered",
        sprite="utility/rename_icon", tooltip={"fp.edit_name"}, mouse_button_filter={"left"}}

    local flow_edit = subheader.add{type="flow", direction="horizontal", visible=false}
    flow_edit.style.vertical_align = "center"
    elements[district.id]["edit_flow"] = flow_edit
    local textfield_name = flow_edit.add{type="textfield", text=district.name, icon_selector=true,
        tags={mod="fp", on_gui_confirmed="confirm_district_name", district_id=district.id}}
    textfield_name.style.width = 160
    elements[district.id]["name_textfield"] = textfield_name

    ---@class SaveDistrictNameTags
    ---@field district_id ObjectID
    local save_tags = {mod="fp", on_gui_click="save_district_name", district_id=district.id}
    flow_edit.add{type="sprite-button", tags=save_tags, style="mini_button_aligned_to_text_vertically_when_centered",
        sprite="utility/rename_icon", tooltip={"fp.save_name"}, mouse_button_filter={"left"}}

    -- Location
    if MULTIPLE_PLANETS then
        local label_location = subheader.add{type="label", caption={"", {"fp.pu_location", 1}, ": "},
            tooltip={"fp.location_tt"}, style="subheader_caption_label"}
        label_location.style.left_margin = 8
        -- Using the location id for the index works because the location prototypes are in id order
        ---@class ChangeDistrictLocationTags
        ---@field district_id ObjectID
        local location_tags = {mod="fp", on_gui_selection_state_changed="change_district_location",
            district_id=district.id}
        subheader.add{type="drop-down", tags=location_tags, items=location_items,
            selected_index=district.location_proto.id}
    end

    -- Item toggle
    subheader.add{type="empty-widget", style="fflib_horizontal_pusher"}
    local sprite = (district.collapsed) and "fp_expand" or "fp_collapse"

    ---@class ToggleDistrictItemsTags
    ---@field district_id ObjectID
    local toggle_tags = {mod="fp", on_gui_click="toggle_district_items", district_id=district.id}
    subheader.add{type="sprite-button", tags=toggle_tags, sprite=sprite, style="tool_button",
        tooltip={"fp.toggle_district_items_tt"}, mouse_button_filter={"left"}}

    -- Delete button
    ---@class DeleteDistrictToggleTags
    ---@field district_id ObjectID
    local delete_tags = {mod="fp", on_gui_click="delete_district_toggle", district_id=district.id}
    local delete_toggle = subheader.add{type="sprite-button", tags=delete_tags, sprite="utility/trash",
        style="tool_button_red", enabled=(district.parent:count() > 1), mouse_button_filter={"left"}}
    elements[district.id]["delete_toggle"] = delete_toggle

    ---@class DeleteDistrictConfirmTags
    ---@field district_id ObjectID
    local confirm_tags = {mod="fp", on_gui_click="delete_district_confirm", district_id=district.id}
    local delete_confirm = subheader.add{type="sprite-button", tags=confirm_tags, sprite="utility/check_mark",
        style="fflib_tool_button_light_green", visible=false, mouse_button_filter={"left"}}
    delete_confirm.style.padding = 0
    elements[district.id]["delete_confirm"] = delete_confirm

    if not district.collapsed then
        build_items_flow(player, window_frame, district)
    end
end

---@param player LuaPlayer
local function refresh_districts_box(player)
    local player_table = lib.globals.player_table(player)

    local main_elements = player_table.ui_state.main_elements
    if main_elements.main_frame == nil then return end
    item_highlights.reset(player, "districts_box")

    local visible = player_table.ui_state.districts_view
    local main_flow = main_elements.districts_box.main_flow
    main_flow.parent.visible = visible
    if not visible then return end

    main_flow.clear()
    local location_items = {}  ---@type LocalisedString[]
    for _, proto in pairs(storage.prototypes.locations) do
        table.insert(location_items, {"", "[img=" .. proto.sprite .. "] ", proto.localised_name})
    end

    local held_district = lib.gui.held_object(player, "districts_box")  ---@as District?
    local passed_held = false

    lib.globals.ui_state(player).tooltips.districts_box = {}
    for district in player_table.realm:iterator() do
        if district == held_district then passed_held = true end
        build_district_frame(player, district, location_items, held_district, passed_held)
    end
    if main_elements.title_bar.search_term then item_highlights.apply_search(player, "districts_box") end
end

---@param player LuaPlayer
local function build_districts_box(player)
    local main_elements = lib.globals.main_elements(player)
    main_elements.districts_box = {}

    local parent_flow = main_elements.flows.right_vertical
    local scroll_pane = parent_flow.add{type="scroll-pane", style="fflib_naked_scroll_pane_no_padding"}
    scroll_pane.style.top_margin = -2
    scroll_pane.style.extra_right_margin_when_activated = -12
    local flow_vertical = scroll_pane.add{type="flow", direction="vertical"}
    flow_vertical.style.vertical_spacing = MAGIC_NUMBERS.frame_spacing
    main_elements.districts_box["main_flow"] = flow_vertical

    refresh_districts_box(player)
end

---@param player LuaPlayer
---@param event PlayerEventData
local function move_held_district(player, event)
    if not main_dialog.is_in_focus(player) then return end

    local district = lib.gui.held_object(player, "districts_box")  ---@as District?
    if not district then return end

    local direction = (event.input_name == "fp_move_up") and "previous" or "next"
    district.parent:shift(district, direction, 1)

    lib.gui.run_refresh(player, "districts_box")
    lib.gui.run_refresh(player, "district_list")
end

-- ** EVENTS **
local listeners = {}  ---@type ListenerDefinitions

listeners.gui = {
    on_gui_click = {
        {
            name = "place_district",
            timeout = 10,
            handler = function(player, tags, _)
                ---@cast tags PlaceDistrictTags
                local ui_state = lib.globals.ui_state(player)
                local held_district = OBJECT_INDEX[ui_state.held_object_id]  ---@as District
                local relative_district = OBJECT_INDEX[tags.district_id]  ---@as District

                relative_district.parent:move(held_district, relative_district, tags.direction)
                ui_state.held_object_id = nil  -- consume the held object

                lib.gui.run_refresh(player, "districts_box")
                lib.gui.run_refresh(player, "district_list")
            end
        },
        {
            name = "pick_up_district",
            handler = function(player, tags, _)
                ---@cast tags PickUpDistrictTags
                local ui_state = lib.globals.ui_state(player)
                ui_state.held_object_id = (tags.district_id ~= ui_state.held_object_id)
                    and tags.district_id or nil
                lib.gui.run_refresh(player, "districts_box")
            end
        },
        {
            name = "edit_district_name",
            handler = function(player, tags, _)
                ---@cast tags EditDistrictNameTags
                local main_elements = lib.globals.main_elements(player)
                local district_elements = main_elements.districts_box[tags.district_id]
                district_elements.name_flow.visible = false
                district_elements.edit_flow.visible = true
            end
        },
        {
            name = "save_district_name",
            handler = save_district_name
        },
        {
            name = "toggle_district_items",
            handler = function(player, tags, _)
                ---@cast tags ToggleDistrictItemsTags
                local district = OBJECT_INDEX[tags.district_id]  ---@as District
                district.collapsed = not district.collapsed

                lib.gui.run_refresh(player, "districts_box")
            end
        },
        {
            name = "delete_district_toggle",
            handler = function(player, tags, _)
                ---@cast tags DeleteDistrictToggleTags
                local main_elements = lib.globals.main_elements(player)
                local district_elements = main_elements.districts_box[tags.district_id]
                district_elements.delete_toggle.visible = false
                district_elements.delete_confirm.visible = true
            end
        },
        {
            name = "delete_district_confirm",
            handler = function(player, tags, _)
                ---@cast tags DeleteDistrictConfirmTags
                local district = OBJECT_INDEX[tags.district_id]  ---@as District

                local main_elements = lib.globals.main_elements(player)
                local district_elements = main_elements.districts_box[tags.district_id]
                district_elements.delete_toggle.visible = true
                district_elements.delete_confirm.visible = false

                -- Removal will always find an alterantive because there always exists at least one District
                local adjacent_district = lib.context.remove(player, district)  ---@as District
                district.parent:remove(district)

                lib.context.set(player, adjacent_district)
                lib.gui.run_refresh(player, "all")
            end
        },
        {
            name = "act_on_district_item",
            actions_table = {
                create_producing_factory = {shortcut="left", core=true, enable=lib.actions.can_add_recipe,
                    show=function(flags) return not flags.consume end},
                create_consuming_factory = {shortcut="left", core=true, enable=lib.actions.can_add_recipe,
                    show=function(flags) return flags.consume end},
                copy = {shortcut="shift-right"},
                pipette = {input="pipette", enable=lib.actions.can_pipette},
                put_into_combinator = {input="put_into_combinator", enable=lib.actions.can_put_into_combinator},
                factoriopedia = {shortcut="alt-left", enable=lib.actions.can_open_factoriopedia},
                prototype_explorer = {show=lib.actions.show_prototype_explorer}
            },
            handler = handle_item_button_click
        }
    },
    on_gui_confirmed = {
        {
            name = "confirm_district_name",
            handler = save_district_name
        }
    },
    on_gui_selection_state_changed = {
        {
            name = "change_district_location",
            handler = change_district_location
        }
    }
}  ---@as GUIListenerDefinition

listeners.player = {
    fp_move_up = move_held_district,
    fp_move_down = move_held_district,

    build_gui_element = function(player, event)
        ---@cast event BuildGUIElementEventData
        if event.trigger == "main_dialog" then
            build_districts_box(player)
        end
    end,
    refresh_gui_element = function(player, event)
        ---@cast event RefreshGUIElementEventData
        local triggers = {districts_box=true, factory=true, all=true}
        if triggers[event.trigger] then refresh_districts_box(player) end
    end
}

return { listeners }
