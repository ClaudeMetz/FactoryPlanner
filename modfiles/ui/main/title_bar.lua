-- ** LOCAL UTIL **
---@param player LuaPlayer
---@param text string
local function update_search_term(player, text)
    local title_bar = lib.globals.main_elements(player).title_bar
    local search_term = helpers.multilingual_to_lower(text):match("^%s*(.-)%s*$")
    if search_term == "" then search_term = nil end

    title_bar.search_term = search_term
    lib.gui.run_refresh(player, "factory_list")
    item_highlights.apply_search(player)
end

---@param player LuaPlayer
local function toggle_paused_state(player, _, _)
    if not game.is_multiplayer() then
        local preferences = lib.globals.preferences(player)
        preferences.pause_on_interface = not preferences.pause_on_interface

        local main_elements = lib.globals.main_elements(player)
        main_dialog.set_pause_state(player, main_elements.main_frame)
    end
end

---@param player LuaPlayer
---@param direction NavigationDirection
local function navigate(player, direction)
    if lib.context.navigate(player, direction) then
        lib.gui.run_refresh(player, "all")
    end
end

---@param player LuaPlayer
---@param open boolean
local function set_search_open(player, open)
    local title_bar = lib.globals.ui_state(player).main_elements.title_bar
    title_bar.search_button.toggled = open
    local search_textfield = title_bar.search_textfield
    search_textfield.visible = open

    if open then
        if search_textfield.enabled then lib.gui.select_all(search_textfield) end
    else
        search_textfield.text = ""
        update_search_term(player, "")
    end
end

---@param player LuaPlayer
local function refresh_title_bar(player)
    local player_table = lib.globals.player_table(player)
    local ui_state = player_table.ui_state
    if ui_state.main_elements.main_frame == nil then return end

    local factory = lib.context.get(player, "Factory")   ---@as Factory?
    local title_bar_elements = ui_state.main_elements.title_bar

    local search_textfield = title_bar_elements.search_textfield
    local object_id = player_table.context.object_id
    local navigated = (title_bar_elements.object_id ~= object_id
        or title_bar_elements.districts_view ~= ui_state.districts_view)
    if navigated and search_textfield.visible and search_textfield.text == "" then
        set_search_open(player, false)
    end
    title_bar_elements.object_id = object_id
    title_bar_elements.districts_view = ui_state.districts_view

    title_bar_elements.compact_button.enabled = factory ~= nil and factory.valid
    local pause_button = title_bar_elements.pause_button
    pause_button.enabled = not game.is_multiplayer()
    pause_button.toggled = pause_button.enabled and not player_table.preferences.pause_on_interface
    pause_button.tooltip = pause_button.enabled and {"fp.pause_on_interface"}
        or {"", {"fp.pause_on_interface"}, "\n", {"fp.pause_unavailable_multiplayer"}}

    title_bar_elements.back_button.enabled = lib.context.can_navigate(player, "back")
    title_bar_elements.forward_button.enabled = lib.context.can_navigate(player, "forward")
end


---@param player LuaPlayer
---@return number
local function determine_left_handle_width(player)
    local half_total_width = main_dialog.get_dimensions(player).width / 2

    local half_label_width = 130 / 2
    local left_margins = 3 * 8 + 2 * 4  -- horizontal spacing + drag handle margin
    local left_buttons_width = 3 * 24 + 2 * 8  -- button width + spacing

    return half_total_width - half_label_width - left_margins - left_buttons_width
end

---@param player LuaPlayer
local function build_title_bar(player)
    local main_elements = lib.globals.main_elements(player)
    main_elements.title_bar = {}

    local parent_flow = main_elements.flows.top_horizontal
    local flow_title_bar = parent_flow.add{type="flow", direction="horizontal", style="frame_header_flow",
        tags={mod="fp", on_gui_click="re-center_main_dialog"}}
    flow_title_bar.drag_target = main_elements.main_frame
    flow_title_bar.style.vertical_align = "center"

    local button_compact = flow_title_bar.add{type="sprite-button", style="fp_button_frame",
        tags={mod="fp", on_gui_click="switch_to_compact_view"}, tooltip={"fp.switch_to_compact_view"},
        sprite="fp_pin", mouse_button_filter={"left"}}
    main_elements.title_bar["compact_button"] = button_compact

    local button_pause = flow_title_bar.add{type="sprite-button", sprite="fp_play",
        tags={mod="fp", on_gui_click="toggle_pause_game"}, auto_toggle=true, style="fp_button_frame",
        mouse_button_filter={"left"}}
    button_pause.style.padding = -1
    main_elements.title_bar["pause_button"] = button_pause

    local button_calculator = flow_title_bar.add{type="sprite-button", sprite="fp_calculator",
        tooltip={"fp.open_calculator"}, style="fp_button_frame", mouse_button_filter={"left"},
        tags={mod="fp", on_gui_click="open_calculator_dialog"}}
    button_calculator.style.padding = -3

    local left_handle = flow_title_bar.add{type="empty-widget", style="fflib_titlebar_drag_handle",
        ignored_by_interaction=true}
    left_handle.style.horizontally_stretchable = false  -- necessary so the other side stretches properly
    left_handle.style.width = determine_left_handle_width(player)
    flow_title_bar.add{type="label", caption="Factory Planner", style="fp_label_frame_title",
        ignored_by_interaction=true}
    flow_title_bar.add{type="empty-widget", style="fflib_titlebar_drag_handle", ignored_by_interaction=true}

    local search_textfield = flow_title_bar.add{type="textfield", style="search_popup_textfield", visible=false,
        tags={mod="fp", on_gui_text_changed="main_searchfield"}}
    search_textfield.style.bottom_margin = -4
    main_elements.title_bar["search_textfield"] = search_textfield
    lib.gui.set_searchfield_state(player)

    local button_search = flow_title_bar.add{type="sprite-button", sprite="utility/search",
        style="fp_button_frame", tooltip={"gui.search-with-focus", "__CONTROL__focus-search__"},
        mouse_button_filter={"left"}, tags={mod="fp", on_gui_click="toggle_main_search"}}
    main_elements.title_bar["search_button"] = button_search

    local navigation_flow = flow_title_bar.add{type="flow", direction="horizontal"}
    navigation_flow.style.horizontal_spacing = 0

    local button_back = navigation_flow.add{type="sprite-button", sprite="utility/backward_arrow",
        tags={mod="fp", on_gui_click="navigate_back"}, tooltip={"fp.navigate_back"},
        style="fp_button_frame", mouse_button_filter={"left"}}
    main_elements.title_bar["back_button"] = button_back
    local button_forward = navigation_flow.add{type="sprite-button", sprite="utility/forward_arrow",
        tags={mod="fp", on_gui_click="navigate_forward"}, tooltip={"fp.navigate_forward"},
        style="fp_button_frame", mouse_button_filter={"left"}}
    main_elements.title_bar["forward_button"] = button_forward

    flow_title_bar.add{type="sprite-button", sprite="fp_preferences", tooltip={"fp.open_preferences"}, style="fp_button_frame",
        tags={mod="fp", on_gui_click="title_bar_open_preferences"}, mouse_button_filter={"left"}}

    local button_close = flow_title_bar.add{type="sprite-button", tags={mod="fp", on_gui_click="exit_main_dialog"},
        sprite="utility/close", tooltip={"fp.close_interface"}, style="fp_button_frame",
        mouse_button_filter={"left"}}
    button_close.style.padding = 1

    refresh_title_bar(player)
end


-- ** EVENTS **
local listeners = {}  ---@type ListenerDefinitions

listeners.gui = {
    on_gui_click = {
        {
            name = "re-center_main_dialog",
            handler = function(player, _, event)
                ---@cast event EventData.on_gui_click
                if event.button == defines.mouse_button_type.middle then
                    main_dialog.center(player)
                end
            end
        },
        {
            name = "switch_to_compact_view",
            handler = function(player, _, _)
                local floor = lib.context.get(player, "Floor")
                if floor and floor.level > 1 and floor:count() == 1 then
                    lib.context.ascend_floors(player, "up")
                end
                main_dialog.toggle_districts_view(player, true)

                main_dialog.toggle(player)
                lib.globals.ui_state(player).compact_view = true

                compact_dialog.toggle(player)
            end
        },
        {
            name = "toggle_pause_game",
            handler = toggle_paused_state
        },
        {
            name = "title_bar_open_preferences",
            handler = function(player, _, _)
                lib.gui.open_dialog(player, {dialog="preferences"})
            end
        },
        {
            name = "navigate_back",
            handler = function(player, _, _)
                navigate(player, "back")
            end
        },
        {
            name = "navigate_forward",
            handler = function(player, _, _)
                navigate(player, "forward")
            end
        },
        {
            name = "toggle_main_search",
            handler = function(player, _, event)
                ---@cast event EventData.on_gui_click
                set_search_open(player, not event.element.toggled)
            end
        },
        {
            name = "exit_main_dialog",
            handler = function(player, _, _)
                main_dialog.toggle(player)
            end
        },
    },
    on_gui_text_changed = {
        {
            name = "main_searchfield",
            handler = function(player, _, event)
                ---@cast event EventData.on_gui_text_changed
                update_search_term(player, event.element.text)
            end
        }
    }
}  ---@as GUIListenerDefinition

listeners.player = {
    fp_toggle_pause = function(player, _)
        if main_dialog.is_in_focus(player) then toggle_paused_state(player) end
    end,
    fp_navigate_back = function(player, _)
        if main_dialog.is_in_focus(player) then navigate(player, "back") end
    end,
    fp_navigate_forward = function(player, _)
        if main_dialog.is_in_focus(player) then navigate(player, "forward") end
    end,
    fp_focus_searchfield = function(player, _)
        if main_dialog.is_in_focus(player) then set_search_open(player, true) end
    end,

    build_gui_element = function(player, event)
        ---@cast event BuildGUIElementEventData
        if event.trigger == "main_dialog" then
            build_title_bar(player)
        end
    end,
    refresh_gui_element = function(player, event)
        ---@cast event RefreshGUIElementEventData
        local triggers = {title_bar=true, all=true}
        if triggers[event.trigger] then refresh_title_bar(player) end
    end
}

return { listeners }
