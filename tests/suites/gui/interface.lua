---@diagnostic disable

local fixtures = require("fixtures")
local helpers = require("helpers")

local function call(name, ...)
    return remote.call("fp-interface", name, ...)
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
        local selected = fixtures.factory(context, "Selected")  -- the exported factory doesn't need to be selected

        local export = call("export_factory", player.index, factory.id)
        local current = call("export_current_factory", player.index)
        local c = helpers.collector()
        c.equal(export and export.id, factory.id, "exported id")
        c.equal(export and export.name, "Exported", "exported name")
        c.equal(current and current.id, selected.id, "current factory id")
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

    testInterfaceOpenFactoryRefusals = {check=function(context)
        local player = context.player
        local selected = fixtures.factory(context, "Selected")
        local other = fixtures.factory(context, "Other")
        lib.context.set(player, selected)
        local foreign = context.classes.Factory.init("Foreign", "sequential")
        context.classes.District.init("Unlisted"):insert(foreign)
        local ui_state = lib.globals.ui_state(player)

        assert(call("open_factory", 999, other.id) == false, "Open must refuse an unknown player")
        assert(call("open_factory", player.index, foreign.id) == false, "Open must refuse a foreign factory")

        -- Changing the selection underneath an open modal dialog or context menu would break it
        for field, value in pairs{modal_dialog_type="factory", context_menu={}} do
            ui_state[field] = value
            assert(call("open_factory", player.index, other.id) == false, "Open must refuse with " .. field)
            ui_state[field] = nil
        end
        assert(lib.context.get(player, "Factory") == selected, "Refused opens must keep the selection")
    end},

    testInterfaceOpenFactoryDropsHeldFactory = {check=function(context)
        local player = context.player
        local held = fixtures.factory(context, "Held")
        local district = context.classes.District.init("Outpost")
        lib.globals.player_table(player).realm:insert(district)
        local target = context.classes.Factory.init("Target", "sequential")
        district:insert(target)
        main_dialog.rebuild(player, true)
        local ui_state = lib.globals.ui_state(player)
        ui_state.held_object_id = held.id

        -- Otherwise the target district's list would offer to place a factory from another district
        assert(call("open_factory", player.index, target.id) == true, "Open must succeed")
        assert(ui_state.held_object_id == nil, "Open must drop the held factory")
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
    end}
}
