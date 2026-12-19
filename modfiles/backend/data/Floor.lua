local Object = require("backend.data.Object")
local Line = require("backend.data.Line")
local SimpleItem = require("backend.data.SimpleItem")
local topological_sort = require("backend.calculation.topological_sort")

---@alias LineObject Line | Floor
---@alias LineParent Factory | Floor

---@class ItemWeight
---@field proto FPItemPrototype | FPPackedPrototype
---@field quality_proto (FPQualityPrototype | FPPackedPrototype)?
---@field weight integer

---@class Floor: Object, ObjectMethods
---@field class "Floor"
---@field parent LineParent
---@field next LineObject?
---@field previous LineObject?
---@field level integer
---@field first LineObject?
---@field products SimpleItem[]
---@field ingredients SimpleItem[]
---@field machine_amount integer
---@field solver SolverName
---@field solver_error SolverStatus?
---@field is_linearly_dependent boolean?
---@field gaussian_free_items SimpleItem[]
---@field linear_dependence_data LinearDependanceData?
---@field simplex_item_weights ItemWeight[]
---@field solver_result_cache FloorResult?
---@field current_location FPLocationPrototype?
local Floor = Object.methods()
Floor.__index = Floor
script.register_metatable("Floor", Floor)

---@param level integer
---@param solver_name SolverName
---@return Floor
local function init(level, solver_name)
    local object = Object.init({
        level = level,
        solver = solver_name,
        first = nil,

        products = {},
        ingredients = {},
        machine_amount = 0,

        linear_dependence_data = nil,
        gaussian_free_items = {},
        simplex_item_weights = {},
        solver_result_cache = nil,
        current_location = nil,  -- determined on demand
    }, "Floor", Floor)  ---@as Floor
    return object
end


function Floor:index()
    OBJECT_INDEX[self.id] = self
    for line in self:iterator() do line:index() end
end

-- Visit searchable prototypes until the visitor returns true
---@param visit SearchVisitor
---@return boolean
function Floor:visit_searchable(visit)
    for child in self:iterator() do
        if child:visit_searchable(visit) then return true end
    end
    return false
end


---@param line LineObject
---@param relative_object LineObject?
---@param direction NeighbourDirection?
function Floor:insert(line, relative_object, direction)
    line.parent = self
    self:_insert(line, relative_object, direction)
end

---@param line LineObject
---@param preserve boolean?
function Floor:remove(line, preserve)
    line.parent = nil
    self:_remove(line)

    if preserve or self.level == 1 then return end
    ---@cast self.first -nil

    -- Convert floor to line in parent if only defining line remains
    if self.first.next == nil then self.parent:replace(self, self.first) end
end

---@param line LineObject
---@param new_line LineObject
function Floor:replace(line, new_line)
    line.parent = nil
    new_line.parent = self
    self:_replace(line, new_line)
end


---@param line LineObject
---@param relative_object LineObject
---@param direction NeighbourDirection
function Floor:move(line, relative_object, direction)
    self:_remove(line)
    self:_insert(line, relative_object, direction)
end

---@param line LineObject
---@param direction NeighbourDirection
---@param spots integer?
function Floor:shift(line, direction, spots)
    -- Preserve the recipe defining a subfloor as its first line
    if self.level > 1 then
        if line == self.first then return end

        if direction == "previous" then
            local available = self:count(nil, line.previous, "previous") - 1
            ---@cast available integer
            if not spots or spots > available then spots = available end
        end
    end

    self:_shift(line, direction, spots)
end


---@return LineObject?
function Floor:find_last()
    return self:_find_last()  ---@as LineObject?
end

---@param filter ObjectFilter?
---@param pivot LineObject?
---@param direction NeighbourDirection?
---@return fun(): LineObject?
function Floor:iterator(filter, pivot, direction)
    return self:_iterator(filter, pivot, direction)
end

---@param filter ObjectFilter?
---@param pivot LineObject?
---@param direction NeighbourDirection?
---@return number count
function Floor:count(filter, pivot, direction)
    return self:_count(filter, pivot, direction)
end

---@param player LuaPlayer
function Floor:sort(player)
    local sorted_lines = topological_sort.sort_floor(player, self)
    self.first = nil

    local previous = nil  ---@type LineObject?
    for _, line in ipairs(sorted_lines) do
        self:insert(line, previous, "next")
        previous = line
    end
end


---@alias ComponentDataSet { proto: LuaItemPrototype, quality_proto: FPQualityPrototype, amount: integer }

---@class ComponentData
---@field machines table<string, ComponentDataSet>
---@field modules table<string, ComponentDataSet>

-- Returns the machines and modules needed to actually build this floor
---@param skip_done boolean
---@param component_table ComponentData?
---@return ComponentData components
function Floor:get_component_data(skip_done, component_table)
    local components = component_table or {machines={}, modules={}}

    ---@param table table<string,ComponentDataSet>
    ---@param item_name string?
    ---@param quality_proto FPQualityPrototype
    ---@param amount integer
    local function add_component(table, item_name, quality_proto, amount)
        if item_name == nil then return end  -- built_by_item_name can be nil
        local proto = prototypes.item[item_name]
        if proto == nil then return end

        local combined_name = item_name .. "-" .. quality_proto.name
        local component = table[combined_name]
        if component == nil then
            table[combined_name] = {proto = proto, quality_proto = quality_proto, amount = amount}
        else
            component.amount = component.amount + amount
        end
    end

    ---@param object Machine | Beacon
    ---@param amount integer
    local function add_machine(object, amount)
        ---@cast object.quality_proto FPQualityPrototype
        add_component(components.machines, object.proto.built_by_item_name, object.quality_proto, amount)

        for module in object.module_set:iterator() do
            ---@cast module.proto FPModulePrototype
            ---@cast module.quality_proto FPQualityPrototype
            add_component(components.modules, module.proto.name, module.quality_proto, amount * module.amount)
        end
    end

    for line in self:iterator() do
        if line.class == "Floor" then  ---@cast line Floor
            line:get_component_data(skip_done, components)

        elseif not skip_done or not line.done then
            local machine = line.machine
            local ceil_machine_amount = math.ceil(machine.amount - MAGIC_NUMBERS.margin_of_error)
            add_machine(machine, ceil_machine_amount)

            if line.beacon then
                local total_amount = line.beacon:get_total_amount()
                if total_amount then
                    local ceil_total_amount = math.ceil(total_amount - MAGIC_NUMBERS.margin_of_error)
                    add_machine(line.beacon, ceil_total_amount)
                end
            end
        end
    end

    return components
end


---@return boolean any_found
function Floor:any_lines_not_marked_done()
    for line in self:iterator() do
        if line.class == "Floor" then  ---@cast line Floor
            local result = line:any_lines_not_marked_done()
            if result then return true end
        else
            if not line.done then return true end
        end
    end
    return false
end


---@param player LuaPlayer
---@return boolean changed
function Floor:refresh_lines(player)
    local changed = false
    for line in self:iterator() do
        if line.class == "Floor" then  ---@cast line Floor
            changed = line:refresh_lines(player) or changed
        else  ---@cast line Line
            changed = line:refresh_line(player) or changed
        end
    end
    return changed
end

function Floor:reset_location()
    self.current_location = nil
    for line in self:iterator() do
        if line.class == "Floor" then  ---@cast line Floor
            line:reset_location()
        end
    end
end

---@return FPLocationPrototype
function Floor:get_current_location()
    if not self.current_location then
        local district = lib.get_ancestor(self, "District")  ---@as District
        self.current_location = district.location_proto  ---@as FPLocationPrototype
    end
    ---@cast self.current_location -nil
    return self.current_location
end

---@alias FloorStatus "disabled" | "linearly_dependent" | "solver_error"

--- Returns why this floor doesn't produce anything, or nil if it does
---@return FloorStatus?
function Floor:get_status()
    if self.first--[[@cast -nil]]:get_status() == "disabled" then return "disabled" end

    for line_object in self:iterator() do
        if line_object.class == "Floor" and line_object:get_status() == "solver_error" then return "solver_error" end
    end

    if self.solver_error then return "solver_error" end
    if self.is_linearly_dependent then return "linearly_dependent" end

    return nil
end

---@param solver_name SolverName
---@param recursive boolean?
---@return boolean changed
function Floor:set_solver(solver_name, recursive)
    local changed = self.solver ~= solver_name
    self.solver = solver_name
    if not recursive then return changed end

    for line in self:iterator() do
        if line.class == "Floor" and line:set_solver(solver_name, true) then
            changed = true
        end
    end

    return changed
end

---@param recurse_direction ("top" | "bottom")?
function Floor:clear_solver_cache(recurse_direction)
    self.linear_dependence_data = nil
    self.solver_result_cache = nil

    if recurse_direction == "top" and self.parent.class == "Floor" then
        self.parent--[[@as Floor]]:clear_solver_cache(recurse_direction)
    elseif recurse_direction == "bottom" then
        for floor in self:iterator({class="Floor"}) do
            floor--[[@as Floor]]:clear_solver_cache(recurse_direction)
        end
    end
end

---@param object CopyableObject
---@return boolean success
---@return string? error
function Floor:paste(object)
    if object.class == "Line" or object.class == "Floor" then
        self:insert(object--[[@as LineObject]])
        return true, nil
    else
        return false, "incompatible_class"
    end
end


---@alias PackedLineObject PackedLine | PackedFloor

---@class PackedItemWeight
---@field proto FPPackedPrototype
---@field quality_proto FPPackedPrototype?
---@field weight integer

---@class PackedFloor: PackedObject
---@field class "Floor"
---@field level integer
---@field lines PackedLineObject[]
---@field solver SolverName
---@field products PackedSimpleItem[]?
---@field ingredients PackedSimpleItem[]?
---@field gaussian_free_items PackedSimpleItem[]
---@field simplex_item_weights PackedItemWeight[]

---@param full boolean
---@return PackedFloor packed_self
function Floor:pack(full)
    local weights = {}  ---@type PackedItemWeight[]
    for _, entry in ipairs(self.simplex_item_weights) do
        table.insert(weights, {
            proto = entry.proto.simplified and entry.proto--[[@as FPPackedPrototype]]
                or prototyper.util.simplify_prototype(entry.proto, "type"),
            quality_proto = entry.quality_proto and (entry.quality_proto.simplified and entry.quality_proto--[[@as FPPackedPrototype]]
                or prototyper.util.simplify_prototype(entry.quality_proto)) or nil,
            weight = entry.weight
        })
    end

    return {
        class = self.class,
        level = self.level,
        solver = self.solver,
        lines = self:_pack(full),

        products = (full) and SimpleItem.pack_items(self.products) or nil,
        ingredients = (full) and SimpleItem.pack_items(self.ingredients) or nil,

        gaussian_free_items = SimpleItem.pack_items(self.gaussian_free_items),
        simplex_item_weights = weights,
    }
end

---@param packed_self PackedFloor
---@return Floor floor
local function unpack(packed_self)
    local unpacked_self = init(packed_self.level, packed_self.solver)

    ---@param line PackedLineObject
    ---@return LineObject line
    local function unpacker(line)
        return (line.class == "Floor") and unpack(line--[[@as PackedFloor]]) or Line.unpack(line--[[@as PackedLine]])
    end
    unpacked_self.first = Object.unpack(packed_self.lines, unpacker, unpacked_self)  ---@as LineObject

    -- Gaussian free items will be automatically unpacked by the validation process
    unpacked_self.gaussian_free_items = packed_self.gaussian_free_items  ---@as SimpleItem[]

    for _, entry in ipairs(packed_self.simplex_item_weights) do
        table.insert(unpacked_self.simplex_item_weights, {proto=entry.proto, weight=entry.weight})
    end

    return unpacked_self
end


---@param player LuaPlayer
---@return boolean valid
function Floor:validate(player)
    self.valid = self:_validate(player)

    -- Invalid free items are dropped, they don't invalidate the floor
    self.gaussian_free_items = SimpleItem.unpack_items(
        self.gaussian_free_items  ---@as PackedSimpleItem[]
    )

    self.current_location = nil  -- reset cached value

    for _, entry in ipairs(self.simplex_item_weights) do
        entry.proto = prototyper.util.validate_prototype_object(entry.proto, "type")  ---@as FPItemPrototype | FPPackedPrototype
        self.valid = (not entry.proto.simplified) and self.valid
        entry.quality_proto = entry.quality_proto and prototyper.util.validate_prototype_object(entry.quality_proto) or nil  ---@as (FPQualityPrototype | FPPackedPrototype)?
        self.valid = self.valid and not (entry.quality_proto and entry.quality_proto.simplified)
    end

    return self.valid
end

---@param player LuaPlayer
---@return boolean success
function Floor:repair(player)
    local pivot = self.first
    if self.level > 1 and self.first and not self.first.valid then
        local line_valid = self.first:repair(player)
        -- If the defining line can't be repaired, the floor is dead
        if not line_valid then return false end
        pivot = self.first.next
    end

    local weights = self.simplex_item_weights
    for index = #weights, 1, -1 do
        if weights[index].proto.simplified or
                (weights[index].quality_proto and weights[index].quality_proto.simplified) then
            table.remove(weights, index)
        end
    end

    if pivot then self:_repair(player, pivot) end
    self.valid = true

    return self.valid
end

return {init = init, unpack = unpack}
