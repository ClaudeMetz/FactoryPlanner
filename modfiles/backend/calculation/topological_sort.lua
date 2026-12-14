local _topological_sort = {}

---@class SortNode
---@field id ObjectID
---@field products SolverMap
---@field edges SortEdge[]
---@field visited boolean?
---@field explored boolean?

---@class SortEdge
---@field item_key SolverItemKey
---@field src integer
---@field dst integer

--- Returns the reverse topological order of the lines in the given floor.
--- Treat lines as nodes and items as `product -> ingredient` edges
---@param player LuaPlayer
---@param floor Floor
---@return ObjectID[]
function _topological_sort.sort_floor(player, floor)
    local factory = lib.get_ancestor(floor, "Factory")  ---@as Factory
    local nodes = {}  ---@type table<integer, SortNode>
    local consumers = {}  ---@type table<SolverItemKey, integer[]>

    for line_object in floor:iterator() do
        -- Keep the defining recipe first, even if another line consumes its output
        local products, ingredients = {}, {}
        if floor.level == 1 or line_object ~= floor.first then
            products, ingredients = solver.get_line_flows(player, factory, line_object)
        end
        table.insert(nodes, {id=line_object.id, products=products, edges={}})
        for item_key in pairs(ingredients) do
            consumers[item_key] = consumers[item_key] or {}
            table.insert(consumers[item_key], #nodes)
        end
    end

    -- Generate the graph
    for index, node in pairs(nodes) do
        for item_key in pairs(node.products) do
            for _, neighbor_index in ipairs(consumers[item_key] or {}) do
                if neighbor_index ~= index then
                    local edge = {
                        item_key = item_key,
                        src = index,
                        dst = neighbor_index
                    }  ---@as SortEdge

                    table.insert(node.edges, edge)
                end
            end
        end
    end

    local order = {}   ---@type ObjectID[]
    local cycled_items = {}   ---@type table<SolverItemKey, true>

    ---@param index integer
    ---@param path SortEdge[]
    ---@return SortEdge? cycling_edge
    local function depth_first_search(index, path)
        local node = nodes[index]

        if node.explored then
            return
        elseif node.visited then  -- loop detected
            local cycling_edge  ---@type SortEdge
            for i = #path, 1, -1 do
                local edge = path[i]

                -- If this cycle contains an item that was looped before, prefer to break it there
                if cycled_items[edge.item_key] then cycling_edge = edge end

                if edge.src == index then  -- reached the start of the cycle
                    cycling_edge = cycling_edge or edge
                    cycled_items[cycling_edge.item_key] = true
                    return cycling_edge
                end
            end
        end

        -- Visit all the neighbours (depth first)
        node.visited = true
        for _, edge in pairs(node.edges) do
            if not cycled_items[edge.item_key] then
                table.insert(path, edge)
                local cycling_edge = depth_first_search(edge.dst, path)
                table.remove(path)

                -- In the case of cycling, break the cycle on the selected edge
                if cycling_edge and cycling_edge ~= edge then
                    node.visited = nil
                    return cycling_edge
                end
            end
        end

        -- Add this node after all neighbors were explored
        table.insert(order, node.id)
        node.explored = true
    end

    for index, node in pairs(nodes) do
        if not node.explored then depth_first_search(index, {}) end
    end

    return order
end

return _topological_sort
