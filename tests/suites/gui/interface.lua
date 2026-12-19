---@diagnostic disable

local fixtures = require("fixtures")
local helpers = require("helpers")
local gui = helpers.gui

local function call(name, ...)
    return remote.call("fp-interface", name, ...)
end

-- Records the IDs of factories announced by fp_factory_changed during the case
local function record_changes(context)
    local factory_ids = {}
    script.on_event("fp_factory_changed", function(event) table.insert(factory_ids, event.factory_id) end)
    context.defer(function() script.on_event("fp_factory_changed", nil) end)
    return factory_ids
end

local function assert_changed(factory_ids, factory, action)
    assert(#factory_ids == 1 and factory_ids[1] == factory.id, string.format("%s: expected one event for "
        .. "factory %d, got %s", action, factory.id, serpent.line(factory_ids)))
end

local function line_factory(context)
    local player = context.player
    local factory = fixtures.factory(context, "Lines")
    fixtures.target(context, factory, "iron-gear-wheel", "product", {type="amount", amount=10})
    local line = fixtures.line(context, factory.top_floor, "iron-gear-wheel")
    line:change_machine_to_default(player)
    solver.update(player, factory)
    return player, factory, line
end

return {
    testInterfaceFactoryList = {check=function(context)
        local player = context.player
        local district = context.classes.District.init("Outpost")
        lib.globals.player_table(player).realm:insert(district)
        local active = context.classes.Factory.init("Active", "sequential")
        local archived = context.classes.Factory.init("Archived", "sequential")
        archived.archived = true
        district:insert(active)
        district:insert(archived)

        local factories = call("get_factories", player.index)
        local c = helpers.collector()
        c.equal(#factories, 2, "factory count")
        for index, expected in ipairs{active, archived} do
            local summary = factories[index] or {}
            c.equal(summary.id, expected.id, expected.name .. " id")
            c.equal(summary.name, expected.name, expected.name .. " name")
            c.equal(summary.district, "Outpost", expected.name .. " district")
            c.equal(summary.archived, expected.archived, expected.name .. " archived")
        end
        c.equal(call("get_factories", 999), nil, "unknown player")
        c.done()
    end},

    testInterfaceFactoryExport = {check=function(context)
        local player = context.player
        local factory = fixtures.factory(context, "Exported")
        fixtures.factory(context, "Selected")  -- the exported factory doesn't need to be selected

        local export = call("export_factory", player.index, factory.id)
        local current = call("export_current_factory", player.index)
        local c = helpers.collector()
        c.equal(export and export.id, factory.id, "exported id")
        c.equal(export and export.name, "Exported", "exported name")
        c.equal(current and current.name, "Selected", "current factory name")
        c.check(current and current.id ~= factory.id, "current factory must carry its own id")
        c.equal(call("export_factory", 999, factory.id), nil, "unknown player")
        c.done()
    end},

    testInterfaceFactoryExportRejections = {check=function(context)
        local player = context.player
        local factory = fixtures.factory(context, "Removed")
        local floor_id = factory.top_floor.id
        local foreign = context.classes.Factory.init("Foreign", "sequential")
        context.classes.District.init("Unlisted"):insert(foreign)
        factory.parent:remove(factory)

        local c = helpers.collector()
        c.equal(call("export_factory", player.index, storage.next_object_ID), nil, "unknown id")
        c.equal(call("export_factory", player.index, floor_id), nil, "floor id")
        c.equal(call("export_factory", player.index, factory.id), nil, "removed factory")
        c.equal(call("export_factory", player.index, foreign.id), nil, "factory outside the player's realm")
        c.equal(call("open_factory", player.index, foreign.id), false, "opening a foreign factory")
        c.done()
    end},

    testInterfaceFactoryExportKeepsPendingUpdate = {check=function(context)
        local player = context.player
        local factory = fixtures.factory(context, "Pending")
        factory:schedule_solver_update(game.tick + 600, player)
        local scheduled_tick = factory.tick_of_solver_update

        -- The scheduled update also refreshes the interface, so exporting must leave it alone
        call("export_factory", player.index, factory.id)
        assert(factory.tick_of_solver_update == scheduled_tick, "Export must keep the pending solver update")
    end},

    testInterfaceOpenFactory = {check=function(context)
        local player = context.player
        local first = fixtures.factory(context, "First")
        local second = fixtures.factory(context, "Second")
        local ui_state = lib.globals.ui_state(player)

        -- Opening builds the main dialog when it doesn't exist yet
        assert(call("open_factory", player.index, first.id) == true, "Open must succeed")
        assert(lib.context.get(player, "Factory") == first, "Open must select the factory")
        assert(main_dialog.is_in_focus(player), "Open must show the main dialog")

        -- An open modal dialog or context menu is left alone
        for field, value in pairs{modal_dialog_type="factory", context_menu={}} do
            context.set(ui_state, field, value)
            assert(call("open_factory", player.index, second.id) == false, "Open must refuse with " .. field)
            assert(lib.context.get(player, "Factory") == first, "Refused open must keep the selection")
            ui_state[field] = nil
        end

        -- A hidden main dialog is shown again with the new selection, out of the districts view
        main_dialog.toggle(player)
        ui_state.districts_view = true
        assert(call("open_factory", player.index, second.id) == true, "Reopen must succeed")
        assert(lib.context.get(player, "Factory") == second, "Reopen must select the factory")
        assert(main_dialog.is_in_focus(player), "Reopen must show the main dialog")
        assert(not ui_state.districts_view, "Reopen must leave the districts view")

        local history = lib.globals.player_table(player).context.history
        assert(history.stack[history.position].object_id == second.top_floor.id,
            "Open must be recorded in the history")
    end},

    testInterfaceOpenFactoryCompactView = {check=function(context)
        local player = context.player
        local first = fixtures.factory(context, "First")
        local invalid = fixtures.factory(context, "Invalid")
        main_dialog.rebuild(player, false)
        lib.globals.ui_state(player).compact_view = true

        assert(call("open_factory", player.index, first.id) == true, "Open must succeed")
        assert(lib.context.get(player, "Factory") == first, "Open must select the factory")
        assert(compact_dialog.is_in_focus(player), "Open must show the compact dialog")
        assert(not lib.globals.main_elements(player).main_frame.visible, "Main dialog must stay hidden")

        invalid.valid = false
        assert(call("open_factory", player.index, invalid.id) == false, "Open must refuse an invalid factory")
        assert(lib.context.get(player, "Factory") == first, "Refused open must keep the selection")
    end},

    testInterfaceChangedOnSolve = {check=function(context)
        local player = context.player
        local factory = fixtures.factory(context, "Solved")
        local factory_ids = record_changes(context)

        solver.update(player, factory)
        assert_changed(factory_ids, factory, "solver update")

        solver.update(player, factory, true, true)
        assert_changed(factory_ids, factory, "silent solver update")
    end},

    testInterfaceChangedOnDone = {check=function(context)
        local player, factory, line = line_factory(context)
        lib.globals.preferences(player).done_column = true  -- preferences are restored after each case
        main_dialog.rebuild(player, true)
        local factory_ids = record_changes(context)

        local main_frame = lib.globals.main_elements(player).main_frame
        local checkbox = gui.require(main_frame, {on_gui_checked_state_changed="checkmark_line", line_id=line.id})
        gui.dispatch(player, checkbox, defines.events.on_gui_checked_state_changed)
        assert(line.done, "The line must be marked done")
        assert_changed(factory_ids, factory, "done toggle")
    end},

    testInterfaceChangedOnCompactDone = {check=function(context)
        local player, factory, line = line_factory(context)
        compact_dialog.rebuild(player, true)
        local factory_ids = record_changes(context)

        local compact_frame = lib.globals.ui_state(player).compact_elements.compact_frame
        local checkbox = gui.require(compact_frame, {on_gui_checked_state_changed="checkmark_compact_line",
            line_id=line.id})
        gui.dispatch(player, checkbox, defines.events.on_gui_checked_state_changed)
        assert(line.done, "The line must be marked done")
        assert_changed(factory_ids, factory, "compact done toggle")
    end},

    testInterfaceChangedOnRename = {check=function(context)
        local player = context.player
        local factory = fixtures.factory(context, "Old name")
        main_dialog.rebuild(player, true)
        local factory_ids = record_changes(context)

        lib.gui.open_dialog(player, {dialog="factory", modal_data={factory_id=factory.id}})
        lib.globals.modal_data(player).modal_elements.factory_name.text = "New name"
        lib.gui.close_dialog(player, "submit")
        assert(factory.name == "New name", "The factory must be renamed, got " .. factory.name)
        assert_changed(factory_ids, factory, "rename")

        -- Saving without changes doesn't raise it again
        lib.gui.open_dialog(player, {dialog="factory", modal_data={factory_id=factory.id}})
        lib.gui.close_dialog(player, "submit")
        assert_changed(factory_ids, factory, "unchanged save")
    end}
}
