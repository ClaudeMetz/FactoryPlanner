local _topological_sort = {}

---@class SortNode
---@field line_object LineObject
---@field products SolverMap
---@field index integer
---@field component LineObject[]?

---@param nodes SortNode[]
---@param consumers table<SolverItemKey, SortNode[]>
---@return LineObject[]
local function sort_nodes(nodes, consumers)
    -- Tarjan's algorithm emits strongly connected components in consumer-first order
    local components = {}  ---@type LineObject[][]
    local stack = {}  ---@type SortNode[]
    local next_index = 1

    ---@param node SortNode
    ---@return integer lowlink
    local function visit(node)
        node.index = next_index
        next_index = next_index + 1
        table.insert(stack, node)

        -- Track the lowest discovery index reached via tree edges and at most one edge back to the stack
        local lowlink = node.index
        for item_key in pairs(node.products) do
            for _, consumer in ipairs(consumers[item_key] or {}) do
                if consumer.index == 0 then
                    lowlink = math.min(lowlink, visit(consumer))
                elseif not consumer.component then  -- still on the stack
                    lowlink = math.min(lowlink, consumer.index)
                end
            end
        end

        -- If no earlier node on the stack is reachable, this node starts the component
        if lowlink == node.index then
            local component = {}  ---@type LineObject[]
            table.insert(components, component)
            repeat
                local member = table.remove(stack)  ---@as SortNode
                member.component = component
            until member == node
        end
        return lowlink
    end

    for _, node in ipairs(nodes) do
        if node.index == 0 then visit(node) end
    end

    -- Populate each component in floor order instead of stack order
    for _, node in ipairs(nodes) do
        table.insert(node.component--[[@cast -nil]], node.line_object)
    end

    local order = {}  ---@type LineObject[]
    for _, component in ipairs(components) do
        for _, line_object in ipairs(component) do table.insert(order, line_object) end
    end
    return order
end

--- Order consumers before producers, preserving floor order within each cycle
---@param player LuaPlayer
---@param floor Floor
---@return LineObject[]
function _topological_sort.sort_floor(player, floor)
    local factory = lib.get_ancestor(floor, "Factory")  ---@as Factory
    local nodes = {}  ---@type SortNode[]
    local consumers = {}  ---@type table<SolverItemKey, SortNode[]>

    for line_object in floor:iterator() do
        -- Keep the defining recipe first, even if another line consumes its output
        local products, ingredients = {}, {}
        if floor.level == 1 or line_object ~= floor.first then
            products, ingredients = solver.get_line_flows(player, factory, line_object)
        end
        local node = {line_object=line_object, products=products, index=0}  ---@type SortNode
        table.insert(nodes, node)
        for item_key in pairs(ingredients) do
            consumers[item_key] = consumers[item_key] or {}
            table.insert(consumers[item_key], node)
        end
    end

    return sort_nodes(nodes, consumers)
end

return _topological_sort
