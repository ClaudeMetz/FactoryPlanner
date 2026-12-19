---@class FactoryDialogModalData: ModalData
---@field factory_id ObjectID
---@field factory Factory?
---@field district_index ObjectID[]

-- ** LOCAL UTIL **
---@param player LuaPlayer
local function send_factory(player)
    local modal_data = lib.globals.modal_data(player)  ---@as FactoryDialogModalData
    local factory = modal_data.factory  ---@as Factory
    local dropdown = modal_data.modal_elements.recipient_dropdown  ---@as LuaGuiElement
    local send_all = dropdown.selected_index == #dropdown.items
    local name = dropdown.items[dropdown.selected_index]

    for _, recipient in pairs(player.force--[[@as LuaForce]].players) do
        if recipient.index ~= player.index and (send_all or recipient.name == name) then
            local district = lib.context.get(recipient, "District")  ---@as District
            local clone = factory:clone(recipient)
            district:insert(clone)
            solver.update(recipient, clone, true)

            if not lib.context.get(recipient, "Factory") then
                lib.context.set(recipient, clone)
                lib.gui.run_refresh(recipient, "all")
            else
                lib.gui.run_refresh(recipient, "factory_list")
                lib.gui.run_refresh(recipient, "districts_box")
            end
            if compact_dialog.is_in_focus(recipient) then lib.gui.run_refresh(recipient, "compact_factory") end
        end
    end
end

---@param player LuaPlayer
---@param modal_data FactoryDialogModalData
local function open_factory_dialog(player, modal_data)
    local id = modal_data.factory_id
    modal_data.factory = (id ~= nil) and OBJECT_INDEX[id] or nil  ---@type Factory?

    local content_frame = modal_data.modal_elements.content_frame
    local table_content = content_frame.add{type="table", column_count=2}
    table_content.style.horizontal_spacing = 16
    table_content.style.vertical_spacing = 8
    table_content.add{type="label", caption={"fp.info_label", {"fp.name"}}, tooltip={"fp.factory_dialog_name_tt"}}

    local factory_name = (modal_data.factory ~= nil) and modal_data.factory.name or ""
    local textfield_name = table_content.add{type="textfield", text=factory_name, icon_selector=true,
        tags={mod="fp", on_gui_confirmed="factory_name"}}
    textfield_name.focus()
    modal_data.modal_elements["factory_name"] = textfield_name

    if modal_data.factory then
        table_content.add{type="label", caption={"fp.info_label", {"fp.pu_district", 1}},
            tooltip={"fp.factory_dialog_district_tt"}}

        local district_names, this_district_index = {}, nil
        modal_data.district_index = {}  -- used to find the factory later
        for district in lib.globals.player_table(player).realm:iterator() do
            table.insert(district_names, district:tostring())
            table.insert(modal_data.district_index, district.id)  -- will match dropdown index
            if district.id == modal_data.factory.parent.id then this_district_index = #district_names end
        end

        local enable = (modal_data.factory and not modal_data.factory.archived and #district_names > 1)
        local dropdown_district = table_content.add{type="drop-down", items=district_names,
            selected_index=this_district_index, enabled=enable}
        modal_data.modal_elements["district_dropdown"] = dropdown_district

        local player_names = {}
        for _, recipient in pairs(player.force--[[@as LuaForce]].players) do
            if recipient.index ~= player.index then table.insert(player_names, recipient.name) end
        end
        if #player_names == 0 then return end
        table.sort(player_names)

        content_frame.add{type="line", direction="horizontal"}.style.margin = {8, 0}
        local flow_send = content_frame.add{type="flow", direction="horizontal"}
        flow_send.style.vertical_align = "center"
        flow_send.style.horizontal_spacing = 8
        flow_send.style.horizontally_stretchable = true
        flow_send.add{type="label", caption={"fp.info_label", {"fp.factory_dialog_send_to"}},
            tooltip={"fp.factory_dialog_send_tt"}}.style.right_margin = 8

        local dropdown_recipient = flow_send.add{type="drop-down", items=player_names, selected_index=1}
        dropdown_recipient.add_item({"fp.factory_dialog_all_players"})
        dropdown_recipient.style.horizontally_stretchable = true
        modal_data.modal_elements["recipient_dropdown"] = dropdown_recipient

        local button_send = flow_send.add{type="button", caption={"fp.factory_dialog_send"},
            tooltip={"fp.factory_dialog_send_tt"}, mouse_button_filter={"left"},
            tags={mod="fp", on_gui_click="send_factory"}}
        button_send.style.minimal_width = 0
    end
end

---@param player LuaPlayer
---@param action GUICloseAction
local function close_factory_dialog(player, action)
    local modal_data = lib.globals.modal_data(player)  ---@as FactoryDialogModalData

    if action == "submit" then
        local name_textfield = modal_data.modal_elements.factory_name
        local factory_name = name_textfield.text:gsub("^%s*(.-)%s*$", "%1")

        if modal_data.factory == nil then
            factory_list.add_factory(player, factory_name, nil)
        else
            local factory = modal_data.factory
            local renamed = (factory.name ~= factory_name)
            factory.name = factory_name

            local current_district = factory.parent
            local selected_index = modal_data.modal_elements.district_dropdown.selected_index
            local selected_id = modal_data.district_index[selected_index]  ---@as ObjectID
            local selected_district = OBJECT_INDEX[selected_id]  ---@as District

            if current_district.id ~= selected_district.id then
                local adjacent_factory = lib.context.remove(player, factory)

                current_district:remove(factory)
                selected_district:insert(factory)

                lib.context.set(player, adjacent_factory or current_district)
                solver.update(player, factory, true)  -- surface conditions change things
            elseif renamed then
                factory:raise_changed_event(player)  -- moving districts raises it via the solver
            end
        end

        lib.gui.run_refresh(player, "all")

    elseif action == "delete" then
        factory_list.delete_factory(player)  -- handles archiving if necessary
    end
end


-- ** EVENTS **
local listeners = {}  ---@type ListenerDefinitions

listeners.gui = {
    on_gui_click = {
        {
            name = "send_factory",
            handler = send_factory
        }
    },
    on_gui_confirmed = {
        {
            name = "factory_name",
            handler = function(player, _, _)
                lib.gui.close_dialog(player, "submit")
            end
        }
    }
}  ---@as GUIListenerDefinition

listeners.dialog = {
    dialog = "factory",
    metadata = function(modal_data)
        ---@cast modal_data FactoryDialogModalData
        local action = (modal_data.factory_id) and {"fp.edit"} or {"fp.add"}
        return {
            caption = {"", action, " ", {"fp.pl_factory", 1}},
            subheader_text = {"fp.factory_dialog_description"},
            show_submit_button = true,
            show_delete_button = (modal_data.factory_id ~= nil)
        }  ---@as ModalDialogSettings
    end,
    open = open_factory_dialog,
    close = close_factory_dialog
}

return { listeners }
