---@diagnostic disable

local fixtures = require("fixtures")
local helpers = require("helpers")
local gui = helpers.gui
local tests = {}

tests.productivity = {check=function(context)
    local player = context.player
    local factory = fixtures.factory(context, "recipe productivity")
    factory.productivity_boni["custom-mining"] = MAGIC_NUMBERS.effect_precision / 2
    main_dialog.rebuild(player, true)
    lib.gui.open_dialog(player, {dialog="utility"})
    assert(not lib.globals.modal_elements(player).productivity_boni_box,
        "An unused override should not show the productivity panel")
    lib.gui.close_dialog(player, "cancel")

    local subfloor = context.classes.Floor.init(2, factory.top_floor.solver)
    factory.top_floor:insert(subfloor)
    local drill = helpers.find_machine("electric-mining-drill")
    fixtures.line(context, subfloor, "impostor-iron-ore", drill)
    fixtures.line(context, subfloor, "impostor-copper-ore", drill)
    fixtures.target(context, factory, "iron-ore", "product", {type="amount", amount=10})
    factory.parent:insert(context.classes.Factory.init("Import source", "sequential"))
    solver.update(player, factory)
    lib.gui.open_dialog(player, {dialog="utility"})
    local elements = lib.globals.modal_elements(player)
    local sections = elements.content_frame.children
    assert(sections[2] == elements.productivity_boni_box and sections[3] == elements.blueprints_box,
        "Productivity should appear directly above blueprints")
    local bonuses = elements.productivity_boni_table
    local field = gui.require(bonuses, {on_gui_text_changed="productivity_bonus", recipe_name="custom-mining"})
    assert(tonumber(field.text) == 50, "Nested mining recipes should share the saved override")
    local rows = elements.productivity_boni_box.children
    assert(rows[2] == elements.import_section and rows[3] == bonuses, "Import should open below the title")
    assert(not elements.import_section.visible, "Import should start collapsed")
    local toggle = gui.require(rows[1], {on_gui_click="toggle_productivity_import"})
    gui.click(player, toggle)
    assert(elements.import_section.visible and elements.factory_dropdown.selected_index == 1, "Expected a selected import source")
    gui.click(player, toggle)
    assert(not elements.import_section.visible, "Import should collapse without changing overrides")
    factory.productivity_boni["custom-research"] = MAGIC_NUMBERS.effect_precision
    gui.click(player, gui.require(rows[1], {on_gui_click="reset_productivity_boni"}))
    assert(not factory.productivity_boni["custom-mining"], "One click should clear the mining override")
    assert(factory.productivity_boni["custom-research"] == MAGIC_NUMBERS.effect_precision,
        "Reset should preserve hidden overrides")
    lib.gui.close_dialog(player, "cancel")
end}

tests.beacon = {check=function(context)
    local player, classes = context.player, context.classes
    local factory = fixtures.factory(context, "folded-out beacon")
    local top = factory.top_floor
    local subfloor = classes.Floor.init(2, top.solver)
    top:insert(subfloor)
    local line = fixtures.line(context, subfloor, "iron-gear-wheel",
        helpers.find_machine("assembling-machine-2"))
    local beacon = classes.Beacon.init(line, prototyper.util.find("beacons", "beacon"))
    beacon.amount = 1
    local module = classes.Module.init(prototyper.util.find("modules", "speed-module", "speed"),
        1, defaults.get_fallback("qualities").proto)
    beacon.module_set:insert(module)
    beacon.module_set:normalize({effects=true})
    line:set_beacon(beacon)
    fixtures.target(context, factory, "iron-gear-wheel", "product", {type="amount", amount=10})
    solver.update(player, factory)
    local original_amount = line.machine.amount
    assert(original_amount > 0 and subfloor.solver_result_cache, "Expected a solved and cached subfloor")

    lib.globals.preferences(player).fold_out_subfloors = true
    main_dialog.rebuild(player, true)
    local frame = lib.globals.main_elements(player).main_frame
    gui.click(player, gui.require(frame, {on_gui_click="act_on_line_beacon", beacon_id=beacon.id}))
    local amount = lib.globals.modal_elements(player).beacon_amount
    amount.text = "8"
    gui.dispatch(player, amount, defines.events.on_gui_text_changed)
    gui.dispatch(player, amount, defines.events.on_gui_confirmed)

    assert(beacon.amount == 8, "Expected the edited beacon count")
    assert(lib.context.get(player, "Floor") == top, "Expected to stay on the top floor")
    assert(line.machine.amount < original_amount, "Extra beacons must reduce the nested line's machine count")
end}

-- Input target results
do
    local helpers = require("helpers")
    local arrange = require("fixtures").input

    local cases = {}
    cases.testPriorityItemColor = {check=function(context)
        local build, player = arrange(context), context.player
        local factory = build.factory("sequential")
        local line = build.line(factory.top_floor, "plate")
        for _, item in ipairs{{"iron-ore", "ingredient"}, {"iron-plate", "product"}} do
            local target = build.target(factory, item[1], item[2], 10)
            line.recipe.priority_item = target.proto
            local function check_priority(fixed_count)
                line.machine.fixed_count = fixed_count
                solver.update(player, factory)
                main_dialog.rebuild(player, false)
                local ui = lib.globals.ui_state(player)
                local button = gui.require(ui.main_elements.main_frame, {on_gui_click="act_on_line_item",
                    line_id=line.id, item_category=item[2], item_index=1})
                assert(button.style.name == "fflib_slot_button_green")
                local tooltip = ui.tooltips.production_table[button.index]
                if fixed_count then
                    assert(tooltip[4] == nil, "A fixed machine count should suppress item priority")
                else
                    assert(tooltip[4][3][3][1] == "fp.item_prioritized")
                end
            end

            check_priority(2)
            check_priority(nil)
            compact_dialog.rebuild(player, false)
            local compact = gui.require(lib.globals.ui_state(player).compact_elements.compact_frame,
                {on_gui_click="act_on_compact_item", line_id=line.id, item_category=item[2] .. "s", item_index=1})
            assert(compact.style.name == "fflib_slot_button_green")
            factory:remove(target)
        end
    end}

    for _, solver_name in ipairs{"sequential", "simplex", "gaussian"} do
        cases["testSatisfiedInputPresentation_" .. solver_name] = {check=function(context)
            local build = arrange(context)
            local c, player, classes = helpers.collector(), context.player, context.classes
            local f = build.factory(solver_name)
            local plate = build.line(f.top_floor, "plate")
            local ore = build.target(f, "iron-ore", "ingredient", 20)
            solver.update(player, f)
            c.close(ore.amount, 20, solver_name .. " ingredient achieved amount")
            c.close(plate.machine.amount, 10, solver_name .. " input-paced machines")
            c.close(build.find(f.top_floor.ingredients, "iron-ore").required_amount, 20, solver_name .. " top allocation")
            c.close(build.find(plate.ingredients, "iron-ore").target_amount, 20, solver_name .. " line allocation")
            main_dialog.rebuild(player, false)
            local output = gui.require(lib.globals.main_elements(player).main_frame,
                {on_gui_click="act_on_line_item", line_id=plate.id, item_category="product"})
            c.check(output.style.name == "fflib_slot_button_teal", "Unrequested plates should be teal")
            local count = 0
            for _, button in pairs(lib.globals.main_elements(player).item_boxes.ingredient_item_table.children) do
                if button.sprite == "item/iron-ore" then
                    count = count + 1
                    c.check(button.tags.item_id == ore.id and button.style.name == "fflib_slot_button_green",
                        solver_name .. " satisfied consumption must be represented by its target")
                end
            end
            c.check(count == 1, solver_name .. " must not duplicate a satisfied ingredient")

            c.done()
        end}
    end
    for _, solver_name in ipairs{"sequential", "simplex"} do
        cases["testExcessInputPresentation_" .. solver_name] = {check=function(context)
            local build = arrange(context)
            local c, player, classes = helpers.collector(), context.player, context.classes
            local f = build.factory(solver_name)
            local plate = build.line(f.top_floor, "plate")
            local ore = build.target(f, "iron-ore", "ingredient", 10)
            local output = build.target(f, "iron-plate", "product", 0)
            output.definition = {type="machines", machine_count=8}
            solver.update(player, f)
            c.close(ore.amount, 16, solver_name .. " excess consumption")
            local calculated = build.find(f.top_floor.ingredients, "iron-ore")
            c.close(calculated.required_amount, 10, solver_name .. " capped target share")
            c.close(calculated:get_remaining_amount(), 6, solver_name .. " excess consumption remainder")
            main_dialog.rebuild(player, false)
            compact_dialog.rebuild(player, false)
            local count = 0
            for _, button in pairs(lib.globals.main_elements(player).item_boxes.ingredient_item_table.children) do
                if button.sprite == "item/iron-ore" then
                    count = count + 1
                    if button.tags.item_index then
                        c.check(button.style.name == "fflib_slot_button_default", "Top-level excess ore should stay neutral")
                        c.close(button.number, item_views.process_item(player, ore.proto, 6, nil),
                            solver_name .. " GUI shows only excess consumption")
                    end
                end
            end
            c.check(count == 2, solver_name .. " excess consumption must have a separate remainder")
            c.done()
        end}
    end
    tests.inputs = cases
end

-- Machine targets
do
    local machine_fixture = require("fixtures").machine
    local gui = require("helpers").gui

    tests.machines = {
        testCompactItemFiltersBlueprint = {check=function(context)
            local f = machine_fixture(context)
            local player = f.player
            solver.update(player, f.factory)
            compact_dialog.rebuild(player, false)
            local root = lib.globals.ui_state(player).compact_elements.compact_frame
            local button = gui.require(root, {on_gui_click="act_on_compact_item", line_id=f.first.id,
                item_category="products", item_index=1})
            local cursor = player.cursor_stack
            cursor.set_stack{name="blueprint"}
            local direction = defines.direction.east
            cursor.set_blueprint_entities{{entity_number=1, name="inserter", position={0, 0}, direction=direction}}
            player.add_to_clipboard(cursor)
            player.clear_cursor()
            player.activate_paste()
            assert(player.is_cursor_blueprint(), "Expected an active paste blueprint")
            local item_number = player.cursor_stack.item_number
            gui.click(player, button)
            cursor = player.cursor_stack
            local entity = cursor.get_blueprint_entities()[1]
            assert(entity.filters and entity.filters[1].name == "iron-plate", "Expected an iron plate filter")
            assert(entity.direction == direction, "Expected the blueprint's entity direction to be preserved")
            assert(cursor.item_number == item_number, "Expected to keep the held blueprint and its preview rotation")
        end},
        testCompactItemFilterRejectsMultiEntityLibraryBlueprint = {check=function(context)
            local warning
            local player = {
                is_cursor_empty = function() return false end,
                cursor_stack = context.player.cursor_stack,
                cursor_record = {
                    type = "blueprint",
                    get_blueprint_entities = function()
                        return {{name="inserter"}, {name="inserter"}}
                    end
                },
                create_local_flying_text = function(spec) warning = spec.text end
            }
            assert(not player.cursor_stack.valid_for_read, "Expected an empty cursor stack")
            lib.cursor.filter_entity(player, prototyper.util.find("items", "iron-plate", "item"))
            assert(warning and warning[1] == "fp.no_filterable_cursor", "Expected a filter warning")
        end},
        testMachineRequirementPresentation = {check=function(context)
            local f = machine_fixture(context)
            local classes = context.classes
            solver.update(f.player, f.factory)
            -- Use a solved count distinct from the configured requirement
            f.first.production_ratio, f.first.machine.amount = 7, 7
            main_dialog.rebuild(f.player, false)
            compact_dialog.rebuild(f.player, false)
            local ui = lib.globals.ui_state(f.player)
            local button = gui.require(ui.main_elements.main_frame, {on_gui_click="act_on_line_machine", machine_id=f.first.machine.id})
            assert(button and button.style.name == "fflib_slot_button_blue")
            local tooltip = ui.tooltips.production_table[button.index]
            local requirement = tooltip[3][3][3]
            assert(requirement[1] == "fp.machine_requirement" and requirement[2] == "3.5")
            assert(requirement[4] == nil, "Tooltip must only show the fixed limit")
            local compact_button = gui.require(ui.compact_elements.compact_frame, {on_gui_click="act_on_compact_machine", line_id=f.first.id})
            assert(compact_button.style.name == "fflib_slot_button_default" and compact_button.number == 7)
            local compact_tooltip = ui.tooltips.compact_dialog[compact_button.index]
            assert(compact_tooltip[3][3] == "7" and compact_tooltip[3][5][1] == "fp.pl_machine",
                "Compact view should show the solved machine count")
            f.iron.definition = {type="amount", amount=1}
            f.factory:remove(f.copper)
            solver.update(f.player, f.factory)
            assert(f.first.machine_requirement == nil, "Changing definitions must clear old assignments")
            lib.gui.run_refresh(f.player, "production")
            local button = gui.require(lib.globals.main_elements(f.player).main_frame, {on_gui_click="act_on_line_machine", machine_id=f.first.machine.id})
            assert(button.style.name == "fflib_slot_button_default")
        end},
        testMachineRequirementDialog = {check=function(context)
            local f = machine_fixture(context)
            local player = f.player
            f.first.machine.fixed_count = 2
            solver.update(player, f.factory)
            main_dialog.rebuild(player, false)
            local function open()
                lib.gui.open_dialog(player, {dialog="machine", modal_data={machine_id=f.first.machine.id}})
                return lib.globals.modal_elements(player)
            end

            local elements = open()
            assert(elements.fixed_count_checkbox.state and not elements.fixed_count_checkbox.enabled)
            assert(not elements.fixed_count_textfield.enabled and tonumber(elements.fixed_count_textfield.text) == 3.5)
            lib.gui.close_dialog(player, "submit")
            f.iron.active, f.copper.active = false, false
            solver.update(player, f.factory)
            elements = open()
            local field = elements.fixed_count_textfield
            assert(field.enabled and tonumber(field.text) == 2)
            elements.fixed_count_checkbox.state = false
            gui.dispatch(player, elements.fixed_count_checkbox, defines.events.on_gui_checked_state_changed)
            assert(not field.enabled and field.text == "")
            lib.gui.close_dialog(player, "submit")
            assert(f.first.machine.fixed_count == nil)

            elements = open()
            field = elements.fixed_count_textfield
            assert(not elements.fixed_count_checkbox.state and not field.enabled)
            elements.fixed_count_checkbox.state = true
            gui.dispatch(player, elements.fixed_count_checkbox, defines.events.on_gui_checked_state_changed)
            assert(field.enabled and not elements.dialog_submit_button.enabled)
            field.text = "5/2"
            gui.dispatch(player, field, defines.events.on_gui_text_changed)
            lib.gui.close_dialog(player, "submit")
            assert(f.first.machine.amount == 2.5)
            open()
            lib.gui.close_dialog(player, "cancel")
            assert(f.first.machine.fixed_count == 2.5)
        end},
        testTargetOrderRefreshesMachineRequirement = {check=function(context)
            local f = machine_fixture(context)
            local classes = context.classes
            solver.update(f.player, f.factory)
            main_dialog.rebuild(f.player, false)
            local function move(action)
                local button = gui.require(lib.globals.main_elements(f.player).main_frame, {on_gui_click="act_on_item_box", item_id=f.copper.id})
                gui.click(f.player, button, {button=defines.mouse_button_type.right})
                local menu = lib.globals.ui_state(f.player).context_menu
                gui.click(f.player, gui.require(menu, {action=action}))
            end
            move("move_left")
            assert(f.first.machine_requirement.count == 8, "Moving a target must refresh the chosen count")
            move("move_right")
            assert(f.first.machine_requirement.count == 3.5)
        end},
    }
end

-- Surplus subfloors
do
    local gui = require("helpers").gui
    local helpers = require("helpers")
    local chain = require("fixtures").chain
    local build_factory, add_product, item_amount = chain.build, chain.product, chain.amount

    tests.surplus = {
        testSurplusRecipeCreatesSubfloor = {check=function(context)
            local c, player = helpers.collector(), context.player
            local factory = build_factory(context, {"test-solver-gear", "test-solver-plate"})
            local product = add_product(context.classes, factory, "test-solver-gear", 5)

            solver.update(player, factory)
            local top = factory.top_floor
            local gear_line, plate_line = top.first, top.first.next
            -- Request a coproduct so a consuming gear line can use the 10 plates/s surplus
            local coproduct_line = context.classes.Line.init(
                prototyper.util.find("recipes", "test-solver-plate-with-slag"))
            top:replace(plate_line, coproduct_line)
            coproduct_line:change_machine_to_proto(player,
                prototyper.util.find("machines", "test-solver-machine", "test-solver"))
            add_product(context.classes, factory, "test-solver-slag", 20)
            local consumer = context.classes.Line.init(
                prototyper.util.find("recipes", "test-solver-gear"))
            top:insert(consumer)
            consumer:change_machine_to_proto(player,
                prototyper.util.find("machines", "test-solver-machine", "test-solver"))
            solver.update(player, factory)
            -- Surplus-driven recipes can define subfloors, including nested ones
            main_dialog.rebuild(player, false)
            local frame = lib.globals.main_elements(player).main_frame
            local ore = gui.require(frame, {on_gui_click="act_on_line_item", line_id=coproduct_line.id,
                item_category="ingredient", item_index=1})
            c.check(ore.style.name == "fflib_slot_button_teal", "Imported ore should be teal")
            local input = gui.require(frame, {on_gui_click="act_on_line_item", line_id=consumer.id,
                item_category="ingredient", item_index=1})
            c.check(input.style.name == "fflib_slot_button_default", "Internally supplied plates should stay neutral")
            local button = gui.require(lib.globals.main_elements(player).main_frame,
                {on_gui_click="act_on_line_recipe", line_id=consumer.id})
            assert(button.style.name == "fflib_slot_button_default", "Surplus recipes must use the ordinary recipe button")
            gui.click(player, button)
            local defining_recipe = gui.require(frame, {on_gui_click="act_on_line_recipe", line_id=consumer.id})
            c.check(defining_recipe.style.name == "fflib_slot_button_blue", "The defining recipe should be blue")
            local consumer_floor = consumer.parent
            c.check(consumer_floor ~= top and consumer_floor.first == consumer,
                "clicking a surplus-driven recipe must create its subfloor")
            c.check(helpers.approx(consumer.machine.amount, 5) and helpers.approx(product.amount, 10),
                "consumer subfloor: expected parent surplus to pace 5 gear machines")
            c.done()
        end},
    }
end

return tests
