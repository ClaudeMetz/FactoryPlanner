item_highlights = {}

---@type table<ItemHighlightContext, boolean>
local searchable_contexts = {item_boxes=true, production_table=true, districts_box=true}

---@alias SearchCategory ItemType | "recipe" | "machine" | "module" | "beacon"

---@class ItemHighlightGroup
---@field type string
---@field name string
---@field buttons {button: LuaGuiElement, proper_style: string}[]
---@field matches_search boolean

---@alias ItemHighlightGroups table<string, ItemHighlightGroup>
---@alias ItemHighlightContext "compact_dialog" | "production_table" | "item_boxes" | "districts_box"
---@class ItemHighlightState
---@field groups table<ItemHighlightContext, ItemHighlightGroups>
---@field active_key string?
---@field hovered_button LuaGuiElement?

---@class ItemHighlightTags
---@field context ItemHighlightContext
---@field highlight_key string
---@field on_gui_hover string
---@field on_gui_leave string

---@param player LuaPlayer
---@param context ItemHighlightContext
---@return ItemHighlightState
local function get_state(player, context)
    local ui_state = lib.globals.ui_state(player)
    local elements = ui_state.main_elements
    if context == "compact_dialog" then
        elements = ui_state.compact_elements
    elseif context == "districts_box" then
        elements = ui_state.main_elements.districts_box
    end
    elements.item_highlights = elements.item_highlights or {groups={}}
    return elements.item_highlights
end

---@param group ItemHighlightGroup
---@param hovered boolean
local function update_outline(group, hovered)
    local suffix = ""
    if group.matches_search then suffix = "_search_match"
    elseif hovered then suffix = "_outlined" end
    for _, data in ipairs(group.buttons) do
        data.button.style = data.proper_style .. suffix
    end
end

---@param state ItemHighlightState
---@param key string
---@param hovered boolean
local function set_highlight(state, key, hovered)
    for _, groups in pairs(state.groups) do
        if groups[key] then update_outline(groups[key], hovered) end
    end
end

---@param state ItemHighlightState
local function clear_highlight(state)
    if not state.active_key then return end
    set_highlight(state, state.active_key, false)
    state.active_key, state.hovered_button = nil, nil
end

---@param player LuaPlayer
---@param context ItemHighlightContext
function item_highlights.reset(player, context)
    local state = get_state(player, context)
    -- A partial refresh can destroy the hovered button before its leave event
    clear_highlight(state)
    state.groups[context] = {}
end

---@param player LuaPlayer
---@param button LuaGuiElement
---@param category SearchCategory
---@param name string
---@return ItemHighlightContext context
---@return string key
function item_highlights.register_button(player, button, category, name)
    local context = button.get_tag("context")  ---@as ItemHighlightContext
    local key = category .. "/" .. name
    local groups = get_state(player, context).groups[context]
    groups[key] = groups[key] or {type=category, name=name, buttons={}, matches_search=false}
    table.insert(groups[key].buttons, {button=button, proper_style=button.style.name})
    return context, key
end

---@param player LuaPlayer
---@param button LuaGuiElement
---@param proto FPItemPrototype | FPFuelPrototype
---@param name string?
function item_highlights.register(player, button, proto, name)
    local context, key = item_highlights.register_button(player, button, proto.type, name or proto.name)

    local always_highlight = context == "compact_dialog" or context == "districts_box"
    if always_highlight or lib.globals.preferences(player).highlight_items then
        button.set_tag("highlight_key", key)
        button.set_tag("on_gui_hover", "hover_item")
        button.set_tag("on_gui_leave", "leave_item")
    end
end

---@param groups ItemHighlightGroups
---@param active_key string?
---@param search_term string?
---@param translations TranslationTables?
local function search_groups(groups, active_key, search_term, translations)
    for key, group in pairs(groups) do
        local matched = false
        if search_term and translations then
            local dictionary = translations[group.type]
            local label = dictionary and dictionary[group.name]
            matched = group.name == search_term
                or (label ~= nil and helpers.multilingual_to_lower(label):find(search_term, 1, true) ~= nil)
        end

        if group.matches_search ~= matched then
            group.matches_search = matched
            update_outline(group, key == active_key)
        end
    end
end

---@param player LuaPlayer
---@param context ItemHighlightContext?
function item_highlights.apply_search(player, context)
    local player_table = lib.globals.player_table(player)
    local search_term = player_table.ui_state.main_elements.title_bar.search_term

    for panel in pairs(searchable_contexts) do
        if not context or panel == context then
            local state = get_state(player, panel)
            local groups = state.groups[panel]
            if groups then search_groups(groups, state.active_key, search_term, player_table.translation_tables) end
        end
    end
end

---@param player LuaPlayer
---@param button LuaGuiElement
---@param line LineObject
---@param proto FPItemPrototype
---@param category "products" | "ingredients"
function item_highlights.register_line_item(player, button, line, proto, category)
    local name = proto.name
    if line.class == "Line" and category == "ingredients" then
        name = line--[[@as Line]].recipe:get_name_with_temperature(proto)
    end
    item_highlights.register(player, button, proto, name)
end

---@param player LuaPlayer
---@param tags ItemHighlightTags
---@param event EventData.on_gui_hover | EventData.on_gui_leave
local function handle_hover_change(player, tags, event)
    local state = get_state(player, tags.context)
    if event.name == defines.events.on_gui_hover then
        if state.active_key ~= tags.highlight_key then
            clear_highlight(state)
            set_highlight(state, tags.highlight_key, true)
            state.active_key = tags.highlight_key
        end
        state.hovered_button = event.element
    elseif state.hovered_button == event.element then
        clear_highlight(state)
    end
end

-- ** EVENTS **
local listeners = {}  ---@type ListenerDefinitions

listeners.gui = {
    on_gui_hover = {
        {
            name = "hover_item",
            handler = function(player, tags, event)
                ---@cast tags ItemHighlightTags
                ---@cast event EventData.on_gui_hover
                handle_hover_change(player, tags, event)
                main_dialog.set_tooltip(player, event.element, tags)
            end
        }
    },
    on_gui_leave = {
        {
            name = "leave_item",
            handler = handle_hover_change
        }
    }
}  ---@as GUIListenerDefinition

return { listeners }
