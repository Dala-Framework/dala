// Generated from priv/protocol/v5.json by mix dala.protocol.gen.
// Do not edit by hand.
#![allow(dead_code)]

pub const VERSION: u16 = 5;
pub const MAGIC_BYTE_0: u8 = 0xDA;
pub const MAGIC_BYTE_1: u8 = 0xA1;
pub const HEADER_SIZE: usize = 20;

pub const MSG_TYPE_FULL_TREE: u8 = 1;
pub const MSG_TYPE_PATCH_FRAME: u8 = 2;

pub const OP_CREATE_NODE: u8 = 0x01;
pub const OP_EVENT: u8 = 0x08;
pub const OP_PATCH_NODE: u8 = 0x04;
pub const OP_REGISTER_STRING: u8 = 0x05;
pub const OP_REMOVE: u8 = 0x02;
pub const OP_REPLACE_NODE: u8 = 0x09;
pub const OP_SET_STYLE: u8 = 0x07;
pub const OP_SET_TEXT: u8 = 0x06;
pub const OP_UPDATE: u8 = 0x03;
pub const OP_UPDATE_EVENTS: u8 = 0x0A;

pub const OP_FRAME_BEGIN: u8 = 0x00;
pub const OP_FRAME_END: u8 = 0xFF;

pub const NODE_ACTIVITY_INDICATOR: u8 = 0;
pub const NODE_APP_BAR: u8 = 1;
pub const NODE_AVATAR: u8 = 2;
pub const NODE_BADGE: u8 = 3;
pub const NODE_BOTTOM_SHEET: u8 = 4;
pub const NODE_BOX: u8 = 5;
pub const NODE_BUTTON: u8 = 6;
pub const NODE_CAMERA_PREVIEW: u8 = 7;
pub const NODE_CARD: u8 = 8;
pub const NODE_CAROUSEL: u8 = 9;
pub const NODE_CHECKBOX: u8 = 10;
pub const NODE_CHIP: u8 = 11;
pub const NODE_COLUMN: u8 = 12;
pub const NODE_DATE_PICKER: u8 = 13;
pub const NODE_DIVIDER: u8 = 14;
pub const NODE_EMPTY_STATE: u8 = 15;
pub const NODE_FAB: u8 = 16;
pub const NODE_GRID: u8 = 17;
pub const NODE_ICON: u8 = 18;
pub const NODE_ICON_BUTTON: u8 = 19;
pub const NODE_IMAGE: u8 = 20;
pub const NODE_LIST: u8 = 21;
pub const NODE_LIST_ITEM: u8 = 22;
pub const NODE_MENU: u8 = 23;
pub const NODE_MODAL: u8 = 24;
pub const NODE_NATIVE_VIEW: u8 = 25;
pub const NODE_NAV_BAR: u8 = 26;
pub const NODE_NAV_DRAWER: u8 = 27;
pub const NODE_NAV_RAIL: u8 = 28;
pub const NODE_PRESSABLE: u8 = 29;
pub const NODE_PROGRESS_BAR: u8 = 30;
pub const NODE_RADIO: u8 = 31;
pub const NODE_REFRESH_CONTROL: u8 = 32;
pub const NODE_ROW: u8 = 33;
pub const NODE_SAFE_AREA: u8 = 34;
pub const NODE_SCROLL: u8 = 35;
pub const NODE_SEARCH_BAR: u8 = 36;
pub const NODE_SEGMENTED_BUTTON: u8 = 37;
pub const NODE_SKELETON: u8 = 38;
pub const NODE_SLIDER: u8 = 39;
pub const NODE_SNACKBAR: u8 = 40;
pub const NODE_SPACER: u8 = 41;
pub const NODE_STATUS_BAR: u8 = 42;
pub const NODE_STEPPER: u8 = 43;
pub const NODE_SWITCH: u8 = 44;
pub const NODE_TAB_BAR: u8 = 45;
pub const NODE_TEXT: u8 = 46;
pub const NODE_TEXT_FIELD: u8 = 47;
pub const NODE_TIME_PICKER: u8 = 48;
pub const NODE_TOGGLE: u8 = 49;
pub const NODE_TOOLTIP: u8 = 50;
pub const NODE_VIDEO: u8 = 51;
pub const NODE_WEBVIEW: u8 = 52;
pub const NODE_DROPDOWN_SELECT: u8 = 53;
pub const NODE_LINK: u8 = 54;
pub const NODE_PAGER: u8 = 55;
pub const NODE_RICH_TEXT: u8 = 56;
pub const NODE_SWIPE_ACTIONS: u8 = 57;

pub const FIELD_TEXT: u8 = 1;
pub const FIELD_TITLE: u8 = 2;
pub const FIELD_COLOR: u8 = 3;
pub const FIELD_BACKGROUND: u8 = 4;
pub const FIELD_WIDTH: u8 = 6;
pub const FIELD_HEIGHT: u8 = 7;
pub const FIELD_PADDING: u8 = 8;
pub const FIELD_FLEX_GROW: u8 = 9;
pub const FIELD_FLEX_DIRECTION: u8 = 10;
pub const FIELD_JUSTIFY_CONTENT: u8 = 11;
pub const FIELD_ALIGN_ITEMS: u8 = 12;
pub const FIELD_THICKNESS: u8 = 13;
pub const FIELD_FIXED_SIZE: u8 = 14;
pub const FIELD_LABEL: u8 = 18;
pub const FIELD_URL: u8 = 19;
pub const FIELD_PLACEHOLDER: u8 = 20;
pub const FIELD_DISABLED: u8 = 21;
pub const FIELD_UNDERLINE: u8 = 22;
pub const FIELD_SHOW_INDICATOR: u8 = 23;
pub const FIELD_INDEX: u8 = 24;
pub const FIELD_VALUE: u8 = 25;
pub const FIELD_OPTIONS: u8 = 26;
pub const FIELD_SPANS: u8 = 27;
pub const FIELD_LEADING_ACTIONS: u8 = 28;
pub const FIELD_TRAILING_ACTIONS: u8 = 29;
pub const FIELD_TEXT_INTERNED: u8 = 128;
pub const FIELD_TITLE_INTERNED: u8 = 129;
pub const FIELD_COLOR_INTERNED: u8 = 130;
pub const FIELD_BACKGROUND_INTERNED: u8 = 131;

pub const EVENT_TAP: u8 = 0;
pub const EVENT_CHANGE: u8 = 1;
pub const EVENT_FOCUS: u8 = 2;
pub const EVENT_BLUR: u8 = 3;
pub const EVENT_SUBMIT: u8 = 4;
pub const EVENT_SELECT: u8 = 5;
pub const EVENT_COMPOSE: u8 = 6;
pub const EVENT_LONG_PRESS: u8 = 7;
pub const EVENT_DOUBLE_TAP: u8 = 8;
pub const EVENT_SWIPE: u8 = 9;
pub const EVENT_SWIPE_LEFT: u8 = 10;
pub const EVENT_SWIPE_RIGHT: u8 = 11;
pub const EVENT_SWIPE_UP: u8 = 12;
pub const EVENT_SWIPE_DOWN: u8 = 13;
pub const EVENT_SCROLL: u8 = 14;
pub const EVENT_DRAG: u8 = 15;
pub const EVENT_PINCH: u8 = 16;
pub const EVENT_ROTATE: u8 = 17;
pub const EVENT_POINTER_MOVE: u8 = 18;
pub const EVENT_SCROLL_BEGAN: u8 = 19;
pub const EVENT_SCROLL_ENDED: u8 = 20;
pub const EVENT_SCROLL_SETTLED: u8 = 21;
pub const EVENT_TOP_REACHED: u8 = 22;
pub const EVENT_SCROLLED_PAST: u8 = 23;
pub const EVENT_END_REACHED: u8 = 24;
pub const EVENT_ACTION: u8 = 25;
pub const EVENT_DISMISS: u8 = 26;

pub const EVENT_BINDING_SIZE: usize = 9;

pub const ENUM_FLEX_DIRECTION_COLUMN: u8 = 0;
pub const ENUM_FLEX_DIRECTION_ROW: u8 = 1;
pub const ENUM_JUSTIFY_CONTENT_CENTER: u8 = 1;
pub const ENUM_JUSTIFY_CONTENT_END: u8 = 2;
pub const ENUM_JUSTIFY_CONTENT_SPACE_BETWEEN: u8 = 3;
pub const ENUM_JUSTIFY_CONTENT_START: u8 = 0;
pub const ENUM_ALIGN_ITEMS_CENTER: u8 = 1;
pub const ENUM_ALIGN_ITEMS_END: u8 = 2;
pub const ENUM_ALIGN_ITEMS_START: u8 = 0;
pub const ENUM_ALIGN_ITEMS_STRETCH: u8 = 3;

pub const SCALAR_MARKER_STRING: u8 = 0x01;
pub const SCALAR_MARKER_BOOL: u8 = 0x02;
pub const SCALAR_MARKER_INT64: u8 = 0x03;
pub const SCALAR_MARKER_FLOAT64: u8 = 0x04;

pub const MAX_CHILDREN_PER_NODE: usize = 100000;
pub const MAX_EVENTS_PAYLOAD: usize = 65535;
pub const MAX_EVENTS_PER_NODE: usize = 1024;
pub const MAX_NODE_COUNT: usize = 1000000;
pub const MAX_OP_COUNT: usize = 1000000;
pub const MAX_PROPS_PER_NODE: usize = 1024;
pub const MAX_STRING_LENGTH: usize = 65535;
pub const MAX_TREE_DEPTH: usize = 256;

pub fn kind_name(byte: u8) -> Option<&'static str> {
    match byte {
        0 => Some("activity_indicator"),
        1 => Some("app_bar"),
        2 => Some("avatar"),
        3 => Some("badge"),
        4 => Some("bottom_sheet"),
        5 => Some("box"),
        6 => Some("button"),
        7 => Some("camera_preview"),
        8 => Some("card"),
        9 => Some("carousel"),
        10 => Some("checkbox"),
        11 => Some("chip"),
        12 => Some("column"),
        13 => Some("date_picker"),
        14 => Some("divider"),
        15 => Some("empty_state"),
        16 => Some("fab"),
        17 => Some("grid"),
        18 => Some("icon"),
        19 => Some("icon_button"),
        20 => Some("image"),
        21 => Some("list"),
        22 => Some("list_item"),
        23 => Some("menu"),
        24 => Some("modal"),
        25 => Some("native_view"),
        26 => Some("nav_bar"),
        27 => Some("nav_drawer"),
        28 => Some("nav_rail"),
        29 => Some("pressable"),
        30 => Some("progress_bar"),
        31 => Some("radio"),
        32 => Some("refresh_control"),
        33 => Some("row"),
        34 => Some("safe_area"),
        35 => Some("scroll"),
        36 => Some("search_bar"),
        37 => Some("segmented_button"),
        38 => Some("skeleton"),
        39 => Some("slider"),
        40 => Some("snackbar"),
        41 => Some("spacer"),
        42 => Some("status_bar"),
        43 => Some("stepper"),
        44 => Some("switch"),
        45 => Some("tab_bar"),
        46 => Some("text"),
        47 => Some("text_field"),
        48 => Some("time_picker"),
        49 => Some("toggle"),
        50 => Some("tooltip"),
        51 => Some("video"),
        52 => Some("webview"),
        53 => Some("dropdown_select"),
        54 => Some("link"),
        55 => Some("pager"),
        56 => Some("rich_text"),
        57 => Some("swipe_actions"),
        _ => None,
    }
}

pub fn event_kind_name(kind: u8) -> Option<&'static str> {
    match kind {
        0 => Some("tap"),
        1 => Some("change"),
        2 => Some("focus"),
        3 => Some("blur"),
        4 => Some("submit"),
        5 => Some("select"),
        6 => Some("compose"),
        7 => Some("long_press"),
        8 => Some("double_tap"),
        9 => Some("swipe"),
        10 => Some("swipe_left"),
        11 => Some("swipe_right"),
        12 => Some("swipe_up"),
        13 => Some("swipe_down"),
        14 => Some("scroll"),
        15 => Some("drag"),
        16 => Some("pinch"),
        17 => Some("rotate"),
        18 => Some("pointer_move"),
        19 => Some("scroll_began"),
        20 => Some("scroll_ended"),
        21 => Some("scroll_settled"),
        22 => Some("top_reached"),
        23 => Some("scrolled_past"),
        24 => Some("end_reached"),
        25 => Some("action"),
        26 => Some("dismiss"),
        _ => None,
    }
}

pub fn event_kind_id(name: &str) -> Option<u8> {
    match name {
        "tap" => Some(0),
        "change" => Some(1),
        "focus" => Some(2),
        "blur" => Some(3),
        "submit" => Some(4),
        "select" => Some(5),
        "compose" => Some(6),
        "long_press" => Some(7),
        "double_tap" => Some(8),
        "swipe" => Some(9),
        "swipe_left" => Some(10),
        "swipe_right" => Some(11),
        "swipe_up" => Some(12),
        "swipe_down" => Some(13),
        "scroll" => Some(14),
        "drag" => Some(15),
        "pinch" => Some(16),
        "rotate" => Some(17),
        "pointer_move" => Some(18),
        "scroll_began" => Some(19),
        "scroll_ended" => Some(20),
        "scroll_settled" => Some(21),
        "top_reached" => Some(22),
        "scrolled_past" => Some(23),
        "end_reached" => Some(24),
        "action" => Some(25),
        "dismiss" => Some(26),
        _ => None,
    }
}

pub fn field_name(tag: u8) -> Option<&'static str> {
    match tag {
        1 => Some("text"),
        2 => Some("title"),
        3 => Some("color"),
        4 => Some("background"),
        6 => Some("width"),
        7 => Some("height"),
        8 => Some("padding"),
        9 => Some("flex_grow"),
        10 => Some("flex_direction"),
        11 => Some("justify_content"),
        12 => Some("align_items"),
        13 => Some("thickness"),
        14 => Some("fixed_size"),
        18 => Some("label"),
        19 => Some("url"),
        20 => Some("placeholder"),
        21 => Some("disabled"),
        22 => Some("underline"),
        23 => Some("show_indicator"),
        24 => Some("index"),
        25 => Some("value"),
        26 => Some("options"),
        27 => Some("spans"),
        28 => Some("leading_actions"),
        29 => Some("trailing_actions"),
        128 => Some("text_interned"),
        129 => Some("title_interned"),
        130 => Some("color_interned"),
        131 => Some("background_interned"),
        _ => None,
    }
}

pub fn field_tag(name: &str) -> Option<u8> {
    match name {
        "text" => Some(1),
        "title" => Some(2),
        "color" => Some(3),
        "background" => Some(4),
        "width" => Some(6),
        "height" => Some(7),
        "padding" => Some(8),
        "flex_grow" => Some(9),
        "flex_direction" => Some(10),
        "justify_content" => Some(11),
        "align_items" => Some(12),
        "thickness" => Some(13),
        "fixed_size" => Some(14),
        "label" => Some(18),
        "url" => Some(19),
        "placeholder" => Some(20),
        "disabled" => Some(21),
        "underline" => Some(22),
        "show_indicator" => Some(23),
        "index" => Some(24),
        "value" => Some(25),
        "options" => Some(26),
        "spans" => Some(27),
        "leading_actions" => Some(28),
        "trailing_actions" => Some(29),
        "text_interned" => Some(128),
        "title_interned" => Some(129),
        "color_interned" => Some(130),
        "background_interned" => Some(131),
        _ => None,
    }
}

pub fn scalar_type_name(marker: u8) -> Option<&'static str> {
    match marker {
        0x01 => Some("string"),
        0x02 => Some("bool"),
        0x03 => Some("int64"),
        0x04 => Some("float64"),
        _ => None,
    }
}

pub fn scalar_marker_for(name: &str) -> Option<u8> {
    match name {
        "string" => Some(0x01),
        "bool" => Some(0x02),
        "int64" => Some(0x03),
        "float64" => Some(0x04),
        _ => None,
    }
}
