---@class MachineDialogModalData: ModuleConfiguratorModalData
---@field machine_id ObjectID
---@field object Machine
---@field machine_backup Machine
---@field beacon_backup Beacon

-- ** LOCAL UTIL **
---@param parent_flow LuaGuiElement
---@param modal_elements table
---@param identifier "machine" | "fuel"
local function add_defaults_buttons(parent_flow, modal_elements, identifier)
    ---@class SetMachineDefaultTags
    ---@field action "machine" | "fuel" | "machine_all" | "fuel_all"

    ---@type SetMachineDefaultTags
    local tags_machine = {mod="fp", on_gui_click="set_machine_default", action=identifier}
    local button = parent_flow.add{type="sprite-button", tags=tags_machine, sprite="fp_default",
        tooltip={"fp.save_as_default_" .. identifier}, style="tool_button"}
    modal_elements[identifier] = button

    local action = (identifier .. "_all")  ---@as "machine_all" | "fuel_all"
    ---@type SetMachineDefaultTags
    local tags_all = {mod="fp", on_gui_click="set_machine_default", action=action}
    local button_all = parent_flow.add{type="sprite-button", tags=tags_all, sprite="fp_default_all",
        tooltip={"fp.save_for_all_" .. identifier}, style="tool_button"}
    modal_elements[action] = button_all
end

---@param player LuaPlayer
local function refresh_defaults_buttons(player)
    local modal_data = lib.globals.modal_data(player)  ---@as MachineDialogModalData
    local modal_elements = modal_data.modal_elements
    local machine = modal_data.object  ---@as Machine

    -- Machine
    local machine_category = machine.proto.combined_category
    local machine_tooltip = defaults.generate_tooltip(player, "machines", machine_category)
    local equals_machine = defaults.equals_default(player, "machines", machine, machine_category)
    local equals_all_machines = defaults.equals_all_defaults(player, "machines", machine)

    modal_elements.machine.tooltip = {"", {"fp.save_as_default_machine"}, "\n\n", machine_tooltip}
    modal_elements.machine.enabled = not equals_machine
    modal_elements.machine_all.enabled = not equals_all_machines

    -- Fuel
    local fuel_required = (machine.proto.energy_type == "burner")  ---@cast machine.proto.burner -nil
    local fuel_tooltip = {"fp.machine_no_fuel_required"}  ---@type LocalisedString
    local equals_fuel, equals_all_fuels = false, false
    if fuel_required then  ---@cast machine.fuel -nil
        local category = machine.proto.burner.combined_category
        fuel_tooltip = defaults.generate_tooltip(player, "fuels", category)
        equals_fuel = defaults.equals_default(player, "fuels", machine.fuel, category)
        equals_all_fuels = defaults.equals_all_defaults(player, "fuels", machine.fuel)
    end

    modal_elements.fuel.tooltip = {"", {"fp.save_as_default_fuel"}, "\n\n", fuel_tooltip}
    modal_elements.fuel.visible = fuel_required
    modal_elements.fuel_all.visible = fuel_required
    modal_elements.fuel.enabled = fuel_required and not equals_fuel
    modal_elements.fuel_all.enabled = fuel_required and not equals_all_fuels
end

---@param player LuaPlayer
---@param tags SetMachineDefaultTags
local function set_defaults(player, tags, _)
    local modal_data = lib.globals.modal_data(player)  ---@as MachineDialogModalData
    local machine = modal_data.object
    local fuel = machine.fuel

    local machine_data = {
        prototype = machine.proto.name,
        quality = machine.quality_proto.name,
        modules = machine.module_set:compile_default()
    }

    local fuel_data = fuel and {
        prototype = fuel.proto.name,
        quality = fuel.quality_proto and fuel.quality_proto.name
    }

    if tags.action == "machine_all" then
        defaults.set_all(player, "machines", machine_data)
    elseif tags.action == "machine" then
        defaults.set(player, "machines", machine_data, machine.proto.combined_category)

    elseif tags.action == "fuel_all" then
        defaults.set_all(player, "fuels", fuel_data--[[@cast -nil]])
    elseif tags.action == "fuel" then
        local category = machine.proto.burner--[[@cast -nil]].combined_category
        defaults.set(player, "fuels", fuel_data--[[@cast -nil]], category)
    end

    refresh_defaults_buttons(player)
end


---@param player LuaPlayer
local function refresh_fuel_button(player)
    local modal_data = lib.globals.modal_data(player)  ---@as MachineDialogModalData
    local modal_elements = modal_data.modal_elements
    local machine = modal_data.object

    local burns_fuel = (machine.proto.energy_type == "burner")
    modal_elements.fuel_label.visible = (not burns_fuel)
    modal_elements.fuel_button_flow.visible = burns_fuel
    modal_elements.fuel_button_flow.clear()

    if not burns_fuel then return end  ---@cast machine.fuel -nil

    local elem_type = machine.fuel.proto.elem_type
    local elem_value = machine.fuel.proto.name  ---@type string | PrototypeWithQuality

    if QUALITY_ENABLED and elem_type == "item" then
        elem_type = "item-with-quality"
        elem_value = {
            name = machine.fuel.proto.name,
            quality = machine.fuel.quality_proto and machine.fuel.quality_proto.name
        }
    end

    local button_fuel = modal_elements.fuel_button_flow.add{type="choose-elem-button", elem_type=elem_type,
        [elem_type]=elem_value, elem_filters=machine:compile_fuel_filter(),
        tags={mod="fp", on_gui_elem_changed="choose_fuel"}, style="fp_sprite-button_inset"}
    button_fuel.style.size = 40
end


---@param modal_elements table
local function update_fixed_count(modal_elements)
    local field = modal_elements.fixed_count_textfield
    local checkbox = modal_elements.fixed_count_checkbox
    field.enabled = checkbox.enabled and checkbox.state
    if not checkbox.state then field.text = "" end

    local valid = not field.enabled or lib.gui.parse_expression_field(field, true) ~= nil
    lib.gui.update_expression_field(field, valid)
    modal_dialog.set_submit_button_state(modal_elements, valid, {"fp.machine_issue_fixed_count"})
end

---@param player LuaPlayer
local function reset_machine(player)
    local modal_data = lib.globals.modal_data(player)  ---@as MachineDialogModalData
    local machine = modal_data.object
    machine:reset(player)

    local modal_elements = modal_data.modal_elements
    modal_elements.machine_button.elem_value = machine:elem_value()
    if modal_elements.fixed_count_checkbox.enabled then
        modal_elements.fixed_count_checkbox.state = false
        update_fixed_count(modal_elements)
    end

    refresh_fuel_button(player)
    module_configurator.refresh_modules_flow(player, false)
end


---@param parent_frame LuaGuiElement
---@param player LuaPlayer
---@param line Line
local function add_machine_frame(parent_frame, player, line)
    local modal_elements = lib.globals.modal_elements(player)
    local frame_choices = parent_frame.add{type="frame", direction="horizontal", style="fp_frame_module"}
    frame_choices.style.width = MAGIC_NUMBERS.module_dialog_element_width
    local flow_choices = frame_choices.add{type="flow", direction="horizontal"}
    flow_choices.style.horizontally_stretchable = true
    flow_choices.style.horizontal_spacing = 4
    flow_choices.style.vertical_align = "center"

    local button_machine = flow_choices.add{type="choose-elem-button", elem_type="entity-with-quality",
        tags={mod="fp", on_gui_elem_changed="choose_machine"}, style="fp_sprite-button_inset",
        elem_filters=line:compile_machine_filter(player.force--[[@as LuaForce]])}
    button_machine.elem_value = line.machine:elem_value()
    button_machine.style.size = 40
    modal_elements.machine_button = button_machine
    add_defaults_buttons(flow_choices, modal_elements, "machine")

    flow_choices.add{type="empty-widget", style="fflib_horizontal_pusher"}

    local label_fuel = flow_choices.add{type="label", caption={"fp.machine_no_fuel_required"}}
    label_fuel.style.padding = {6, 4}
    modal_elements.fuel_label = label_fuel

    -- Button recreated on refresh because its type can change
    modal_elements.fuel_button_flow = flow_choices.add{type="flow", direction="horizontal"}
    add_defaults_buttons(flow_choices, modal_elements, "fuel")

    refresh_fuel_button(player)

    local requirement = line.machine_requirement
    local count = requirement and requirement.count or line.machine.fixed_count
    local disabled_reason
    if requirement and not requirement.from_machine then
        disabled_reason = {"fp.fixed_machine_count_target"}
    elseif not solver.can_fix_machine_count(line) then
        count = nil
        disabled_reason = {"fp.fixed_machine_count_unavailable_tt"}
    end

    flow_choices.add{type="empty-widget", style="fflib_horizontal_pusher"}
    local checkbox = flow_choices.add{type="checkbox", state=count ~= nil, enabled=not disabled_reason,
        caption={"fp.info_label", {"fp.fixed_machine_count"}}, tooltip=disabled_reason or {"fp.fixed_machine_count_tt"},
        tags={mod="fp", on_gui_checked_state_changed="toggle_fixed_machine_count"}}
    checkbox.style.right_margin = 4
    modal_elements.fixed_count_checkbox = checkbox
    local width = 40
    local field = flow_choices.add{type="textfield", text=tostring(count or ""), enabled=checkbox.enabled and checkbox.state,
        tooltip={"fp.expression_textfield"},
        tags={mod="fp", on_gui_text_changed="fixed_machine_count", width=width}}
    field.style.width = width
    modal_elements.fixed_count_textfield = field
end


---@param player LuaPlayer
---@param event EventData.on_gui_elem_changed
local function handle_machine_choice(player, _, event)
    local modal_data = lib.globals.modal_data(player)  ---@as MachineDialogModalData
    local machine = modal_data.object
    local elem_value = event.element.elem_value  ---@as PrototypeWithQuality

    if not elem_value then
        event.element.elem_value = machine:elem_value()  -- reset the machine so it can't be nil
        lib.cursor.create_flying_text(player, {"fp.no_removal", {"fp.pu_machine", 1}})
        return  -- nothing changed
    end

    local category = machine.proto.combined_category
    local proto = prototyper.util.find("machines", elem_value.name, category)  ---@as FPMachinePrototype

    -- Set quality before the line recalculates the machine's module capacity
    machine.quality_proto = prototyper.util.find("qualities", elem_value.quality, nil)
    modal_data.line:change_machine_to_proto(player, proto)

    refresh_fuel_button(player)
    module_configurator.refresh_modules_flow(player, false)
end

---@param player LuaPlayer
---@param event EventData.on_gui_elem_changed
local function handle_fuel_choice(player, _, event)
    local modal_data = lib.globals.modal_data(player)  ---@as MachineDialogModalData
    local machine = modal_data.object  ---@cast machine.fuel -nil
    local elem_value = event.element.elem_value

    if not elem_value then
        event.element.elem_value = machine.fuel.proto.name  -- reset the fuel so it can't be nil
        lib.cursor.create_flying_text(player, {"fp.no_removal", {"fp.pu_fuel", 1}})
        return  -- nothing changed
    end

    local proto_name, quality  ---@type string, string?
    if event.element.elem_type == "item-with-quality" then  ---@cast elem_value PrototypeWithQuality
        proto_name = elem_value.name
        quality = elem_value.quality
    else ---@cast elem_value string
        proto_name = elem_value
    end

    local combined_category = machine.proto.burner--[[@cast -nil]].combined_category
    local fuel_proto = prototyper.util.find("fuels", proto_name, combined_category)  ---@as FPFuelPrototype
    local quality_proto = prototyper.util.find("qualities", quality, nil)  ---@as FPQualityPrototype?
    machine.fuel:set_proto(fuel_proto, player)
    machine.fuel.quality_proto = quality_proto

    refresh_defaults_buttons(player)
end


---@param player LuaPlayer
---@param modal_data MachineDialogModalData
local function open_machine_dialog(player, modal_data)
    modal_data.object = OBJECT_INDEX[modal_data.machine_id]  ---@as Machine
    modal_data.line = modal_data.object.parent

    modal_data.module_set = modal_data.object.module_set
    modal_data.machine_backup = modal_data.object:clone(player)
    modal_data.beacon_backup = modal_data.line.beacon and modal_data.line.beacon:clone(player)

    local content_frame = modal_data.modal_elements.content_frame

    -- Machine & Fuel
    add_machine_frame(content_frame, player, modal_data.line)

    -- Modules
    modal_data.defaults_refresher = "machine_defaults_refresher"
    module_configurator.add_modules_flow(content_frame, modal_data)
    module_configurator.refresh_modules_flow(player, false)
end

---@param player LuaPlayer
---@param action GUICloseAction
local function close_machine_dialog(player, action)
    local modal_data = lib.globals.modal_data(player)  ---@as MachineDialogModalData
    local machine, line = modal_data.object, modal_data.line

    if action == "submit" then
        local elements = modal_data.modal_elements
        if elements.fixed_count_checkbox.enabled then
            local field = elements.fixed_count_textfield
            machine.fixed_count = field.enabled and lib.gui.parse_expression_field(field, true) or nil
        end
        machine.module_set:normalize({sort=true})

        solver.update(player)
        lib.gui.run_refresh(player, "production")

    else  -- action == "cancel"
        line.machine = modal_data.machine_backup
        line.machine.module_set:normalize({effects=true})
        line:set_beacon(modal_data.beacon_backup)
        -- Need to refresh so the buttons have the 'new' backup machine for further actions
        lib.gui.run_refresh(player, "production")
    end
end

-- ** EVENTS **
local listeners = {}  ---@type ListenerDefinitions

listeners.gui = {
    on_gui_elem_changed = {
        {
            name = "choose_machine",
            handler = handle_machine_choice
        },
        {
            name = "choose_fuel",
            handler = handle_fuel_choice
        }
    },
    on_gui_click = {
        {
            name = "set_machine_default",
            handler = set_defaults
        }
    },
    on_gui_checked_state_changed = {
        {
            name = "toggle_fixed_machine_count",
            handler = function(player)
                local elements = lib.globals.modal_elements(player)
                update_fixed_count(elements)
                if elements.fixed_count_textfield.enabled then
                    lib.gui.select_all(elements.fixed_count_textfield)
                end
            end
        }
    },
    on_gui_text_changed = {
        {
            name = "fixed_machine_count",
            handler = function(player)
                update_fixed_count(lib.globals.modal_elements(player))
            end
        }
    }
}  ---@as GUIListenerDefinition

listeners.dialog = {
    dialog = "machine",
    metadata = function(modal_data)
        ---@cast modal_data MachineDialogModalData
        local machine = OBJECT_INDEX[modal_data.machine_id]  ---@as Machine
        local recipe_name = machine.parent.recipe.proto.localised_name
        return {
            caption = {"", {"fp.edit"}, " ", {"fp.pl_machine", 1}},
            subheader_text = {"fp.machine_dialog_description", recipe_name},
            show_submit_button = true,
            reset_handler_name = "reset_machine"
        }  ---@as ModalDialogSettings
    end,
    open = open_machine_dialog,
    close = close_machine_dialog
}

listeners.global = {
    machine_defaults_refresher = refresh_defaults_buttons,
    reset_machine = reset_machine
}

return { listeners }
