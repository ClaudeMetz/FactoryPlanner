local _slots = {}

local slot_colors = {  -- lighter shades of the slot backgrounds for text on tooltips
    green = "#82B970", teal = "#66ACA7", blue = "#7599C9", purple = "#A095CF",
    pink = "#CB86C5", orange = "#D49B65", red = "#DF7878", yellow = "#C7BE69"
}

---@param color string
---@param text LocalisedString
---@return LocalisedString
function _slots.text(color, text)
    return {"", "[color=" .. slot_colors[color] .. "]", text, "[/color]"}
end

---@param item SimpleItem
---@param target boolean
---@param category SolverItemCategory
---@return string style
---@return LocalisedString? note
function _slots.style(item, target, category)
    if target then return "fflib_slot_button_green", _slots.text("green", {"fp.target"}) end
    local tolerance = item.amount * MAGIC_NUMBERS.margin_of_error
    if item.required_amount and item.amount - item.required_amount > tolerance then
        local note = category == "products" and "fp.surplus" or "fp.imported"
        return "fflib_slot_button_teal", _slots.text("teal", {note})
    end
    return "fflib_slot_button_default", nil
end

---@param name LocalisedString
---@param note LocalisedString?
---@param ... LocalisedString? Lines in display order, skipping absent values
---@return LocalisedString
function _slots.tooltip(name, note, ...)
    local title = note and {"fp.tt_title_with_note", name, note} or {"fp.tt_title", name}
    local tooltip = {"", title}
    for i = 1, select("#", ...) do
        local line = select(i, ...)
        if line then table.insert(tooltip, {"", "\n", line}) end
    end
    return tooltip
end

---@param temperature number?
---@param note LocalisedString?
---@param data TemperatureData? Omit the accepted range in compact view
---@param configurable boolean?
---@return LocalisedString? note
---@return LocalisedString? details
function _slots.temperature_details(temperature, note, data, configurable)
    local range = data and data.annotation and {"fp.accepted_temperature", data.annotation} or nil
    if temperature == nil then
        local warning = _slots.text("red", {"fp.no_temperature_configured"})
        return note, range and {"", warning, "\n", range} or warning
    end

    local value = {"fp.temperature_value", temperature}  ---@type LocalisedString
    if configurable then value = _slots.text("blue", value) end
    return note and {"fp.temperature_with_note", value, note} or value, range
end

---@param recipe Recipe
---@param category SolverItemCategory
---@param proto FPItemPrototype
---@param amount LocalisedString?
---@param show_range boolean?
---@return LocalisedString
function _slots.catalyst_tooltip(recipe, category, proto, amount, show_range)
    local note = _slots.text("pink", {"fp.catalyst"})  ---@type LocalisedString?
    local temperature_line  ---@type LocalisedString?
    -- Only ingredient catalysts use the base fluid prototype
    if category == "ingredients" and proto.type == "fluid" then
        local data = show_range and recipe.temperature_data[proto.name] or nil
        note, temperature_line = _slots.temperature_details(recipe:get_temperature(proto), note, data)
    end
    return _slots.tooltip(proto.localised_name, note, amount, temperature_line)
end

---@param fuel Fuel
---@param amount LocalisedString?
---@param show_range boolean?
---@param performance_line LocalisedString?
---@return string style
---@return LocalisedString tooltip
function _slots.fuel(fuel, amount, show_range, performance_line)
    local proto = fuel.proto  ---@as FPFuelPrototype
    local style = "fflib_slot_button_purple"
    local note = _slots.text("purple", {"fp.pu_fuel", 1})  ---@type LocalisedString?
    local temperature_line  ---@type LocalisedString?
    if proto.type == "fluid" then
        if fuel.temperature == nil then style = "fflib_slot_button_red" end
        note, temperature_line = _slots.temperature_details(fuel.temperature, note, show_range and fuel.temperature_data or nil)
    end
    return style, _slots.tooltip(proto.localised_name, note, amount, temperature_line, performance_line)
end

return _slots
