// Generated from priv/protocol/v5.json by mix dala.protocol.gen.
// Do not edit by hand.
package com.example.dala;

public final class DalaProtocol {
    private DalaProtocol() {}

    public static final int VERSION = 5;
    public static final int MAGIC_0 = 0xDA;
    public static final int MAGIC_1 = 0xA1;
    public static final int HEADER_SIZE = 20;

    public static final int MSG_TYPE_FULL_TREE = 1;
    public static final int MSG_TYPE_PATCH_FRAME = 2;

    public static final int OP_CREATE_NODE = 0x01;
    public static final int OP_EVENT = 0x08;
    public static final int OP_PATCH_NODE = 0x04;
    public static final int OP_REGISTER_STRING = 0x05;
    public static final int OP_REMOVE = 0x02;
    public static final int OP_REPLACE_NODE = 0x09;
    public static final int OP_SET_STYLE = 0x07;
    public static final int OP_SET_TEXT = 0x06;
    public static final int OP_UPDATE = 0x03;
    public static final int OP_UPDATE_EVENTS = 0x0A;

    public static final int KIND_ACTIVITY_INDICATOR = 0;
    public static final int KIND_APP_BAR = 1;
    public static final int KIND_AVATAR = 2;
    public static final int KIND_BADGE = 3;
    public static final int KIND_BOTTOM_SHEET = 4;
    public static final int KIND_BOX = 5;
    public static final int KIND_BUTTON = 6;
    public static final int KIND_CAMERA_PREVIEW = 7;
    public static final int KIND_CARD = 8;
    public static final int KIND_CAROUSEL = 9;
    public static final int KIND_CHECKBOX = 10;
    public static final int KIND_CHIP = 11;
    public static final int KIND_COLUMN = 12;
    public static final int KIND_DATE_PICKER = 13;
    public static final int KIND_DIVIDER = 14;
    public static final int KIND_EMPTY_STATE = 15;
    public static final int KIND_FAB = 16;
    public static final int KIND_GRID = 17;
    public static final int KIND_ICON = 18;
    public static final int KIND_ICON_BUTTON = 19;
    public static final int KIND_IMAGE = 20;
    public static final int KIND_LIST = 21;
    public static final int KIND_LIST_ITEM = 22;
    public static final int KIND_MENU = 23;
    public static final int KIND_MODAL = 24;
    public static final int KIND_NATIVE_VIEW = 25;
    public static final int KIND_NAV_BAR = 26;
    public static final int KIND_NAV_DRAWER = 27;
    public static final int KIND_NAV_RAIL = 28;
    public static final int KIND_PRESSABLE = 29;
    public static final int KIND_PROGRESS_BAR = 30;
    public static final int KIND_RADIO = 31;
    public static final int KIND_REFRESH_CONTROL = 32;
    public static final int KIND_ROW = 33;
    public static final int KIND_SAFE_AREA = 34;
    public static final int KIND_SCROLL = 35;
    public static final int KIND_SEARCH_BAR = 36;
    public static final int KIND_SEGMENTED_BUTTON = 37;
    public static final int KIND_SKELETON = 38;
    public static final int KIND_SLIDER = 39;
    public static final int KIND_SNACKBAR = 40;
    public static final int KIND_SPACER = 41;
    public static final int KIND_STATUS_BAR = 42;
    public static final int KIND_STEPPER = 43;
    public static final int KIND_SWITCH = 44;
    public static final int KIND_TAB_BAR = 45;
    public static final int KIND_TEXT = 46;
    public static final int KIND_TEXT_FIELD = 47;
    public static final int KIND_TIME_PICKER = 48;
    public static final int KIND_TOGGLE = 49;
    public static final int KIND_TOOLTIP = 50;
    public static final int KIND_VIDEO = 51;
    public static final int KIND_WEBVIEW = 52;
    public static final int KIND_DROPDOWN_SELECT = 53;
    public static final int KIND_LINK = 54;
    public static final int KIND_PAGER = 55;
    public static final int KIND_RICH_TEXT = 56;
    public static final int KIND_SWIPE_ACTIONS = 57;

    public static final int FIELD_TEXT = 1;
    public static final int FIELD_TITLE = 2;
    public static final int FIELD_COLOR = 3;
    public static final int FIELD_BACKGROUND = 4;
    public static final int FIELD_WIDTH = 6;
    public static final int FIELD_HEIGHT = 7;
    public static final int FIELD_PADDING = 8;
    public static final int FIELD_FLEX_GROW = 9;
    public static final int FIELD_FLEX_DIRECTION = 10;
    public static final int FIELD_JUSTIFY_CONTENT = 11;
    public static final int FIELD_ALIGN_ITEMS = 12;
    public static final int FIELD_THICKNESS = 13;
    public static final int FIELD_FIXED_SIZE = 14;
    public static final int FIELD_LABEL = 18;
    public static final int FIELD_URL = 19;
    public static final int FIELD_PLACEHOLDER = 20;
    public static final int FIELD_DISABLED = 21;
    public static final int FIELD_UNDERLINE = 22;
    public static final int FIELD_SHOW_INDICATOR = 23;
    public static final int FIELD_INDEX = 24;
    public static final int FIELD_VALUE = 25;
    public static final int FIELD_OPTIONS = 26;
    public static final int FIELD_SPANS = 27;
    public static final int FIELD_LEADING_ACTIONS = 28;
    public static final int FIELD_TRAILING_ACTIONS = 29;
    public static final int FIELD_TEXT_INTERNED = 128;
    public static final int FIELD_TITLE_INTERNED = 129;
    public static final int FIELD_COLOR_INTERNED = 130;
    public static final int FIELD_BACKGROUND_INTERNED = 131;

    public static final int EVENT_TAP = 0;
    public static final int EVENT_CHANGE = 1;
    public static final int EVENT_FOCUS = 2;
    public static final int EVENT_BLUR = 3;
    public static final int EVENT_SUBMIT = 4;
    public static final int EVENT_SELECT = 5;
    public static final int EVENT_COMPOSE = 6;
    public static final int EVENT_LONG_PRESS = 7;
    public static final int EVENT_DOUBLE_TAP = 8;
    public static final int EVENT_SWIPE = 9;
    public static final int EVENT_SWIPE_LEFT = 10;
    public static final int EVENT_SWIPE_RIGHT = 11;
    public static final int EVENT_SWIPE_UP = 12;
    public static final int EVENT_SWIPE_DOWN = 13;
    public static final int EVENT_SCROLL = 14;
    public static final int EVENT_DRAG = 15;
    public static final int EVENT_PINCH = 16;
    public static final int EVENT_ROTATE = 17;
    public static final int EVENT_POINTER_MOVE = 18;
    public static final int EVENT_SCROLL_BEGAN = 19;
    public static final int EVENT_SCROLL_ENDED = 20;
    public static final int EVENT_SCROLL_SETTLED = 21;
    public static final int EVENT_TOP_REACHED = 22;
    public static final int EVENT_SCROLLED_PAST = 23;
    public static final int EVENT_END_REACHED = 24;
    public static final int EVENT_ACTION = 25;
    public static final int EVENT_DISMISS = 26;
    public static final int EVENT_BINDING_SIZE = 9;

    public static final int SCALAR_MARKER_STRING = 0x01;
    public static final int SCALAR_MARKER_BOOL = 0x02;
    public static final int SCALAR_MARKER_INT64 = 0x03;
    public static final int SCALAR_MARKER_FLOAT64 = 0x04;

    public static final int MAX_CHILDREN_PER_NODE = 100000;
    public static final int MAX_EVENTS_PAYLOAD = 65535;
    public static final int MAX_EVENTS_PER_NODE = 1024;
    public static final int MAX_NODE_COUNT = 1000000;
    public static final int MAX_OP_COUNT = 1000000;
    public static final int MAX_PROPS_PER_NODE = 1024;
    public static final int MAX_STRING_LENGTH = 65535;
    public static final int MAX_TREE_DEPTH = 256;

    public static String kindName(int kind) {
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
            default: return null;
        }
    }

    public static String eventKindName(int eventKind) {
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
            default: return null;
        }
    }

    public static String fieldName(int tag) {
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
            default: return null;
        }
    }

    public static String scalarTypeName(int marker) {
        switch (marker) {
            case 0x01: return "string";
            case 0x02: return "bool";
            case 0x03: return "int64";
            case 0x04: return "float64";
            default: return null;
        }
    }

    public static int scalarMarkerFor(String type) {
        if (type == null) return 0;
        switch (type) {
            case "string": return 0x01;
            case "bool": return 0x02;
            case "int64": return 0x03;
            case "float64": return 0x04;
            default: return 0;
        }
    }
}
