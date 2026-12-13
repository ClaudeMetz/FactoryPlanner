---@diagnostic disable

local styles = data.raw["gui-style"].default

data:extend{{
    type = "font",
    name = "fp_district_heading",
    from = "default-semibold",
    size = 16
}}

styles["fp_label_district_count"] = {
    type = "label_style",
    parent = "label",
    font = "default-listbox",
    font_color = {0.65, 0.65, 0.65},
    parent_hovered_font_color = {0.35, 0.35, 0.35}
}

styles["fp_naked_frame"] = {
    type = "frame_style",
    parent = "frame",
    padding = 0,
    graphical_set = {}
}

-- Use the standard footer graphics without its fixed 36px height
styles["fp_frame_subfooter"] = {
    type = "frame_style",
    parent = "frame",
    graphical_set = styles["subfooter_frame"].graphical_set
}

styles["fp_label_solver"] = {
    type = "label_style",
    parent = "bold_label",
    height = 36,
    vertical_align = "center",
    bottom_padding = 4
}

local function light_slots(size)
    return {
        position = {256, 136},
        corner_size = 16,
        overall_tiling_vertical_size = size - 12,
        overall_tiling_horizontal_size = size - 12,
        overall_tiling_vertical_spacing = 12,
        overall_tiling_horizontal_spacing = 12,
        overall_tiling_vertical_padding = 6,
        overall_tiling_horizontal_padding = 6
    }
end

styles["fp_frame_light_slots"] = {
    type = "frame_style",
    parent = "fp_naked_frame",
    background_graphical_set = light_slots(40)
}

styles["fp_frame_bordered_stretch"] = {
    type = "frame_style",
    parent = "bordered_frame",
    horizontally_stretchable = "on"
}

styles["fp_frame_module"] = {
    type = "frame_style",
    parent = "fp_frame_bordered_stretch",
    padding = 8,
    horizontal_flow_style = {
        type = "horizontal_flow_style",
        horizontal_spacing = 8,
        vertical_align = "center"
    }
}

styles["fp_frame_semitransparent"] = {
    type = "frame_style",
    graphical_set = {
        base = {
            type = "composition",
            filename = "__factoryplanner__/graphics/semitransparent_pixel.png",
            corner_size = 1,
            position = {0, 0}
        }
    }
}

styles["fp_flow_temperature_defaults"] = {
    type = "horizontal_flow_style",
    vertical_align = "center",
    horizontal_spacing = 4,
    width = 125
}

styles["fp_table_production"] = {
    type = "table_style",
    odd_row_graphical_set = {
        filename = "__core__/graphics/gui-new.png",
        position = {472, 25},
        size = 1
    }
}

styles["fp_drop-down_slim"] = {
    type = "dropdown_style",
    minimal_width = 70,
    height = 24,
    top_padding = -2,
    right_padding = 2,
    bottom_padding = 0,
    left_padding = 4
}

-- This style is hacked together from rounded-button and textbox
styles["fp_sprite-button_inset"] = {
    type = "button_style",
    size = 32,
    padding = 0,
    default_graphical_set = styles.textbox.default_background,
    hovered_graphical_set = styles.rounded_button.clicked_graphical_set,
    clicked_graphical_set = styles.textbox.active_background,
    disabled_graphical_set = styles.rounded_button.disabled_graphical_set
}

local function tint_inset_background(graphics, brightness)
    local tinted = table.deepcopy(graphics)
    tinted.base.tint = {brightness, brightness, brightness}
    return tinted
end

styles["fp_sprite-button_inset_add"] = {
    type = "button_style",
    parent = "fp_sprite-button_inset",
    default_graphical_set = tint_inset_background(styles.textbox.default_background, 0.35),
    hovered_graphical_set = tint_inset_background(styles.textbox.default_background, 0.50),
    clicked_graphical_set = tint_inset_background(styles.textbox.active_background, 0.40),
    disabled_graphical_set = tint_inset_background(styles.textbox.disabled_background, 0.30),
    invert_colors_of_picture_when_disabled = true
}

styles["fp_sprite-button_group_tab"] = {
    type = "button_style",
    parent = "filter_group_button_tab_slightly_larger",
    horizontally_stretchable = "on",
    width = 0,  -- allows stretching
    padding = 1
}

styles["fp_scroll-pane_group_tabs"] = {
    type = "scroll_pane_style",
    parent = "naked_scroll_pane",
    background_graphical_set = deep_slot_background_tiling(71, 76),
    scrollbars_go_outside = true,  -- so the tabs don't need to squish to make room
    vertically_squashable = "off",  -- so the dialog can't collapse the tabs when it runs out of height
    padding = 0
}

styles["fp_scroll-pane_group_tabs_scrolling"] = {
    type = "scroll_pane_style",
    parent = "fp_scroll-pane_group_tabs",
    background_graphical_set = deep_slot_background_tiling(69, 76)
}

-- frame_action_button but correct
styles["fp_button_frame"] = {
    type = "button_style",
    parent = "frame_action_button",
    selected_graphical_set = styles.frame_button.clicked_graphical_set,
    selected_hovered_graphical_set = styles.frame_button.hovered_graphical_set,
    selected_clicked_graphical_set = styles.frame_button.default_graphical_set,
}

styles["fp_button_push"] = {
    type = "button_style",
    height = 26,
    minimal_width = 0,
    top_padding = 0,
    right_padding = 8,
    bottom_padding = 0,
    left_padding = 8
}

styles["fp_sprite-button_rounded_sprite"] = {
    type = "button_style",
    parent = "rounded_button",
    size = 26,
    padding = 2
}

styles["fp_sprite-button_rounded_icon"] = {
    type = "button_style",
    parent = "fp_sprite-button_rounded_sprite",
    invert_colors_of_picture_when_disabled = true
}

styles["fp_sprite-button_item_box_action"] = {
    type = "button_style",
    parent = "tool_button",
    size = 20,
    padding = 2,
    default_graphical_set = {},
    disabled_graphical_set = {}
}

styles["fp_sprite-button_move"] = {
    type = "button_style",
    parent = "list_box_item",
    invert_colors_of_picture_when_hovered_or_toggled = true
}

styles["fp_sprite-button_move_small"] = {
    type = "button_style",
    parent = "fp_sprite-button_move",
    size = {20, 18},
    padding = 0
}

-- Need to copy this style to get rid of the stupid built-in tooltip
styles["fp_button_green"] = {
    type = "button_style",
    parent = "button",
    minimal_width = 0,
    default_graphical_set = {
        base = {position = {68, 17}, corner_size = 8},
        shadow = default_dirt
    },
    hovered_graphical_set = {
        base = {position = {102, 17}, corner_size = 8},
        shadow = default_dirt,
        glow = default_glow(green_button_glow_color, 0.5)
    },
        clicked_graphical_set = {
        base = {position = {119, 17}, corner_size = 8},
        shadow = default_dirt
    },
        disabled_graphical_set = {
        base = {position = {85, 17}, corner_size = 8},
        shadow = default_dirt
    },
    left_click_sound = "__core__/sound/gui-green-confirm.ogg"
}

styles["fp_sprite-button_item_weight"] = {
    type = "button_style",
    parent = "fflib_slot_button_default",
    font = "count-font",
    horizontal_align = "right",
    vertical_align = "bottom",
    default_font_color = {1, 1, 1},
    hovered_font_color = {1, 1, 1},
    clicked_font_color = {1, 1, 1}
}

-- Generate grayscale versions of flib's slot buttons
for _, color in pairs{"default", "grey", "red", "orange", "yellow", "green", "cyan", "blue", "purple", "pink"} do
    styles["fflib_slot_button_" .. color .. "_grayscale"] = {
        type = "button_style",
        parent = "fflib_slot_button_" .. color,
        draw_grayscale_picture = true
    }
end

local slot_outline = {
    filename = "__factoryplanner__/graphics/slot-outline.png",
    position = {0, 0},
    corner_size = 8,
    scale = 0.5,
    tint = {0.84, 0.84, 0.84}
}

local search_outline = table.deepcopy(slot_outline)
search_outline.tint = {1, 0.82, 0.45}

styles["fp_button_list"] = {
    type = "button_style",
    parent = "list_box_item",
    height = 28,
    top_padding = 0,
    bottom_padding = 0,
    left_padding = 4,
    right_padding = 12,
    horizontally_stretchable = "on",
    horizontally_squashable = "on"
}

styles["fp_button_list_search_match"] = {
    type = "button_style",
    parent = "fp_button_list",
    default_graphical_set = {base=styles.list_box_item.default_graphical_set, glow=search_outline},
    selected_graphical_set = {
        base = styles.button.selected_graphical_set.base,
        shadow = styles.button.selected_graphical_set.shadow,
        glow = search_outline
    }
}

for _, color in ipairs{"default", "red", "orange", "yellow", "green", "cyan", "blue", "purple"} do
    local name = "fflib_slot_button_" .. color
    for suffix, outline in pairs{_outlined=slot_outline, _search_match=search_outline} do
        local outlined = {type="button_style", parent=name}
        for _, state in ipairs{"default", "hovered", "clicked", "disabled"} do
            local key = state .. "_graphical_set"
            local graphics = styles[name][key]
            outlined[key] = {base=graphics.base, shadow=graphics.shadow, glow=outline}
        end
        styles[name .. suffix] = outlined
        styles[name .. "_grayscale" .. suffix] = {
            type = "button_style",
            parent = name .. suffix,
            draw_grayscale_picture = true
        }
    end
end

styles["fflib_slot_button_disabled"] = {
    type = "button_style",
    parent = "fflib_slot_button_default",
    default_graphical_set = {},
    hovered_graphical_set = {},
    clicked_graphical_set = {},
    disabled_graphical_set = {},
    padding = 4
}


styles["fp_label_module_error"] = {
    type = "label_style",
    font = "heading-2",
    padding = 2
}

styles["fp_label_frame_title"] = {
    type = "label_style",
    parent = "frame_title",
    top_margin = -3
}
