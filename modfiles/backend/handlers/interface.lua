---@class ExportedFactory: PackedFactory
---@field id ObjectID

---@class FactorySummary
---@field id ObjectID
---@field name string
---@field district string
---@field archived boolean

-- ** LOCAL UTIL **
---@param player_index PlayerIndex
---@return LuaPlayer?
local function get_initialized_player(player_index)
    local player = game.get_player(player_index)
    if not player then return nil end

    local player_table = lib.globals.player_table(player)
    if not player_table then return nil end

    return player
end

-- Returns the factory only if it's still part of the given player's realm
---@param player LuaPlayer
---@param factory_id ObjectID
---@return Factory?
local function get_factory(player, factory_id)
    local factory = OBJECT_INDEX[factory_id]  ---@as Factory?
    if not (factory and factory.class == "Factory") then return nil end

    local realm = lib.globals.player_table(player).realm
    if not (factory.parent and factory.parent.parent == realm) then return nil end

    return factory
end

---@param factory Factory
---@return ExportedFactory
local function export_factory_table(factory)
    local export = factory:pack(true)  ---@as ExportedFactory
    export.id = factory.id
    return export
end

-- Shows the selected factory in whichever interface the player is using
---@param player LuaPlayer
local function show_selected_factory(player)
    -- The main dialog is refreshed in compact view too, so it's current when switching back
    local main_frame = lib.globals.main_elements(player).main_frame
    if main_frame and main_frame.valid then lib.gui.run_refresh(player, "all") end

    if lib.globals.ui_state(player).compact_view then
        if compact_dialog.is_in_focus(player) then lib.gui.run_refresh(player, "compact_factory")
        else compact_dialog.toggle(player) end  -- toggle also refreshes
    elseif not main_dialog.is_in_focus(player) then
        main_dialog.toggle(player)  -- builds the dialog if it doesn't exist yet
    end
end


-- ** MAIN **
---@param player_index PlayerIndex
---@return ExportedFactory?
local function export_current_factory(player_index)
    local player = get_initialized_player(player_index)
    if not player then return nil end

    local current_factory = lib.context.get(player, "Factory")  ---@as Factory
    if not current_factory then return nil end

    return export_factory_table(current_factory)
end

---@param player_index PlayerIndex
---@return FactorySummary[]?
local function get_factories(player_index)
    local player = get_initialized_player(player_index)
    if not player then return nil end

    local factories = {}  ---@type FactorySummary[]
    for district in lib.globals.player_table(player).realm:iterator() do
        for factory in district:iterator() do
            table.insert(factories, {id=factory.id, name=factory.name,
                district=district.name, archived=factory.archived})
        end
    end
    return factories
end

---@param player_index PlayerIndex
---@param factory_id ObjectID
---@return ExportedFactory?
local function export_factory(player_index, factory_id)
    local player = get_initialized_player(player_index)
    if not player then return nil end

    local factory = get_factory(player, factory_id)
    if not factory then return nil end

    return export_factory_table(factory)
end

---@param player_index PlayerIndex
---@param factory_id ObjectID
---@return boolean opened
local function open_factory(player_index, factory_id)
    local player = get_initialized_player(player_index)
    if not player then return false end

    local factory = get_factory(player, factory_id)
    if not factory then return false end

    -- Changing the context underneath an open dialog or menu would leave it in an invalid state
    local ui_state = lib.globals.ui_state(player)
    if ui_state.modal_dialog_type or ui_state.context_menu then return false end
    -- The compact dialog can't show invalid factories, same as when switching to it
    if ui_state.compact_view and not factory.valid then return false end

    -- Any GUI action drops the held object, and the new list mustn't offer to place one from elsewhere
    ui_state.held_object_id = nil
    main_dialog.toggle_districts_view(player, true)
    lib.context.set(player, factory)
    lib.context.record(player)  -- the refresh below updates the history buttons
    show_selected_factory(player)
    return true
end

---@param player_index PlayerIndex
---@return table?
local function export_preferences(player_index)
    local player = get_initialized_player(player_index)
    if not player then return nil end

    return lib.porter.unpack_export_string(lib.preferences.export(player))
end

---@param player_index PlayerIndex
---@param export_table table
---@return string | true | nil
local function import_preferences(player_index, export_table)
    local player = get_initialized_player(player_index)
    if not player then return nil end

    local export_string = lib.porter.pack_export_string(export_table)
    local error = lib.preferences.import(player, export_string)
    if error then
        return error
    else
        lib.preferences.refresh_after_change(player, "all")
        return true
    end
end

remote.add_interface("fp-interface", {
    export_current_factory = export_current_factory,
    get_factories = get_factories,
    export_factory = export_factory,
    open_factory = open_factory,
    export_preferences = export_preferences,
    import_preferences = import_preferences
})
