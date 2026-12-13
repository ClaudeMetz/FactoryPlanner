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

---@param term string?
---@param translations TranslationTables?
---@return (fun(factory: Factory): boolean)?
function _search.factory_matcher(term, translations)
    if not term then return nil end
    local matches = translations and _search.matcher(term, translations)
    return function(factory)
        if helpers.multilingual_to_lower(factory.name):find(term, 1, true) then return true end
        return matches ~= nil and factory.valid and factory:visit_searchable(matches)
    end
end

return _search
