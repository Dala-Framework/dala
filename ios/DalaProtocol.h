// Generated from priv/protocol/v5.json by mix dala.protocol.gen.
// Do not edit by hand.
#ifndef DALA_PROTOCOL_H
#define DALA_PROTOCOL_H
#include <stdint.h>

#define DALA_PROTOCOL_VERSION 5
#define DALA_PROTOCOL_MAGIC_0 0xDA
#define DALA_PROTOCOL_MAGIC_1 0xA1
#define DALA_PROTOCOL_HEADER_SIZE 20

#define DALA_MSG_TYPE_FULL_TREE 1
#define DALA_MSG_TYPE_PATCH_FRAME 2

#define DALA_OP_CREATE_NODE 0x01
#define DALA_OP_EVENT 0x08
#define DALA_OP_PATCH_NODE 0x04
#define DALA_OP_REGISTER_STRING 0x05
#define DALA_OP_REMOVE 0x02
#define DALA_OP_REPLACE_NODE 0x09
#define DALA_OP_SET_STYLE 0x07
#define DALA_OP_SET_TEXT 0x06
#define DALA_OP_UPDATE 0x03
#define DALA_OP_UPDATE_EVENTS 0x0A

#define DALA_KIND_ACTIVITY_INDICATOR 0
#define DALA_KIND_APP_BAR 1
#define DALA_KIND_AVATAR 2
#define DALA_KIND_BADGE 3
#define DALA_KIND_BOTTOM_SHEET 4
#define DALA_KIND_BOX 5
#define DALA_KIND_BUTTON 6
#define DALA_KIND_CAMERA_PREVIEW 7
#define DALA_KIND_CARD 8
#define DALA_KIND_CAROUSEL 9
#define DALA_KIND_CHECKBOX 10
#define DALA_KIND_CHIP 11
#define DALA_KIND_COLUMN 12
#define DALA_KIND_DATE_PICKER 13
#define DALA_KIND_DIVIDER 14
#define DALA_KIND_EMPTY_STATE 15
#define DALA_KIND_FAB 16
#define DALA_KIND_GRID 17
#define DALA_KIND_ICON 18
#define DALA_KIND_ICON_BUTTON 19
#define DALA_KIND_IMAGE 20
#define DALA_KIND_LIST 21
#define DALA_KIND_LIST_ITEM 22
#define DALA_KIND_MENU 23
#define DALA_KIND_MODAL 24
#define DALA_KIND_NATIVE_VIEW 25
#define DALA_KIND_NAV_BAR 26
#define DALA_KIND_NAV_DRAWER 27
#define DALA_KIND_NAV_RAIL 28
#define DALA_KIND_PRESSABLE 29
#define DALA_KIND_PROGRESS_BAR 30
#define DALA_KIND_RADIO 31
#define DALA_KIND_REFRESH_CONTROL 32
#define DALA_KIND_ROW 33
#define DALA_KIND_SAFE_AREA 34
#define DALA_KIND_SCROLL 35
#define DALA_KIND_SEARCH_BAR 36
#define DALA_KIND_SEGMENTED_BUTTON 37
#define DALA_KIND_SKELETON 38
#define DALA_KIND_SLIDER 39
#define DALA_KIND_SNACKBAR 40
#define DALA_KIND_SPACER 41
#define DALA_KIND_STATUS_BAR 42
#define DALA_KIND_STEPPER 43
#define DALA_KIND_SWITCH 44
#define DALA_KIND_TAB_BAR 45
#define DALA_KIND_TEXT 46
#define DALA_KIND_TEXT_FIELD 47
#define DALA_KIND_TIME_PICKER 48
#define DALA_KIND_TOGGLE 49
#define DALA_KIND_TOOLTIP 50
#define DALA_KIND_VIDEO 51
#define DALA_KIND_WEBVIEW 52
#define DALA_KIND_DROPDOWN_SELECT 53
#define DALA_KIND_LINK 54
#define DALA_KIND_PAGER 55
#define DALA_KIND_RICH_TEXT 56
#define DALA_KIND_SWIPE_ACTIONS 57

#define DALA_FIELD_TEXT 1
#define DALA_FIELD_TITLE 2
#define DALA_FIELD_COLOR 3
#define DALA_FIELD_BACKGROUND 4
#define DALA_FIELD_WIDTH 6
#define DALA_FIELD_HEIGHT 7
#define DALA_FIELD_PADDING 8
#define DALA_FIELD_FLEX_GROW 9
#define DALA_FIELD_FLEX_DIRECTION 10
#define DALA_FIELD_JUSTIFY_CONTENT 11
#define DALA_FIELD_ALIGN_ITEMS 12
#define DALA_FIELD_THICKNESS 13
#define DALA_FIELD_FIXED_SIZE 14
#define DALA_FIELD_LABEL 18
#define DALA_FIELD_URL 19
#define DALA_FIELD_PLACEHOLDER 20
#define DALA_FIELD_DISABLED 21
#define DALA_FIELD_UNDERLINE 22
#define DALA_FIELD_SHOW_INDICATOR 23
#define DALA_FIELD_INDEX 24
#define DALA_FIELD_VALUE 25
#define DALA_FIELD_OPTIONS 26
#define DALA_FIELD_SPANS 27
#define DALA_FIELD_LEADING_ACTIONS 28
#define DALA_FIELD_TRAILING_ACTIONS 29
#define DALA_FIELD_TEXT_INTERNED 128
#define DALA_FIELD_TITLE_INTERNED 129
#define DALA_FIELD_COLOR_INTERNED 130
#define DALA_FIELD_BACKGROUND_INTERNED 131

#define DALA_EVENT_TAP 0
#define DALA_EVENT_CHANGE 1
#define DALA_EVENT_FOCUS 2
#define DALA_EVENT_BLUR 3
#define DALA_EVENT_SUBMIT 4
#define DALA_EVENT_SELECT 5
#define DALA_EVENT_COMPOSE 6
#define DALA_EVENT_LONG_PRESS 7
#define DALA_EVENT_DOUBLE_TAP 8
#define DALA_EVENT_SWIPE 9
#define DALA_EVENT_SWIPE_LEFT 10
#define DALA_EVENT_SWIPE_RIGHT 11
#define DALA_EVENT_SWIPE_UP 12
#define DALA_EVENT_SWIPE_DOWN 13
#define DALA_EVENT_SCROLL 14
#define DALA_EVENT_DRAG 15
#define DALA_EVENT_PINCH 16
#define DALA_EVENT_ROTATE 17
#define DALA_EVENT_POINTER_MOVE 18
#define DALA_EVENT_SCROLL_BEGAN 19
#define DALA_EVENT_SCROLL_ENDED 20
#define DALA_EVENT_SCROLL_SETTLED 21
#define DALA_EVENT_TOP_REACHED 22
#define DALA_EVENT_SCROLLED_PAST 23
#define DALA_EVENT_END_REACHED 24
#define DALA_EVENT_ACTION 25
#define DALA_EVENT_DISMISS 26

#define DALA_EVENT_BINDING_SIZE 9

#define DALA_SCALAR_MARKER_STRING 0x01
#define DALA_SCALAR_MARKER_BOOL 0x02
#define DALA_SCALAR_MARKER_INT64 0x03
#define DALA_SCALAR_MARKER_FLOAT64 0x04

#define DALA_MAX_CHILDREN_PER_NODE 100000
#define DALA_MAX_EVENTS_PAYLOAD 65535
#define DALA_MAX_EVENTS_PER_NODE 1024
#define DALA_MAX_NODE_COUNT 1000000
#define DALA_MAX_OP_COUNT 1000000
#define DALA_MAX_PROPS_PER_NODE 1024
#define DALA_MAX_STRING_LENGTH 65535
#define DALA_MAX_TREE_DEPTH 256

static inline const char *DalaNodeKindName(uint8_t kind) {
    switch (kind) {
        case 0: return "activity_indicator";
        case 1: return "app_bar";
        case 2: return "avatar";
        case 3: return "badge";
        case 4: return "bottom_sheet";
        case 5: return "box";
        case 6: return "button";
        case 7: return "camera_preview";
        case 8: return "card";
        case 9: return "carousel";
        case 10: return "checkbox";
        case 11: return "chip";
        case 12: return "column";
        case 13: return "date_picker";
        case 14: return "divider";
        case 15: return "empty_state";
        case 16: return "fab";
        case 17: return "grid";
        case 18: return "icon";
        case 19: return "icon_button";
        case 20: return "image";
        case 21: return "list";
        case 22: return "list_item";
        case 23: return "menu";
        case 24: return "modal";
        case 25: return "native_view";
        case 26: return "nav_bar";
        case 27: return "nav_drawer";
        case 28: return "nav_rail";
        case 29: return "pressable";
        case 30: return "progress_bar";
        case 31: return "radio";
        case 32: return "refresh_control";
        case 33: return "row";
        case 34: return "safe_area";
        case 35: return "scroll";
        case 36: return "search_bar";
        case 37: return "segmented_button";
        case 38: return "skeleton";
        case 39: return "slider";
        case 40: return "snackbar";
        case 41: return "spacer";
        case 42: return "status_bar";
        case 43: return "stepper";
        case 44: return "switch";
        case 45: return "tab_bar";
        case 46: return "text";
        case 47: return "text_field";
        case 48: return "time_picker";
        case 49: return "toggle";
        case 50: return "tooltip";
        case 51: return "video";
        case 52: return "webview";
        case 53: return "dropdown_select";
        case 54: return "link";
        case 55: return "pager";
        case 56: return "rich_text";
        case 57: return "swipe_actions";
        default: return "unknown";
    }
}

static inline const char *DalaEventKindName(uint8_t eventKind) {
    switch (eventKind) {
        case 0: return "tap";
        case 1: return "change";
        case 2: return "focus";
        case 3: return "blur";
        case 4: return "submit";
        case 5: return "select";
        case 6: return "compose";
        case 7: return "long_press";
        case 8: return "double_tap";
        case 9: return "swipe";
        case 10: return "swipe_left";
        case 11: return "swipe_right";
        case 12: return "swipe_up";
        case 13: return "swipe_down";
        case 14: return "scroll";
        case 15: return "drag";
        case 16: return "pinch";
        case 17: return "rotate";
        case 18: return "pointer_move";
        case 19: return "scroll_began";
        case 20: return "scroll_ended";
        case 21: return "scroll_settled";
        case 22: return "top_reached";
        case 23: return "scrolled_past";
        case 24: return "end_reached";
        case 25: return "action";
        case 26: return "dismiss";
        default: return "unknown";
    }
}

static inline const char *DalaFieldName(uint8_t tag) {
    switch (tag) {
        case 1: return "text";
        case 2: return "title";
        case 3: return "color";
        case 4: return "background";
        case 6: return "width";
        case 7: return "height";
        case 8: return "padding";
        case 9: return "flex_grow";
        case 10: return "flex_direction";
        case 11: return "justify_content";
        case 12: return "align_items";
        case 13: return "thickness";
        case 14: return "fixed_size";
        case 18: return "label";
        case 19: return "url";
        case 20: return "placeholder";
        case 21: return "disabled";
        case 22: return "underline";
        case 23: return "show_indicator";
        case 24: return "index";
        case 25: return "value";
        case 26: return "options";
        case 27: return "spans";
        case 28: return "leading_actions";
        case 29: return "trailing_actions";
        case 128: return "text_interned";
        case 129: return "title_interned";
        case 130: return "color_interned";
        case 131: return "background_interned";
        default: return "";
    }
}

static inline const char *DalaScalarTypeName(uint8_t marker) {
    switch (marker) {
        case 0x01: return "string";
        case 0x02: return "bool";
        case 0x03: return "int64";
        case 0x04: return "float64";
        default: return "unknown";
    }
}

#endif /* DALA_PROTOCOL_H */
