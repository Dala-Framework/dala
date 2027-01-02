package com.example.dala;

import java.util.List;

/** Host-JVM tests for DalaComposeModel typed prop/option/fallback resolution. */
public final class DalaComposeModelHarness {
    private DalaComposeModelHarness() {}

    public static void main(String[] args) throws Exception {
        testNumericStringBoolConversion();
        testJsonOptionsAndSelection();
        testFallbackSelectionAndMetadata();
        testEventKindSelection();
        System.out.println("java compose model harness: passed");
    }

    private static void testEventKindSelection() {
        DalaBinaryProtocol.Node changeOnly = node(DalaProtocol.KIND_SLIDER);
        changeOnly.events.add(new DalaBinaryProtocol.EventBinding(DalaProtocol.EVENT_CHANGE, 1));
        check(DalaComposeModel.changeEventKind(changeOnly) == DalaProtocol.EVENT_CHANGE, "change kind");
        check(DalaComposeModel.selectEventKind(changeOnly) == DalaProtocol.EVENT_CHANGE, "select falls back to change");

        DalaBinaryProtocol.Node selectOnly = node(DalaProtocol.KIND_DROPDOWN_SELECT);
        selectOnly.events.add(new DalaBinaryProtocol.EventBinding(DalaProtocol.EVENT_SELECT, 2));
        check(DalaComposeModel.changeEventKind(selectOnly) == DalaProtocol.EVENT_SELECT, "change falls back to select");
        check(DalaComposeModel.selectEventKind(selectOnly) == DalaProtocol.EVENT_SELECT, "select kind");

        DalaBinaryProtocol.Node tapOnly = node(DalaProtocol.KIND_BUTTON);
        tapOnly.events.add(new DalaBinaryProtocol.EventBinding(DalaProtocol.EVENT_TAP, 3));
        check(DalaComposeModel.changeEventKind(tapOnly) == DalaProtocol.EVENT_TAP, "tap fallback");
        check(DalaComposeModel.selectEventKind(tapOnly) == DalaProtocol.EVENT_TAP, "select tap fallback");

        DalaBinaryProtocol.Node none = node(DalaProtocol.KIND_TEXT);
        check(DalaComposeModel.changeEventKind(none) == -1, "no event kind");
        check(DalaComposeModel.selectEventKind(none) == -1, "no select kind");
    }

    private static DalaBinaryProtocol.Node node(int kind) {
        DalaBinaryProtocol.Node n = new DalaBinaryProtocol.Node();
        n.id = 1;
        n.kind = kind;
        return n;
    }

    private static void testNumericStringBoolConversion() {
        DalaBinaryProtocol.Node n = node(DalaProtocol.KIND_SLIDER);
        n.props.put(DalaProtocol.FIELD_VALUE, DalaBinaryProtocol.ScalarValue.ofInt64(7));
        n.props.put(DalaProtocol.FIELD_DISABLED, true);
        n.props.put(DalaProtocol.FIELD_TITLE, "Volume");

        check(DalaComposeModel.numericValue(n, 0) == 7.0, "int64 numericValue");
        check(DalaComposeModel.sliderValue(n) == 7.0, "slider value from int64");
        check(DalaComposeModel.disabled(n), "disabled bool prop");
        check("Volume".equals(DalaComposeModel.text(n)), "title fallback text");

        DalaBinaryProtocol.Node f = node(DalaProtocol.KIND_SLIDER);
        f.props.put(DalaProtocol.FIELD_VALUE, DalaBinaryProtocol.ScalarValue.ofFloat64(2.5));
        check(DalaComposeModel.numericValue(f, 0) == 2.5, "float64 numericValue");
        check(DalaComposeModel.sliderValue(f) == 2.5, "slider float64");

        DalaBinaryProtocol.Node s = node(DalaProtocol.KIND_DATE_PICKER);
        s.props.put(DalaProtocol.FIELD_VALUE, DalaBinaryProtocol.ScalarValue.ofString("1712345678.5"));
        check(DalaComposeModel.numericValue(s, 0) == 1712345678.5, "numeric string scalar");
        check("1712345678.5".equals(DalaComposeModel.selectedValue(s)), "selectedValue string");

        DalaBinaryProtocol.Node b = node(DalaProtocol.KIND_TOGGLE);
        b.props.put(DalaProtocol.FIELD_VALUE, DalaBinaryProtocol.ScalarValue.ofBool(true));
        check(DalaComposeModel.checked(b), "bool scalar checked");
        check(DalaComposeModel.scalarBool(b, DalaProtocol.FIELD_VALUE, false), "scalarBool");
        check(!DalaComposeModel.scalarBool(s, DalaProtocol.FIELD_VALUE, false), "scalarBool rejects string");

        DalaBinaryProtocol.Node bad = node(DalaProtocol.KIND_TEXT_FIELD);
        bad.props.put(DalaProtocol.FIELD_VALUE, DalaBinaryProtocol.ScalarValue.ofString("not-a-number"));
        check(DalaComposeModel.numericValue(bad, 42) == 42, "invalid numeric string falls back");

        DalaBinaryProtocol.Node missing = node(DalaProtocol.KIND_SLIDER);
        check(DalaComposeModel.sliderValue(missing) == 0.0, "missing numeric value falls back to 0");
        check(!DalaComposeModel.checked(missing), "missing bool falls back false");
        check(!DalaComposeModel.disabled(missing), "missing disabled falls back false");

        check(Integer.valueOf(0xFF112233).equals(DalaComposeModel.parseColor("#FF112233")), "parse #AARRGGBB");
        check(Integer.valueOf(0xFF112233).equals(DalaComposeModel.parseColor("#112233")), "parse #RRGGBB");
        check(DalaComposeModel.parseColor("nope") == null, "invalid color null");
        check(DalaComposeModel.parseColor("red").intValue() == 0xFFFF0000, "named color");
    }

    private static void testJsonOptionsAndSelection() {
        DalaBinaryProtocol.Node n = node(DalaProtocol.KIND_DROPDOWN_SELECT);
        n.props.put(DalaProtocol.FIELD_OPTIONS, "[{\"label\":\"One\",\"value\":\"1\"},{\"label\":\"Two\",\"value\":\"2\"}]");
        n.props.put(DalaProtocol.FIELD_VALUE, DalaBinaryProtocol.ScalarValue.ofString("2"));
        List<DalaComposeModel.Option> options = DalaComposeModel.options(n);
        check(options.size() == 2, "two options parsed");
        check("One".equals(options.get(0).label) && "1".equals(options.get(0).value), "first option");
        check("Two".equals(options.get(1).label) && "2".equals(options.get(1).value), "second option");
        check(DalaComposeModel.selectedIndex(n) == 1, "selected index from string scalar");

        DalaBinaryProtocol.Node fallback = node(DalaProtocol.KIND_DROPDOWN_SELECT);
        fallback.props.put(DalaProtocol.FIELD_OPTIONS, "not-json");
        List<DalaComposeModel.Option> bad = DalaComposeModel.options(fallback);
        check(bad.size() == 1 && "not-json".equals(bad.get(0).value), "malformed options fallback");

        DalaBinaryProtocol.Node numericSelected = node(DalaProtocol.KIND_DROPDOWN_SELECT);
        numericSelected.props.put(DalaProtocol.FIELD_OPTIONS, "[{\"label\":\"A\",\"value\":\"10\"}]");
        numericSelected.props.put(DalaProtocol.FIELD_VALUE, DalaBinaryProtocol.ScalarValue.ofInt64(10));
        check("10".equals(DalaComposeModel.selectedValue(numericSelected)), "int64 selected value string");
        check(DalaComposeModel.selectedIndex(numericSelected) == 0, "selected index from int64 scalar");

        DalaBinaryProtocol.Node indexSelected = node(DalaProtocol.KIND_TAB_BAR);
        indexSelected.props.put(DalaProtocol.FIELD_OPTIONS, "[{\"label\":\"Home\",\"value\":\"home\"},{\"label\":\"Search\",\"value\":\"search\"}]");
        indexSelected.props.put(DalaProtocol.FIELD_INDEX, 1);
        check(DalaComposeModel.selectedIndex(indexSelected) == 1, "selected index from index prop");
    }

    private static void testFallbackSelectionAndMetadata() {
        // Every known catalog kind must resolve to an explicit render spec.
        int[] kinds = {
            DalaProtocol.KIND_ACTIVITY_INDICATOR, DalaProtocol.KIND_APP_BAR, DalaProtocol.KIND_AVATAR,
            DalaProtocol.KIND_BADGE, DalaProtocol.KIND_BOTTOM_SHEET, DalaProtocol.KIND_BOX,
            DalaProtocol.KIND_BUTTON, DalaProtocol.KIND_CAMERA_PREVIEW, DalaProtocol.KIND_CARD,
            DalaProtocol.KIND_CAROUSEL, DalaProtocol.KIND_CHECKBOX, DalaProtocol.KIND_CHIP,
            DalaProtocol.KIND_COLUMN, DalaProtocol.KIND_DATE_PICKER, DalaProtocol.KIND_DIVIDER,
            DalaProtocol.KIND_DROPDOWN_SELECT, DalaProtocol.KIND_EMPTY_STATE, DalaProtocol.KIND_FAB,
            DalaProtocol.KIND_GRID, DalaProtocol.KIND_ICON, DalaProtocol.KIND_ICON_BUTTON,
            DalaProtocol.KIND_IMAGE, DalaProtocol.KIND_LINK, DalaProtocol.KIND_LIST,
            DalaProtocol.KIND_LIST_ITEM, DalaProtocol.KIND_MENU, DalaProtocol.KIND_MODAL,
            DalaProtocol.KIND_NATIVE_VIEW, DalaProtocol.KIND_NAV_BAR, DalaProtocol.KIND_NAV_DRAWER,
            DalaProtocol.KIND_NAV_RAIL, DalaProtocol.KIND_PAGER, DalaProtocol.KIND_PRESSABLE,
            DalaProtocol.KIND_PROGRESS_BAR, DalaProtocol.KIND_RADIO, DalaProtocol.KIND_REFRESH_CONTROL,
            DalaProtocol.KIND_RICH_TEXT, DalaProtocol.KIND_ROW, DalaProtocol.KIND_SAFE_AREA,
            DalaProtocol.KIND_SCROLL, DalaProtocol.KIND_SEARCH_BAR, DalaProtocol.KIND_SEGMENTED_BUTTON,
            DalaProtocol.KIND_SKELETON, DalaProtocol.KIND_SLIDER, DalaProtocol.KIND_SNACKBAR,
            DalaProtocol.KIND_SPACER, DalaProtocol.KIND_STATUS_BAR, DalaProtocol.KIND_STEPPER,
            DalaProtocol.KIND_SWIPE_ACTIONS, DalaProtocol.KIND_SWITCH, DalaProtocol.KIND_TAB_BAR,
            DalaProtocol.KIND_TEXT, DalaProtocol.KIND_TEXT_FIELD, DalaProtocol.KIND_TIME_PICKER,
            DalaProtocol.KIND_TOGGLE, DalaProtocol.KIND_TOOLTIP, DalaProtocol.KIND_VIDEO,
            DalaProtocol.KIND_WEBVIEW
        };
        for (int kind : kinds) {
            DalaComposeModel.RenderSpec s = DalaComposeModel.renderSpec(node(kind));
            check(s != null, "render spec exists for kind " + kind);
            check(s.kindName != null && !s.kindName.isEmpty(), "kind name for " + kind);
            if (!s.isSupported()) {
                check(s.fallbackReason != null && !s.fallbackReason.isEmpty(),
                        "fallback reason for unsupported kind " + kind);
            }
        }

        DalaBinaryProtocol.Node unknown = node(999);
        DalaComposeModel.RenderSpec spec = DalaComposeModel.renderSpec(unknown);
        check(!spec.isSupported(), "unknown kind fallback");
        check("Unsupported component kind.".equals(spec.fallbackReason), "unknown fallback reason");
        check(spec.kindName.contains("unknown"), "unknown kind name");

        DalaBinaryProtocol.Node camera = node(DalaProtocol.KIND_CAMERA_PREVIEW);
        DalaComposeModel.RenderSpec cameraSpec = DalaComposeModel.renderSpec(camera);
        check(!cameraSpec.isSupported(), "camera preview explicit fallback");
        check(cameraSpec.fallbackReason != null && cameraSpec.fallbackReason.contains("camera"),
                "camera fallback reason");

        DalaBinaryProtocol.Node button = node(DalaProtocol.KIND_BUTTON);
        DalaComposeModel.RenderSpec buttonSpec = DalaComposeModel.renderSpec(button);
        check(buttonSpec.isSupported(), "button supported");
        check(buttonSpec.fallbackReason == null, "supported has no fallback reason");

        DalaBinaryProtocol.Node root = node(DalaProtocol.KIND_COLUMN);
        DalaBinaryProtocol.Node child = node(DalaProtocol.KIND_TEXT);
        child.props.put(DalaProtocol.FIELD_TEXT, "hello");
        root.children.add(child);
        List<DalaBinaryProtocol.Node> flat = DalaComposeModel.flatten(root);
        check(flat.size() == 2 && flat.get(1).kind == DalaProtocol.KIND_TEXT, "flatten");

        DalaBinaryProtocol.Node withEvent = node(DalaProtocol.KIND_BUTTON);
        withEvent.events.add(new DalaBinaryProtocol.EventBinding(DalaProtocol.EVENT_TAP, 7));
        check(DalaComposeModel.event(withEvent, DalaProtocol.EVENT_TAP) != null, "event lookup");
        check(DalaComposeModel.event(withEvent, DalaProtocol.EVENT_CHANGE) == null, "missing event");
    }

    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError("DalaComposeModelHarness: " + message);
    }
}
