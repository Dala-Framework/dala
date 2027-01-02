package com.example.dala;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Pure-Java helpers mapping retained v5 protocol nodes to Compose render data. */
public final class DalaComposeModel {
    private DalaComposeModel() {}

    public enum SupportLevel { SUPPORTED, FALLBACK }

    public static final class RenderSpec {
        public final int kind;
        public final String kindName;
        public final SupportLevel support;
        public final String fallbackReason;

        public RenderSpec(int kind, String kindName, SupportLevel support, String fallbackReason) {
            this.kind = kind;
            this.kindName = kindName;
            this.support = support;
            this.fallbackReason = fallbackReason;
        }

        public boolean isSupported() {
            return support == SupportLevel.SUPPORTED;
        }
    }

    public static final class Option {
        public final String label;
        public final String value;

        public Option(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    private static final Map<Integer, RenderSpec> RENDER_SPECS;
    static {
        Map<Integer, RenderSpec> specs = new HashMap<>();
        // Layout/container components.
        addSpec(specs, DalaProtocol.KIND_COLUMN, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_ROW, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_BOX, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_SCROLL, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_SAFE_AREA, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_CARD, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_GRID, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_MODAL, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_BOTTOM_SHEET, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_TOOLTIP, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_PRESSABLE, SupportLevel.SUPPORTED, null);
        // Content.
        addSpec(specs, DalaProtocol.KIND_TEXT, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_RICH_TEXT, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_LINK, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_BADGE, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_CHIP, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_AVATAR, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_ICON, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_DIVIDER, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_SPACER, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_ACTIVITY_INDICATOR, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_PROGRESS_BAR, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_SKELETON, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_EMPTY_STATE, SupportLevel.SUPPORTED, null);
        // Actions.
        addSpec(specs, DalaProtocol.KIND_BUTTON, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_ICON_BUTTON, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_FAB, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_MENU, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_SWIPE_ACTIONS, SupportLevel.SUPPORTED, null);
        // Inputs.
        addSpec(specs, DalaProtocol.KIND_TEXT_FIELD, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_SEARCH_BAR, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_TOGGLE, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_SWITCH, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_CHECKBOX, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_RADIO, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_SLIDER, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_DROPDOWN_SELECT, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_DATE_PICKER, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_TIME_PICKER, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_SEGMENTED_BUTTON, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_STEPPER, SupportLevel.SUPPORTED, null);
        // Navigation / collections.
        addSpec(specs, DalaProtocol.KIND_TAB_BAR, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_APP_BAR, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_NAV_BAR, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_NAV_DRAWER, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_NAV_RAIL, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_LIST, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_LIST_ITEM, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_PAGER, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_CAROUSEL, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_REFRESH_CONTROL, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_STATUS_BAR, SupportLevel.SUPPORTED, null);
        // Media / embedded.
        addSpec(specs, DalaProtocol.KIND_IMAGE, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_VIDEO, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_WEBVIEW, SupportLevel.SUPPORTED, null);
        addSpec(specs, DalaProtocol.KIND_CAMERA_PREVIEW, SupportLevel.FALLBACK,
                "Camera preview requires platform camera capability.");
        addSpec(specs, DalaProtocol.KIND_NATIVE_VIEW, SupportLevel.SUPPORTED, null);
        RENDER_SPECS = Collections.unmodifiableMap(specs);
    }

    private static void addSpec(Map<Integer, RenderSpec> specs, int kind, SupportLevel support,
                                String reason) {
        specs.put(kind, new RenderSpec(kind, kindName(kind), support, reason));
    }

    public static String kindName(int kind) {
        String name = DalaProtocol.kindName(kind);
        return name != null ? name : "unknown_" + kind;
    }

    public static RenderSpec renderSpec(DalaBinaryProtocol.Node node) {
        if (node == null) {
            return new RenderSpec(-1, "missing", SupportLevel.FALLBACK, "Missing node.");
        }
        RenderSpec spec = RENDER_SPECS.get(node.kind);
        if (spec != null) return spec;
        return new RenderSpec(node.kind, kindName(node.kind), SupportLevel.FALLBACK,
                "Unsupported component kind.");
    }

    public static boolean isSupported(DalaBinaryProtocol.Node node) {
        return renderSpec(node).isSupported();
    }

    public static String fallbackReason(DalaBinaryProtocol.Node node) {
        return renderSpec(node).fallbackReason;
    }

    public static List<DalaBinaryProtocol.Node> flatten(DalaBinaryProtocol.Node root) {
        List<DalaBinaryProtocol.Node> out = new ArrayList<>();
        flattenInto(root, out);
        return out;
    }

    private static void flattenInto(DalaBinaryProtocol.Node node, List<DalaBinaryProtocol.Node> out) {
        if (node == null) return;
        out.add(node);
        for (DalaBinaryProtocol.Node child : node.children) {
            flattenInto(child, out);
        }
    }

    public static DalaBinaryProtocol.EventBinding event(DalaBinaryProtocol.Node node, int kind) {
        if (node == null) return null;
        for (DalaBinaryProtocol.EventBinding binding : node.events) {
            if (binding.kind == kind) return binding;
        }
        return null;
    }

    public static boolean hasEvent(DalaBinaryProtocol.Node node, int kind) {
        return event(node, kind) != null;
    }

    public static int changeEventKind(DalaBinaryProtocol.Node node) {
        if (hasEvent(node, DalaProtocol.EVENT_CHANGE)) return DalaProtocol.EVENT_CHANGE;
        if (hasEvent(node, DalaProtocol.EVENT_SELECT)) return DalaProtocol.EVENT_SELECT;
        if (hasEvent(node, DalaProtocol.EVENT_TAP)) return DalaProtocol.EVENT_TAP;
        return -1;
    }

    public static int selectEventKind(DalaBinaryProtocol.Node node) {
        if (hasEvent(node, DalaProtocol.EVENT_SELECT)) return DalaProtocol.EVENT_SELECT;
        if (hasEvent(node, DalaProtocol.EVENT_CHANGE)) return DalaProtocol.EVENT_CHANGE;
        if (hasEvent(node, DalaProtocol.EVENT_TAP)) return DalaProtocol.EVENT_TAP;
        return -1;
    }

    public static DalaBinaryProtocol.ScalarValue scalarProp(
            DalaBinaryProtocol.Node node, int tag) {
        if (node == null) return null;
        Object value = node.props.get(tag);
        return value instanceof DalaBinaryProtocol.ScalarValue
                ? (DalaBinaryProtocol.ScalarValue) value
                : null;
    }

    public static String scalarString(DalaBinaryProtocol.Node node, int tag, String fallback) {
        DalaBinaryProtocol.ScalarValue value = scalarProp(node, tag);
        return value != null && value.isString() ? value.asString() : fallback;
    }

    public static boolean scalarBool(DalaBinaryProtocol.Node node, int tag, boolean fallback) {
        DalaBinaryProtocol.ScalarValue value = scalarProp(node, tag);
        return value != null && value.isBool() ? value.asBool() : fallback;
    }

    public static long scalarLong(DalaBinaryProtocol.Node node, int tag, long fallback) {
        DalaBinaryProtocol.ScalarValue value = scalarProp(node, tag);
        if (value == null) return fallback;
        if (value.isInt64()) return value.asInt64();
        if (value.isFloat64()) return (long) value.asFloat64();
        return fallback;
    }

    public static double scalarDouble(DalaBinaryProtocol.Node node, int tag, double fallback) {
        DalaBinaryProtocol.ScalarValue value = scalarProp(node, tag);
        if (value == null) return fallback;
        if (value.isFloat64()) return value.asFloat64();
        if (value.isInt64()) return (double) value.asInt64();
        return fallback;
    }

    public static String stringProp(DalaBinaryProtocol.Node node, int tag, String fallback) {
        if (node == null) return fallback;
        Object value = node.props.get(tag);
        if (value instanceof String) return (String) value;
        if (value instanceof DalaBinaryProtocol.ScalarValue) {
            DalaBinaryProtocol.ScalarValue scalar = (DalaBinaryProtocol.ScalarValue) value;
            return scalar.isString() ? scalar.asString() : fallback;
        }
        return fallback;
    }

    public static boolean boolProp(DalaBinaryProtocol.Node node, int tag, boolean fallback) {
        if (node == null) return fallback;
        Object value = node.props.get(tag);
        if (value instanceof Boolean) return (Boolean) value;
        if (value instanceof DalaBinaryProtocol.ScalarValue) {
            DalaBinaryProtocol.ScalarValue scalar = (DalaBinaryProtocol.ScalarValue) value;
            return scalar.isBool() ? scalar.asBool() : fallback;
        }
        return fallback;
    }

    public static double numberProp(DalaBinaryProtocol.Node node, int tag, double fallback) {
        if (node == null) return fallback;
        Object value = node.props.get(tag);
        if (value instanceof Number) return ((Number) value).doubleValue();
        if (value instanceof DalaBinaryProtocol.ScalarValue) {
            DalaBinaryProtocol.ScalarValue scalar = (DalaBinaryProtocol.ScalarValue) value;
            if (scalar.isFloat64()) return scalar.asFloat64();
            if (scalar.isInt64()) return (double) scalar.asInt64();
        }
        return fallback;
    }

    public static int intProp(DalaBinaryProtocol.Node node, int tag, int fallback) {
        if (node == null) return fallback;
        Object value = node.props.get(tag);
        if (value instanceof Number) return ((Number) value).intValue();
        if (value instanceof DalaBinaryProtocol.ScalarValue) {
            DalaBinaryProtocol.ScalarValue scalar = (DalaBinaryProtocol.ScalarValue) value;
            if (scalar.isInt64()) return (int) scalar.asInt64();
            if (scalar.isFloat64()) return (int) scalar.asFloat64();
        }
        return fallback;
    }

    public static boolean disabled(DalaBinaryProtocol.Node node) {
        return boolProp(node, DalaProtocol.FIELD_DISABLED, false);
    }

    public static String text(DalaBinaryProtocol.Node node) {
        String text = stringProp(node, DalaProtocol.FIELD_TEXT, "");
        if (!text.isEmpty()) return text;
        text = stringProp(node, DalaProtocol.FIELD_TITLE, "");
        if (!text.isEmpty()) return text;
        return stringProp(node, DalaProtocol.FIELD_LABEL, "");
    }

    public static String placeholder(DalaBinaryProtocol.Node node) {
        return stringProp(node, DalaProtocol.FIELD_PLACEHOLDER, "");
    }

    public static String selectedValue(DalaBinaryProtocol.Node node) {
        DalaBinaryProtocol.ScalarValue scalar = scalarProp(node, DalaProtocol.FIELD_VALUE);
        if (scalar != null) {
            if (scalar.isString()) return scalar.asString();
            if (scalar.isInt64()) return Long.toString(scalar.asInt64());
            if (scalar.isFloat64()) return Double.toString(scalar.asFloat64());
            if (scalar.isBool()) return Boolean.toString(scalar.asBool());
        }
        return "";
    }

    public static double numericValue(DalaBinaryProtocol.Node node, double fallback) {
        DalaBinaryProtocol.ScalarValue scalar = scalarProp(node, DalaProtocol.FIELD_VALUE);
        if (scalar != null) {
            if (scalar.isFloat64()) return scalar.asFloat64();
            if (scalar.isInt64()) return (double) scalar.asInt64();
            if (scalar.isString()) {
                try {
                    double parsed = Double.parseDouble(scalar.asString());
                    if (!Double.isNaN(parsed) && !Double.isInfinite(parsed)) return parsed;
                } catch (NumberFormatException ignored) {
                    // Fall through.
                }
            }
        }
        return numberProp(node, DalaProtocol.FIELD_VALUE, fallback);
    }

    public static double sliderValue(DalaBinaryProtocol.Node node) {
        // Schema v5 has no min/max tags; callers provide defaults via numericValue when needed.
        return numericValue(node, 0.0);
    }

    public static boolean checked(DalaBinaryProtocol.Node node) {
        DalaBinaryProtocol.ScalarValue scalar = scalarProp(node, DalaProtocol.FIELD_VALUE);
        if (scalar != null && scalar.isBool()) return scalar.asBool();
        return boolProp(node, DalaProtocol.FIELD_VALUE, false);
    }

    public static Integer parseColor(String raw) {
        if (raw == null) return null;
        String value = raw.trim();
        if (value.isEmpty()) return null;
        try {
            if (value.startsWith("#")) {
                String hex = value.substring(1);
                if (hex.length() == 6) {
                    long rgb = Long.parseLong(hex, 16);
                    return (int) (0xFF000000L | rgb);
                }
                if (hex.length() == 8) {
                    long argb = Long.parseLong(hex, 16);
                    return (int) argb;
                }
            }
            // Minimal named-color support for common values used by tests/renderers.
            String lower = value.toLowerCase();
            if ("black".equals(lower)) return 0xFF000000;
            if ("white".equals(lower)) return 0xFFFFFFFF;
            if ("red".equals(lower)) return 0xFFFF0000;
            if ("green".equals(lower)) return 0xFF00FF00;
            if ("blue".equals(lower)) return 0xFF0000FF;
            if ("transparent".equals(lower)) return 0x00000000;
            return null;
        } catch (Exception ignored) {
            return null;
        }
    }

    public static Integer color(DalaBinaryProtocol.Node node, int tag) {
        return parseColor(stringProp(node, tag, ""));
    }

    public static int paddingPx(DalaBinaryProtocol.Node node) {
        return (int) Math.round(numberProp(node, DalaProtocol.FIELD_PADDING, 0.0));
    }

    public static int widthPx(DalaBinaryProtocol.Node node) {
        return (int) Math.round(numberProp(node, DalaProtocol.FIELD_WIDTH, 0.0));
    }

    public static int heightPx(DalaBinaryProtocol.Node node) {
        return (int) Math.round(numberProp(node, DalaProtocol.FIELD_HEIGHT, 0.0));
    }

    public static float borderWidthPx(DalaBinaryProtocol.Node node) {
        return (float) numberProp(node, DalaProtocol.FIELD_THICKNESS, 0.0);
    }

    public static float cornerRadiusPx(DalaBinaryProtocol.Node node) {
        // Schema v5 has no radius tag; use thickness only for divider-like widths.
        return 0.0f;
    }

    public static float fontSizeSp(DalaBinaryProtocol.Node node, float fallback) {
        double value = numberProp(node, DalaProtocol.FIELD_FIXED_SIZE, 0.0);
        return value > 0 ? (float) value : fallback;
    }

    public static String textAlign(DalaBinaryProtocol.Node node) {
        return "start";
    }

    public static String fontWeight(DalaBinaryProtocol.Node node) {
        return "normal";
    }

    public static boolean underline(DalaBinaryProtocol.Node node) {
        return boolProp(node, DalaProtocol.FIELD_UNDERLINE, false);
    }

    public static List<Option> options(DalaBinaryProtocol.Node node) {
        String raw = stringProp(node, DalaProtocol.FIELD_OPTIONS, "");
        if (raw.isEmpty()) return Collections.emptyList();
        try {
            Object parsed = MiniJson.parse(raw);
            if (!(parsed instanceof List)) {
                List<Option> fallback = new ArrayList<>();
                fallback.add(new Option(raw, raw));
                return fallback;
            }
            List<?> array = (List<?>) parsed;
            List<Option> out = new ArrayList<>();
            for (Object item : array) {
                if (item instanceof Map) {
                    @SuppressWarnings("unchecked")
                    Map<String, Object> obj = (Map<String, Object>) item;
                    String value = stringValue(obj.get("value"));
                    if (value.isEmpty()) value = stringValue(obj.get("id"));
                    if (value.isEmpty()) value = stringValue(obj.get("label"));
                    String label = stringValue(obj.get("label"));
                    if (label.isEmpty()) label = value;
                    out.add(new Option(label, value));
                } else if (item instanceof String) {
                    String value = (String) item;
                    out.add(new Option(value, value));
                }
            }
            return out;
        } catch (Exception ignored) {
            List<Option> fallback = new ArrayList<>();
            fallback.add(new Option(raw, raw));
            return fallback;
        }
    }

    private static String stringValue(Object value) {
        return value instanceof String ? (String) value : (value == null ? "" : String.valueOf(value));
    }

    /** Minimal JSON parser for option payloads (no Android/org.json dependency). */
    static final class MiniJson {
        private final String s;
        private int p;

        private MiniJson(String s) { this.s = s; }

        static Object parse(String json) {
            MiniJson parser = new MiniJson(json);
            Object value = parser.readValue();
            parser.skipWs();
            if (parser.p != parser.s.length()) throw new IllegalArgumentException("trailing JSON");
            return value;
        }

        private Object readValue() {
            skipWs();
            if (p >= s.length()) throw new IllegalArgumentException("unexpected end");
            char c = s.charAt(p);
            if (c == '{') return readObject();
            if (c == '[') return readArray();
            if (c == '"') return readString();
            if (c == 't' && s.startsWith("true", p)) { p += 4; return Boolean.TRUE; }
            if (c == 'f' && s.startsWith("false", p)) { p += 5; return Boolean.FALSE; }
            if (c == 'n' && s.startsWith("null", p)) { p += 4; return null; }
            if (c == '-' || (c >= '0' && c <= '9')) return readNumber();
            throw new IllegalArgumentException("unexpected char: " + c);
        }

        private Map<String, Object> readObject() {
            Map<String, Object> out = new HashMap<>();
            expect('{');
            skipWs();
            if (consume('}')) return out;
            while (true) {
                skipWs();
                String key = readString();
                skipWs();
                expect(':');
                out.put(key, readValue());
                skipWs();
                if (consume('}')) return out;
                expect(',');
            }
        }

        private List<Object> readArray() {
            List<Object> out = new ArrayList<>();
            expect('[');
            skipWs();
            if (consume(']')) return out;
            while (true) {
                out.add(readValue());
                skipWs();
                if (consume(']')) return out;
                expect(',');
            }
        }

        private String readString() {
            expect('"');
            StringBuilder out = new StringBuilder();
            while (p < s.length()) {
                char c = s.charAt(p++);
                if (c == '"') return out.toString();
                if (c == '\\') {
                    if (p >= s.length()) throw new IllegalArgumentException("bad escape");
                    char e = s.charAt(p++);
                    switch (e) {
                        case '"': out.append('"'); break;
                        case '\\': out.append('\\'); break;
                        case '/': out.append('/'); break;
                        case 'b': out.append('\b'); break;
                        case 'f': out.append('\f'); break;
                        case 'n': out.append('\n'); break;
                        case 'r': out.append('\r'); break;
                        case 't': out.append('\t'); break;
                        case 'u':
                            if (p + 4 > s.length()) throw new IllegalArgumentException("bad unicode escape");
                            out.append((char) Integer.parseInt(s.substring(p, p + 4), 16));
                            p += 4;
                            break;
                        default: throw new IllegalArgumentException("bad escape: " + e);
                    }
                } else {
                    out.append(c);
                }
            }
            throw new IllegalArgumentException("unterminated string");
        }

        private Number readNumber() {
            int start = p;
            if (s.charAt(p) == '-') p++;
            while (p < s.length() && Character.isDigit(s.charAt(p))) p++;
            boolean decimal = false;
            if (p < s.length() && s.charAt(p) == '.') {
                decimal = true; p++;
                while (p < s.length() && Character.isDigit(s.charAt(p))) p++;
            }
            if (p < s.length() && (s.charAt(p) == 'e' || s.charAt(p) == 'E')) {
                decimal = true; p++;
                if (p < s.length() && (s.charAt(p) == '+' || s.charAt(p) == '-')) p++;
                while (p < s.length() && Character.isDigit(s.charAt(p))) p++;
            }
            String raw = s.substring(start, p);
            if (decimal) return Double.valueOf(raw);
            try { return Long.valueOf(raw); } catch (NumberFormatException e) { return Double.valueOf(raw); }
        }

        private void skipWs() { while (p < s.length() && Character.isWhitespace(s.charAt(p))) p++; }
        private void expect(char c) { skipWs(); if (p >= s.length() || s.charAt(p++) != c) throw new IllegalArgumentException("expected " + c); }
        private boolean consume(char c) { if (p < s.length() && s.charAt(p) == c) { p++; return true; } return false; }
    }

    public static int selectedIndex(DalaBinaryProtocol.Node node) {
        List<Option> opts = options(node);
        String selected = selectedValue(node);
        for (int i = 0; i < opts.size(); i++) {
            if (opts.get(i).value.equals(selected)) return i;
        }
        return intProp(node, DalaProtocol.FIELD_INDEX, -1);
    }
}
