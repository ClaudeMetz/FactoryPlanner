# Data Interface Docs

Factory Planner offers a remote interface to read or write certain parts of its user data. This lists and explains these interfaces.

Note that if there's some data you'd like to see exposed, please open a Github issue and we'll go from there.

## Index

- [`export_current_factory`](#export_current_factory)
- [`get_factories`](#get_factories)
- [`export_factory`](#export_factory)
- [`open_factory`](#open_factory)
- [`export_preferences`](#export_preferences)
- [`import_preferences`](#import_preferences)
- [`fp_factory_changed`](#fp_factory_changed) (event)

## `export_current_factory`

**Availability:** from `2.1.3`

This interface returns the given player's currently selected Factory as a portable table. This uses the same format as Factory Planner's export strings do, but also includes solver results such as machine counts, and products and ingredients.

The interface expects a player index as an argument. If the player doesn't exist, hasn't been initialized yet, or has no factories, it returns `nil`. Otherwise, it returns the factory table (whose format is not documented here). From `2.1.24` on, the table also contains the factory's `id`, which can be used with the interfaces below.

### Example

```lua
local current_factory = remote.call("fp-interface", "export_current_factory", player.index})
```

## `get_factories`

**Availability:** from `2.1.24`

This interface returns a list of all of the given player's factories, in the order they appear in, including archived ones. Each factory is a table with the following fields:

- `id`: The factory's ID, which doesn't change when the factory is renamed or moved to another district.
- `name`: The factory's name, which can contain rich text.
- `district`: The name of the district the factory is in.
- `archived`: Whether the factory is archived.

The interface expects a player index as an argument. If the player doesn't exist, or hasn't been initialized yet, it returns `nil`.

### Example

```lua
for _, factory in pairs(remote.call("fp-interface", "get_factories", player.index) or {}) do
    game.print(factory.id .. ": " .. factory.name)
end
```

## `export_factory`

**Availability:** from `2.1.24`

This interface returns the given factory as a portable table, in the same format as [`export_current_factory`](#export_current_factory) does. The factory doesn't need to be the one currently selected. If a recalculation is still pending for it, the table reflects the previous one, and [`fp_factory_changed`](#fp_factory_changed) is raised once the recalculation runs.

The interface expects a player index and a factory ID as arguments. If the player doesn't exist, hasn't been initialized yet, or the factory doesn't exist or belong to the player, it returns `nil`.

### Example

```lua
local factory = remote.call("fp-interface", "export_factory", player.index, factory_id)
```

## `open_factory`

**Availability:** from `2.1.24`

This interface selects the given factory and shows it to the player, either in the main or the compact interface, depending on which one they're using.

The interface expects a player index and a factory ID as arguments. It returns `true` if the factory was opened. It returns `false` if the player doesn't exist, hasn't been initialized yet, the factory doesn't exist or belong to the player, or if the player currently has a Factory Planner dialog (other than the main interface) or context menu open. It also returns `false` for an invalid factory while the player uses the compact interface, as that can't show invalid factories.

### Example

```lua
remote.call("fp-interface", "open_factory", player.index, factory_id)
```

## `export_preferences`

**Availability:** from `2.1.3`

This interface returns the given player's preferences as a table. This does not include any prototype-related preferences.

The interface expects a player index as an argument. If the player doesn't exist, or hasn't been initialized yet, it returns `nil`. Otherwise, it returns the preferences table (whose format is not documented here).

### Example

```lua
local preferences_table = remote.call("fp-interface", "export_preferences", player.index})
```

## `import_preferences`

**Availability:** from `2.1.3`

This interface allows overwriting a player's preferences as a table. This does not include any prototype-related preferences.

The interface expects a player index as an argument. If the player doesn't exist, or hasn't been initialized yet, it returns `nil`. Secondly, it expects a table containing the updated preferences (whose format is not documented here). If this table is malformed, an error string is returned. Otherwise, it `true` is returned.

### Example

```lua
remote.call("fp-interface", "import_preferences", player.index, {...}})
```

## `fp_factory_changed`

**Availability:** from `2.1.24`

This is a custom event that is raised whenever the contents or calculations of one of a player's factories change. This includes recalculations after any edit, checking off a line as done, renaming the factory and moving it to another district.

It's not raised for changes to the factory list itself, like creating an empty factory, archiving, trashing, restoring or reordering factories, so [`get_factories`](#get_factories) should be read again when the list is needed. It's also not raised when a factory is deleted, which can be detected by [`export_factory`](#export_factory) returning `nil`, or when a factory becomes invalid because of mod changes. Factory Planner recalculates all factories when the game or mods change, without raising the event, so mods should read the factories they track again in their own `on_configuration_changed`.

The event data contains the `player_index` of the factory's owner and the `factory_id` of the factory that changed. It can be raised multiple times in quick succession, so it's best to only note which factories changed, and read them when their data is actually needed.

### Example

```lua
if prototypes.custom_event["fp_factory_changed"] then  -- Factory Planner is installed and recent enough
    script.on_event("fp_factory_changed", function(event)
        changed_factories[event.factory_id] = true
    end)
end
```
