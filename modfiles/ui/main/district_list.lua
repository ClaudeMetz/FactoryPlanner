local MAX_DISTRICT_ROWS = 5
local DISTRICT_ROW_HEIGHT = 28
local SCROLLBAR_WIDTH = 12

-- ** LOCAL UTIL **
---@param district District
---@return LocalisedString
local function district_tooltip(district)
    local location = district.location_proto  ---@as FPLocationPrototype
    return {"fp.district_location", district.name, location.localised_name, location.tooltip}
end

---@class DistrictRowData
---@field selected boolean
---@field held_factory Factory?
---@field width int32
---@field active_count integer
---@field matched boolean

---@param listbox LuaGuiElement
---@param district District
---@param data DistrictRowData
local function build_district_row(listbox, district, data)
    local button_width = data.width
    local held_factory = data.held_factory
    local row = listbox.add{type="flow", direction="horizontal"}
    row.style.width = data.width
    row.style.horizontal_spacing = 0

    if held_factory and not held_factory.archived then
        local move_button = row.add{type="sprite-button", style="fp_sprite-button_move",
            sprite="fp_arrow_right", mouse_button_filter={"left"}, enabled=held_factory.parent ~= district,
            tooltip={"fp.move_factory_to_district", held_factory.name, district.name},
            tags={mod="fp", on_gui_click="place_factory_in_district", district_id=district.id}}
        move_button.style.size = {20, DISTRICT_ROW_HEIGHT}
        move_button.style.padding = 2
        button_width = button_width - 20
    end

    ---@class SelectDistrictTags
    ---@field district_id ObjectID
    local tags = {mod="fp", on_gui_click="select_district", district_id=district.id}
    local style = data.matched and "fp_button_list_search_match" or "fp_button_list"
    local button = row.add{type="button", style=style,
        toggled=data.selected, mouse_button_filter={"left"},
        tooltip=district_tooltip(district), tags=tags}

    local flow = button.add{type="flow", direction="horizontal", ignored_by_interaction=true}
    -- Buttons do not resize child flows, so subtract the horizontal
    --   padding of fp_button_list
    flow.style.width = (button_width - 16) --[[@as int32]]
    flow.style.vertical_align = "center"
    flow.style.horizontal_spacing = 8
    local label_name = flow.add{type="label", caption=district:tostring(), ignored_by_interaction=true}
    label_name.style.font = "default-listbox"
    label_name.style.font_color = data.selected and {0, 0, 0} or {1, 1, 1}
    label_name.style.horizontally_squashable = true
    flow.add{type="empty-widget", style="fflib_horizontal_pusher", ignored_by_interaction=true}
    local label_count = flow.add{type="label", caption=data.active_count,
        style="fp_label_district_count", ignored_by_interaction=true}
    if data.selected then label_count.style.font_color = {0.35, 0.35, 0.35} end
end

---@param player LuaPlayer
local function refresh_district_list(player)
    local player_table = lib.globals.player_table(player)
    local ui_state = player_table.ui_state
    if ui_state.main_elements.main_frame == nil then return end

    local selected_district = lib.context.get(player, "District")  ---@as District
    local elements = ui_state.main_elements.district_list
    local realm = player_table.realm
    local district_count = realm:count()
    local single_district = (district_count == 1)

    elements.frame.style.top_padding = (single_district) and 6 or 8
    elements.frame.style.bottom_padding = (single_district) and 6 or 12
    elements.header.style.bottom_margin = (single_district) and 0 or 8
    elements.label.caption = (single_district) and selected_district:tostring() or {"fp.pu_district", 2}
    elements.label.tooltip = (single_district) and district_tooltip(selected_district) or nil
    elements.overview_button.caption = (single_district) and {"fp.pu_district", 2} or {"fp.district_overview"}
    elements.overview_button.toggled = ui_state.districts_view

    elements.listbox.clear()
    elements.scroll_pane.visible = not single_district
    if single_district then return end

    local row_width = MAGIC_NUMBERS.list_width - 24  -- frame padding
    if district_count > MAX_DISTRICT_ROWS then row_width = row_width - SCROLLBAR_WIDTH end
    local held_factory = lib.gui.held_object(player, "factory_list")  ---@as Factory?
    local search_term = ui_state.main_elements.title_bar.search_term
    local matches = lib.search.factory_matcher(search_term, player_table.search_translations)
    for district in realm:iterator() do
        local active_count, matched = 0, false
        for factory in district:iterator({archived=false}) do
            active_count = active_count + 1
            if matches and not matched then matched = matches(factory) end
        end

        build_district_row(elements.listbox, district, {
            selected = district == selected_district,
            held_factory = held_factory,
            width = row_width,
            active_count = active_count,
            matched = matched
        })
    end
end

---@param player LuaPlayer
local function build_district_list(player)
    local main_elements = lib.globals.main_elements(player)
    local parent_flow = main_elements.flows.left_vertical
    local frame = parent_flow.add{type="frame", direction="vertical", style="inside_shallow_frame"}
    frame.style.width = MAGIC_NUMBERS.list_width
    frame.style.padding = {8, 12, 12, 12}

    local header = frame.add{type="flow", direction="horizontal"}
    header.style.height = 24
    header.style.horizontally_stretchable = true
    header.style.vertical_align = "center"

    local label = header.add{type="label"}
    label.style.font = "fp_district_heading"
    label.style.left_padding = 2
    label.style.maximal_width = 180

    header.add{type="empty-widget", style="fflib_horizontal_pusher"}
    local overview_button = header.add{type="button", tooltip={"fp.view_districts"},
        tags={mod="fp", on_gui_click="toggle_districts_view"}, style="tool_button",
        auto_toggle=true, mouse_button_filter={"left"}}
    overview_button.style.font = "default-semibold"
    overview_button.style.padding = {0, 6}
    overview_button.style.minimal_width = 0
    overview_button.style.height = 24

    local scroll_pane = frame.add{type="scroll-pane", style="list_box_in_shallow_frame_under_subheader_scroll_pane"}
    scroll_pane.style.maximal_height = MAX_DISTRICT_ROWS * DISTRICT_ROW_HEIGHT
    scroll_pane.style.horizontally_stretchable = true
    scroll_pane.horizontal_scroll_policy = "never"
    local listbox = scroll_pane.add{type="flow", direction="vertical"}
    listbox.style.vertical_spacing = 0

    main_elements.district_list = {frame=frame, header=header, label=label, overview_button=overview_button,
        scroll_pane=scroll_pane, listbox=listbox}
    refresh_district_list(player)
end


-- ** EVENTS **
---@param event EventData.on_research_finished|EventData.on_research_reversed
local function handle_research_changed(event)
    if game.tick == 0 then return end  -- no shenanigans during setup

    for _, effect in pairs(event.research.prototype.effects) do
        if effect.type == "mining-drill-productivity-bonus"
                or effect.type == "change-recipe-productivity"
                or effect.type == "laboratory-speed"
                or effect.type == "laboratory-productivity" then
            local offset = 1
            for _, player in pairs(event.research.force.players) do
                local player_table = storage.players[player.index]
                if player_table ~= nil then  -- could run in earlier mod's on_player_created
                    player_table.realm:schedule_solver_updates(game.tick + offset, player)
                    offset = offset + 2
                end
            end
            break
        end
    end
end

local listeners = {}  ---@type ListenerDefinitions

listeners.gui = {
    on_gui_click = {
        {
            name = "select_district",
            handler = function(player, tags, _)
                ---@cast tags SelectDistrictTags
                local selected_district = OBJECT_INDEX[tags.district_id]  ---@as District
                lib.context.set(player, selected_district)
                lib.gui.run_refresh(player, "all")
            end
        },
        {
            name = "place_factory_in_district",
            handler = function(player, tags, _)
                ---@cast tags SelectDistrictTags
                local factory = lib.gui.held_object(player, "factory_list")  ---@as Factory?
                local district = OBJECT_INDEX[tags.district_id]  ---@as District
                if not factory or factory.archived or factory.parent == district then return end

                local adjacent_factory = lib.context.remove(player, factory)
                if lib.context.get(player, "Factory") == factory then
                    lib.context.set(player, adjacent_factory or factory.parent, true)
                end
                factory.parent:remove(factory)
                district:insert(factory)
                lib.globals.ui_state(player).held_object_id = nil

                solver.update(player, factory, true)
                lib.gui.run_refresh(player, "all")
            end
        },
        {
            name = "toggle_districts_view",
            handler = function(player, _, _)
                main_dialog.toggle_districts_view(player, false)
                lib.gui.run_refresh(player, "factory")
            end
        }
    }
}  ---@as GUIListenerDefinition

listeners.player = {
    build_gui_element = function(player, event)
        ---@cast event BuildGUIElementEventData
        if event.trigger == "main_dialog" then
            build_district_list(player)
        end
    end,
    refresh_gui_element = function(player, event)
        ---@cast event RefreshGUIElementEventData
        local triggers = {district_list=true, factory_list=true, all=true}
        if triggers[event.trigger] then
            refresh_district_list(player)
        elseif event.trigger == "production" or event.trigger == "factory" then
            local ui_state = lib.globals.ui_state(player)
            local elements = ui_state.main_elements
            if elements.title_bar and elements.title_bar.search_term then
                refresh_district_list(player)
            elseif event.trigger == "factory" and elements.district_list then
                elements.district_list.overview_button.toggled = ui_state.districts_view
            end
        end
    end
}

listeners.game = {
    on_research_finished = handle_research_changed,
    on_research_reversed = handle_research_changed
}

return { listeners }
