item_highlights = {}

---@alias ItemHighlightGroups table<string, {button: LuaGuiElement, proper_style: string}[]>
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

---@param state ItemHighlightState
---@param key string
---@param highlighted boolean
local function set_highlight(state, key, highlighted)
    for _, groups in pairs(state.groups) do
        for _, data in ipairs(groups[key] or {}) do
            if data.button.valid then
                data.button.style = highlighted and (data.proper_style .. "_outlined") or data.proper_style
            end
        end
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
---@param proto FPItemPrototype | FPFuelPrototype
---@param name string?
function item_highlights.register(player, button, proto, name)
    local context = button.get_tag("context")  ---@as ItemHighlightContext
    if (context == "production_table" or context == "item_boxes")
        and not lib.globals.preferences(player).highlight_items then return end

    local key = proto.type .. "/" .. (name or proto.name)
    button.set_tag("highlight_key", key)
    button.set_tag("on_gui_hover", "hover_item")
    button.set_tag("on_gui_leave", "leave_item")

    local groups = get_state(player, context).groups[context]
    groups[key] = groups[key] or {}
    table.insert(groups[key], {button=button, proper_style=button.style.name})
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
