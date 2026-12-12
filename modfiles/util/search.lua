local _search = {}

---@alias SearchCategory ItemType | "recipe" | "machine" | "module" | "beacon"
---@alias SearchVisitor fun(category: SearchCategory, name: string): boolean

---@param term string
---@param translations TranslationTables
---@return SearchVisitor
function _search.matcher(term, translations)
    return function(category, name)
        if name == term then return true end

        local dictionary = translations[category]
        local label = dictionary and dictionary[name]
        return label ~= nil and helpers.multilingual_to_lower(label):find(term, 1, true) ~= nil
    end
end

return _search
