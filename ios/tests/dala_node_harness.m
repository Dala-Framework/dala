// Host-runnable Objective-C tests for DalaNode typed decoding and equality.
// Build/run: ios/tests/run_node_harness.sh

#import <Foundation/Foundation.h>
#include <math.h>
#include <stdlib.h>
#import "../DalaNode.h"
#import "../DalaProtocol.h"
#import "../DalaBinaryProtocol.h"
#import "../DalaScalar.h"
#import "../DalaUIBridge.h"

static uint64_t g_lastRegId = 0;
static uint8_t g_lastKind = 0;
static int g_eventCount = 0;
static int g_lastBool = 0;
static double g_lastDouble = 0.0;
static NSString *g_lastString = nil;
static NSString *g_lastJson = nil;

void dala_ui_event_void(uint64_t reg_id, uint8_t kind) {
    g_lastRegId = reg_id;
    g_lastKind = kind;
    g_eventCount++;
}

void dala_ui_event_string(uint64_t reg_id, uint8_t kind, const char *utf8) {
    g_lastRegId = reg_id;
    g_lastKind = kind;
    g_lastString = utf8 ? [NSString stringWithUTF8String:utf8] : @"";
    g_eventCount++;
}

void dala_ui_event_bool(uint64_t reg_id, uint8_t kind, int value) {
    g_lastRegId = reg_id;
    g_lastKind = kind;
    g_lastBool = value;
    g_eventCount++;
}

void dala_ui_event_double(uint64_t reg_id, uint8_t kind, double value) {
    g_lastRegId = reg_id;
    g_lastKind = kind;
    g_lastDouble = value;
    g_eventCount++;
}

void dala_ui_event_json(uint64_t reg_id, uint8_t kind, const char *json) {
    g_lastRegId = reg_id;
    g_lastKind = kind;
    g_lastJson = json ? [NSString stringWithUTF8String:json] : @"{}";
    g_eventCount++;
}

void dala_ui_component_event(uint64_t handle, const char *event, const char *payload_json) {
    (void)handle;
    (void)event;
    (void)payload_json;
}

static void requireCondition(BOOL condition, NSString *message) {
    if (!condition) {
        NSLog(@"objc node harness assertion failed: %@", message);
        exit(1);
    }
}

static void resetEvents(void) {
    g_lastRegId = 0;
    g_lastKind = 0;
    g_eventCount = 0;
    g_lastBool = 0;
    g_lastDouble = 0.0;
    g_lastString = nil;
    g_lastJson = nil;
}

static NSMutableDictionary *nodeDict(uint64_t nodeId, uint8_t kind,
                                     NSDictionary *props, NSArray *events,
                                     NSArray *children) {
    return [@{
        @"id": @(nodeId),
        @"kind": @(kind),
        @"layout_hash": @(0),
        @"props": props ?: @{},
        @"events": events ?: @[],
        @"children": children ?: @[],
    } mutableCopy];
}

static NSDictionary *eventBinding(uint8_t kind, uint64_t regId) {
    return @{@"kind": @(kind), @"reg_id": @(regId)};
}

static DalaNode *decodeNode(NSDictionary *dict) {
    DalaNode *node = [DalaNode decodeProtocolTreeDictionary:dict];
    requireCondition(node != nil, @"decode protocol node dictionary");
    return node;
}

static void testTypedValueDecoding(void) {
    DalaNode *sliderInt = decodeNode(nodeDict(10, DALA_KIND_SLIDER, @{
        @(DALA_FIELD_VALUE): [DalaScalar scalarWithInt64:42],
    }, nil, nil));
    requireCondition(sliderInt.value == 42.0, @"int64 slider value");
    requireCondition([sliderInt resolvedNumericValue] == 42.0,
                    @"int64 resolved numeric value");
    requireCondition(sliderInt.valueScalar.isInt64, @"int64 scalar kind preserved");

    DalaNode *sliderFloat = decodeNode(nodeDict(11, DALA_KIND_SLIDER, @{
        @(DALA_FIELD_VALUE): [DalaScalar scalarWithFloat64:2.5],
    }, nil, nil));
    requireCondition(sliderFloat.value == 2.5, @"float64 slider value");
    requireCondition([sliderFloat resolvedNumericValue] == 2.5,
                    @"float64 resolved numeric value");
    requireCondition(sliderFloat.valueScalar.isFloat64, @"float64 scalar kind preserved");

    DalaNode *toggle = decodeNode(nodeDict(12, DALA_KIND_TOGGLE, @{
        @(DALA_FIELD_VALUE): [DalaScalar scalarWithBool:YES],
    }, nil, nil));
    requireCondition(toggle.checked == YES, @"bool toggle checked");
    requireCondition(toggle.valueScalar.isBool, @"bool scalar kind preserved");
    requireCondition(isnan([toggle resolvedNumericValue]),
                    @"bool is not a numeric value");

    NSArray *options = @[@{@"label": @"One", @"value": @"one"}];
    DalaNode *dropdown = decodeNode(nodeDict(13, DALA_KIND_DROPDOWN_SELECT, @{
        @(DALA_FIELD_VALUE): [DalaScalar scalarWithString:@"one"],
        @(DALA_FIELD_OPTIONS): options,
    }, nil, nil));
    requireCondition((dropdown.selectedValue != nil) &&
                     [dropdown.selectedValue isEqualToString:@"one"],
                     @"string dropdown selected value");
    requireCondition(dropdown.valueScalar.isString, @"string scalar kind preserved");
    requireCondition([dropdown.dropdownOptions isEqual:options], @"dropdown options decoded");
    requireCondition(isnan([dropdown resolvedNumericValue]),
                    @"non-numeric string is not numeric");

    // Date/time pickers accept int64, float64, and numeric-string tag 25 values.
    DalaNode *dateString = decodeNode(nodeDict(14, DALA_KIND_DATE_PICKER, @{
        @(DALA_FIELD_VALUE): [DalaScalar scalarWithString:@"1712345678.5"],
    }, nil, nil));
    requireCondition((dateString.selectedValue != nil) &&
                     [dateString.selectedValue isEqualToString:@"1712345678.5"],
                     @"date picker string value retained");
    requireCondition([dateString resolvedNumericValue] == 1712345678.5,
                    @"date picker numeric string resolved");
    requireCondition(dateString.value == 1712345678.5,
                    @"numeric string populates numeric value");

    DalaNode *timeInt = decodeNode(nodeDict(15, DALA_KIND_TIME_PICKER, @{
        @(DALA_FIELD_VALUE): [DalaScalar scalarWithInt64:1700000000],
    }, nil, nil));
    requireCondition([timeInt resolvedNumericValue] == 1700000000.0,
                    @"time picker int64 resolved");

    DalaNode *dateFloat = decodeNode(nodeDict(16, DALA_KIND_DATE_PICKER, @{
        @(DALA_FIELD_VALUE): [DalaScalar scalarWithFloat64:1700000000.25],
    }, nil, nil));
    requireCondition([dateFloat resolvedNumericValue] == 1700000000.25,
                    @"date picker float64 resolved");

    // Decode the canonical scalar vector end-to-end through DalaNode.
    NSString *dir = [[NSFileManager defaultManager] currentDirectoryPath];
    NSString *vectorPath = [dir stringByAppendingPathComponent:
        @"priv/protocol/vectors/full_tree_scalar_values_v5.bin"];
    NSData *vectorData = [NSData dataWithContentsOfFile:vectorPath];
    requireCondition(vectorData != nil, @"load scalar vector");
    NSError *decodeError = nil;
    NSDictionary *tree = [DalaBinaryProtocol decodeFullTree:vectorData error:&decodeError];
    requireCondition(tree != nil, @"decode scalar vector tree");
    DalaNode *root = decodeNode(tree);
    requireCondition(root != nil && root.children.count > 0, @"decode scalar vector root");

    NSUInteger stringCount = 0, boolCount = 0, intCount = 0, floatCount = 0;
    NSMutableArray<DalaNode *> *stack = [NSMutableArray arrayWithObject:root];
    while (stack.count > 0) {
        DalaNode *node = stack.lastObject;
        [stack removeLastObject];
        if (node.valueScalar.isString) stringCount++;
        if (node.valueScalar.isBool) boolCount++;
        if (node.valueScalar.isInt64) intCount++;
        if (node.valueScalar.isFloat64) floatCount++;
        [stack addObjectsFromArray:node.children];
    }
    requireCondition(stringCount > 0 && boolCount > 0 && intCount > 0 && floatCount > 0,
                     @"scalar vector populates every typed value");
}

static void testAuthoritativeEqualityAndProps(void) {
    NSDictionary *baseProps = @{
        @(DALA_FIELD_TEXT): @"Choose",
        @(DALA_FIELD_TITLE): @"Title",
        @(DALA_FIELD_PLACEHOLDER): @"Placeholder",
        @(DALA_FIELD_URL): @"https://example.com",
        @(DALA_FIELD_DISABLED): @NO,
        @(DALA_FIELD_UNDERLINE): @YES,
        @(DALA_FIELD_SHOW_INDICATOR): @YES,
        @(DALA_FIELD_INDEX): @2,
        @(DALA_FIELD_VALUE): [DalaScalar scalarWithString:@"a"],
        @(DALA_FIELD_OPTIONS): @[@{@"label": @"A", @"value": @"a"}],
        @(DALA_FIELD_SPANS): @[@{@"text": @"span"}],
        @(DALA_FIELD_LEADING_ACTIONS): @[@{@"id": @"lead"}],
        @(DALA_FIELD_TRAILING_ACTIONS): @[@{@"id": @"trail"}],
        @(DALA_FIELD_COLOR): @"#112233",
        @(DALA_FIELD_BACKGROUND): @"#445566",
        @(DALA_FIELD_WIDTH): @120.0,
        @(DALA_FIELD_HEIGHT): @44.0,
        @(DALA_FIELD_PADDING): @8.0,
        @(DALA_FIELD_THICKNESS): @1.5,
        @(DALA_FIELD_FIXED_SIZE): @12.0,
        @(DALA_FIELD_FLEX_GROW): @1.0,
        @(DALA_FIELD_FLEX_DIRECTION): @1,
        @(DALA_FIELD_JUSTIFY_CONTENT): @3,
        @(DALA_FIELD_ALIGN_ITEMS): @2,
    };
    NSDictionary *baseDict = nodeDict(100, DALA_KIND_DROPDOWN_SELECT, baseProps,
                                      @[eventBinding(DALA_EVENT_SELECT, 7)], @[]);

    DalaNode *a = decodeNode(baseDict);
    DalaNode *b = decodeNode(baseDict);
    requireCondition([a isEqual:b], @"independently decoded identical nodes are equal");
    requireCondition(a.hash == b.hash, @"equal nodes have equal hashes");
    requireCondition(a.stableId == 100 && [a.nodeId isEqualToString:@"100"],
                     @"stable protocol id retained");
    requireCondition([a.selectedValue isEqualToString:@"a"], @"selected value decoded");
    requireCondition(a.disabled == NO && a.underline == YES && a.showIndicator == YES,
                     @"boolean props decoded");
    requireCondition(a.selectedPage == 2, @"index prop decoded");
    requireCondition(a.fixedWidth == 120.0 && a.fixedHeight == 44.0 &&
                     a.padding == 8.0 && a.thickness == 1.5 &&
                     a.fixedSize == 12.0, @"numeric props decoded");
    requireCondition(a.justifyContent == 3 && a.alignItems == 2,
                     @"layout enum props decoded");

    // Non-legacy / extended prop changes must be detected.
    NSMutableDictionary *props = [baseProps mutableCopy];
    props[@(DALA_FIELD_OPTIONS)] = @[@{@"label": @"B", @"value": @"b"}];
    DalaNode *optionsChanged = decodeNode(nodeDict(100, DALA_KIND_DROPDOWN_SELECT, props,
                                                   @[eventBinding(DALA_EVENT_SELECT, 7)], @[]));
    requireCondition(![a isEqual:optionsChanged], @"options change detected");

    props = [baseProps mutableCopy];
    props[@(DALA_FIELD_VALUE)] = [DalaScalar scalarWithString:@"b"];
    DalaNode *valueChanged = decodeNode(nodeDict(100, DALA_KIND_DROPDOWN_SELECT, props,
                                                 @[eventBinding(DALA_EVENT_SELECT, 7)], @[]));
    requireCondition(![a isEqual:valueChanged], @"selected value change detected");

    props = [baseProps mutableCopy];
    props[@(DALA_FIELD_DISABLED)] = @YES;
    DalaNode *disabledChanged = decodeNode(nodeDict(100, DALA_KIND_DROPDOWN_SELECT, props,
                                                    @[eventBinding(DALA_EVENT_SELECT, 7)], @[]));
    requireCondition(![a isEqual:disabledChanged], @"disabled change detected");

    props = [baseProps mutableCopy];
    props[@(DALA_FIELD_PLACEHOLDER)] = @"Search";
    DalaNode *placeholderChanged = decodeNode(nodeDict(100, DALA_KIND_DROPDOWN_SELECT, props,
                                                       @[eventBinding(DALA_EVENT_SELECT, 7)], @[]));
    requireCondition(![a isEqual:placeholderChanged], @"placeholder change detected");

    props = [baseProps mutableCopy];
    props[@(DALA_FIELD_TEXT)] = @"Changed";
    DalaNode *textChanged = decodeNode(nodeDict(100, DALA_KIND_DROPDOWN_SELECT, props,
                                                @[eventBinding(DALA_EVENT_SELECT, 7)], @[]));
    requireCondition(![a isEqual:textChanged], @"title/label text change detected");

    props = [baseProps mutableCopy];
    props[@(DALA_FIELD_LEADING_ACTIONS)] = @[@{@"id": @"other"}];
    DalaNode *actionsChanged = decodeNode(nodeDict(100, DALA_KIND_DROPDOWN_SELECT, props,
                                                   @[eventBinding(DALA_EVENT_SELECT, 7)], @[]));
    requireCondition(![a isEqual:actionsChanged], @"swipe action change detected");

    // Remaining component props decoded via the JSON dictionary path.
    DalaNode *json = [DalaNode fromDictionary:@{
        @"type": @"slider",
        @"props": @{
            @"min_value": @5.0,
            @"max_value": @50.0,
            @"value": @12.5,
            @"title": @"Volume",
            @"placeholder": @"hint",
            @"checked": @YES,
            @"tabs": @[@{@"id": @"home", @"label": @"Home"}],
            @"active_tab": @"home",
            @"autoplay": @YES,
            @"loop": @YES,
            @"controls": @NO,
            @"facing": @"front",
            @"allow": @"https://example.com",
            @"show_url": @YES,
            @"border_color": @"#abcdef",
            @"border_width": @2.0,
            @"corner_radius": @6.0,
            @"gap": @4.0,
            @"font_family": @"Menlo",
            @"font_weight": @"bold",
            @"text_align": @"center",
            @"italic": @YES,
            @"line_height": @1.2,
            @"letter_spacing": @0.5,
            @"icon_name": @"star",
            @"accessibility_id": @"volume-slider",
        },
    }];
    requireCondition(json != nil, @"decode JSON node");
    requireCondition(json.minValue == 5.0 && json.maxValue == 50.0,
                     @"slider bounds decoded");
    requireCondition([json resolvedNumericValue] == 12.5, @"JSON numeric value resolved");
    requireCondition(json.checked == YES, @"JSON checked decoded");
    requireCondition(json.placeholder != nil && [json.placeholder isEqualToString:@"hint"],
                     @"JSON placeholder decoded");
    requireCondition(json.videoAutoplay == YES && json.videoLoop == YES &&
                     json.videoControls == NO, @"video props decoded");
    requireCondition((json.cameraFacing != nil) && [json.cameraFacing isEqualToString:@"front"],
                     @"camera facing decoded");
    requireCondition(json.borderWidth == 2.0 && json.cornerRadius == 6.0 && json.gap == 4.0,
                     @"style props decoded");
    requireCondition((json.fontFamily != nil) && [json.fontFamily isEqualToString:@"Menlo"],
                     @"font family decoded");
    requireCondition((json.fontWeight != nil) && [json.fontWeight isEqualToString:@"bold"],
                     @"font weight decoded");
    requireCondition((json.textAlign != nil) && [json.textAlign isEqualToString:@"center"],
                     @"text align decoded");
    requireCondition(json.italic == YES && json.lineHeight == 1.2 && json.letterSpacing == 0.5,
                     @"typography props decoded");
    requireCondition((json.accessibilityId != nil) &&
                     [json.accessibilityId isEqualToString:@"volume-slider"],
                     @"accessibility id decoded");

    DalaNode *jsonCopy = [DalaNode fromDictionary:@{
        @"type": @"slider",
        @"props": @{
            @"min_value": @5.0,
            @"max_value": @50.0,
            @"value": @12.5,
            @"title": @"Volume",
        },
    }];
    jsonCopy.nodeId = json.nodeId;
    requireCondition(![json isEqual:jsonCopy], @"other JSON props differ");
    jsonCopy.minValue = json.minValue;
    jsonCopy.maxValue = json.maxValue;
    jsonCopy.value = json.value;
    jsonCopy.placeholder = json.placeholder;
    jsonCopy.checked = json.checked;
    jsonCopy.tabDefs = json.tabDefs;
    jsonCopy.activeTab = json.activeTab;
    jsonCopy.videoAutoplay = json.videoAutoplay;
    jsonCopy.videoLoop = json.videoLoop;
    jsonCopy.videoControls = json.videoControls;
    jsonCopy.cameraFacing = json.cameraFacing;
    jsonCopy.webViewAllow = json.webViewAllow;
    jsonCopy.webViewShowUrl = json.webViewShowUrl;
    jsonCopy.borderColor = json.borderColor;
    jsonCopy.borderWidth = json.borderWidth;
    jsonCopy.cornerRadius = json.cornerRadius;
    jsonCopy.gap = json.gap;
    jsonCopy.fontFamily = json.fontFamily;
    jsonCopy.fontWeight = json.fontWeight;
    jsonCopy.textAlign = json.textAlign;
    jsonCopy.italic = json.italic;
    jsonCopy.lineHeight = json.lineHeight;
    jsonCopy.letterSpacing = json.letterSpacing;
    jsonCopy.accessibilityId = json.accessibilityId;
    jsonCopy.text = json.text;
    jsonCopy.textColor = json.textColor;
    jsonCopy.backgroundColor = json.backgroundColor;
    jsonCopy.selectedValue = json.selectedValue;
    requireCondition(![json isEqual:jsonCopy],
                    @"non-legacy prop fields participate in equality");

    // Hash equality is required for equal nodes even with nested children.
    DalaNode *jsonEqual = [DalaNode fromDictionary:@{
        @"type": @"slider",
        @"props": @{
            @"min_value": @5.0,
            @"max_value": @50.0,
            @"value": @12.5,
            @"title": @"Volume",
        },
    }];
    jsonEqual.nodeId = json.nodeId;
    DalaNode *jsonOnlyTitle = [DalaNode fromDictionary:@{
        @"type": @"slider",
        @"props": @{@"title": @"Volume"},
    }];
    jsonOnlyTitle.nodeId = json.nodeId;
    jsonOnlyTitle.minValue = jsonEqual.minValue;
    jsonOnlyTitle.maxValue = jsonEqual.maxValue;
    jsonOnlyTitle.value = jsonEqual.value;
    jsonOnlyTitle.text = jsonEqual.text;
    jsonOnlyTitle.textSize = jsonEqual.textSize;
    jsonOnlyTitle.textColor = jsonEqual.textColor;
    jsonOnlyTitle.backgroundColor = jsonEqual.backgroundColor;
    jsonOnlyTitle.padding = jsonEqual.padding;
    jsonOnlyTitle.paddingTop = jsonEqual.paddingTop;
    jsonOnlyTitle.paddingRight = jsonEqual.paddingRight;
    jsonOnlyTitle.paddingBottom = jsonEqual.paddingBottom;
    jsonOnlyTitle.paddingLeft = jsonEqual.paddingLeft;
    jsonOnlyTitle.fontWeight = jsonEqual.fontWeight;
    jsonOnlyTitle.textAlign = jsonEqual.textAlign;
    jsonOnlyTitle.axis = jsonEqual.axis;
    jsonOnlyTitle.showIndicator = jsonEqual.showIndicator;
    jsonOnlyTitle.cameraFacing = jsonEqual.cameraFacing;
    jsonOnlyTitle.keyboardTypeStr = jsonEqual.keyboardTypeStr;
    jsonOnlyTitle.returnKeyStr = jsonEqual.returnKeyStr;
    jsonOnlyTitle.contentModeStr = jsonEqual.contentModeStr;
    jsonOnlyTitle.nodeId = jsonEqual.nodeId;
    requireCondition(jsonEqual.hash == jsonOnlyTitle.hash,
                    @"equal JSON nodes produce equal hashes");
}

static void testChildIdentityAndOrder(void) {
    DalaNode *childA = decodeNode(nodeDict(2, DALA_KIND_TEXT,
                                           @{@(DALA_FIELD_TEXT): @"A"}, nil, nil));
    DalaNode *childB = decodeNode(nodeDict(3, DALA_KIND_TEXT,
                                           @{@(DALA_FIELD_TEXT): @"B"}, nil, nil));
    DalaNode *childC = decodeNode(nodeDict(4, DALA_KIND_TEXT,
                                           @{@(DALA_FIELD_TEXT): @"C"}, nil, nil));
    NSDictionary *rootDict = nodeDict(1, DALA_KIND_COLUMN, @{}, nil,
                                      @[nodeDict(2, DALA_KIND_TEXT,
                                                 @{@(DALA_FIELD_TEXT): @"A"}, nil, nil),
                                        nodeDict(3, DALA_KIND_TEXT,
                                                 @{@(DALA_FIELD_TEXT): @"B"}, nil, nil)]);

    DalaNode *root1 = decodeNode(rootDict);
    DalaNode *root2 = decodeNode(rootDict);
    requireCondition([root1 isEqual:root2], @"identical child trees are equal");

    // Same child count, reordered children.
    DalaNode *reordered = decodeNode(rootDict);
    [reordered.children exchangeObjectAtIndex:0 withObjectAtIndex:1];
    requireCondition(![root1 isEqual:reordered],
                     @"same-count child reorder detected");

    // Same child count, replaced child.
    DalaNode *replaced = decodeNode(rootDict);
    replaced.children[1] = childC;
    requireCondition(![root1 isEqual:replaced],
                     @"same-count child replacement detected");

    // Same child IDs/order, but a child's non-legacy prop changed (recursive equality).
    DalaNode *recursiveChange = decodeNode(rootDict);
    ((DalaNode *)recursiveChange.children[0]).text = @"A2";
    requireCondition(![root1 isEqual:recursiveChange],
                     @"recursive child prop change detected");

    // Ordered children comparison must include multiplicity.
    DalaNode *duplicated = decodeNode(rootDict);
    duplicated.children[1] = duplicated.children[0];
    requireCondition(![root1 isEqual:duplicated],
                     @"child identity change detected");

    (void)childA;
    (void)childB;
}

static void testEventSignaturesAndCallbacks(void) {
    NSDictionary *base = nodeDict(20, DALA_KIND_BUTTON,
                                  @{@(DALA_FIELD_TEXT): @"Tap"},
                                  @[eventBinding(DALA_EVENT_TAP, 10)], @[]);
    DalaNode *a = decodeNode(base);
    DalaNode *b = decodeNode(base);
    requireCondition([a isEqual:b], @"identical event bindings are equal");

    DalaNode *changedReg = decodeNode(nodeDict(20, DALA_KIND_BUTTON,
                                               @{@(DALA_FIELD_TEXT): @"Tap"},
                                               @[eventBinding(DALA_EVENT_TAP, 11)], @[]));
    requireCondition(![a isEqual:changedReg],
                     @"changed event registration id detected");

    DalaNode *changedKind = decodeNode(nodeDict(20, DALA_KIND_BUTTON,
                                                @{@(DALA_FIELD_TEXT): @"Tap"},
                                                @[eventBinding(DALA_EVENT_LONG_PRESS, 10)], @[]));
    requireCondition(![a isEqual:changedKind],
                     @"changed event kind detected");

    DalaNode *changeBindings = decodeNode(nodeDict(20, DALA_KIND_BUTTON,
                                                   @{@(DALA_FIELD_TEXT): @"Tap"},
                                                   @[eventBinding(DALA_EVENT_TAP, 10),
                                                     eventBinding(DALA_EVENT_CHANGE, 12)], @[]));
    requireCondition(![a isEqual:changeBindings],
                     @"additional event binding detected");

    resetEvents();
    a.onTap();
    requireCondition(g_eventCount == 1 && g_lastRegId == 10 &&
                     g_lastKind == DALA_EVENT_TAP,
                     @"original tap callback routes to original registration");
    resetEvents();
    changedReg.onTap();
    requireCondition(g_eventCount == 1 && g_lastRegId == 11 &&
                     g_lastKind == DALA_EVENT_TAP,
                     @"changed binding routes to new registration");
    resetEvents();
    changedKind.onLongPress();
    requireCondition(g_eventCount == 1 && g_lastRegId == 10 &&
                     g_lastKind == DALA_EVENT_LONG_PRESS,
                     @"changed event kind uses new callback");

    DalaNode *valueNode = decodeNode(nodeDict(21, DALA_KIND_SLIDER, @{},
                                              @[eventBinding(DALA_EVENT_CHANGE, 50)], @[]));
    resetEvents();
    valueNode.onChangeFloat(3.25);
    requireCondition(g_eventCount == 1 && g_lastRegId == 50 &&
                     g_lastKind == DALA_EVENT_CHANGE && g_lastDouble == 3.25,
                     @"change binding emits typed numeric event once");
}

static void testControlConfigurationHelpers(void) {
    DalaNode *slider = [[DalaNode alloc] init];
    slider.nodeType = DalaNodeTypeSlider;
    slider.minValue = 10.0;
    slider.maxValue = 20.0;
    slider.value = NAN;
    requireCondition([slider resolvedSliderValue] == 10.0,
                     @"slider falls back to min when unset");

    slider.value = 15.0;
    requireCondition([slider resolvedSliderValue] == 15.0,
                     @"slider uses numeric value");

    slider.value = 99.0;
    requireCondition([slider resolvedSliderValue] == 20.0,
                     @"slider clamps to max");

    slider.value = -1.0;
    requireCondition([slider resolvedSliderValue] == 10.0,
                     @"slider clamps to min");

    slider.value = NAN;
    slider.valueScalar = [DalaScalar scalarWithInt64:12];
    requireCondition([slider resolvedSliderValue] == 12.0,
                     @"slider resolves typed int64 scalar");
    slider.valueScalar = [DalaScalar scalarWithFloat64:18.5];
    requireCondition([slider resolvedSliderValue] == 18.5,
                     @"slider resolves typed float64 scalar");
    slider.valueScalar = [DalaScalar scalarWithString:@"14.25"];
    requireCondition([slider resolvedSliderValue] == 14.25,
                     @"slider resolves numeric string scalar");

    DalaNode *dropdown = [[DalaNode alloc] init];
    dropdown.nodeType = DalaNodeTypeDropdownSelect;
    dropdown.selectedValue = nil;
    requireCondition([[dropdown resolvedSelectedValue] isEqualToString:@""],
                     @"dropdown selected value defaults to empty string");
    dropdown.selectedValue = @"b";
    requireCondition([[dropdown resolvedSelectedValue] isEqualToString:@"b"],
                     @"dropdown selected value returns explicit value");

    NSArray *normalized = [DalaNode normalizedDropdownOptions:@[
        @{@"label": @"Alpha", @"value": @"a"},
        @{@"value": @"b"},
        @"junk",
        @{@"label": @"Number", @"value": @3},
    ]];
    requireCondition(normalized.count == 3, @"dropdown normalization keeps dict options");
    requireCondition([normalized[0][@"label"] isEqualToString:@"Alpha"] &&
                     [normalized[0][@"value"] isEqualToString:@"a"],
                     @"dropdown keeps label/value");
    requireCondition([normalized[1][@"label"] isEqualToString:@"b"] &&
                     [normalized[1][@"value"] isEqualToString:@"b"],
                     @"dropdown defaults label to value");
    requireCondition([normalized[2][@"label"] isEqualToString:@"Number"] &&
                     [normalized[2][@"value"] isEqualToString:@"3"],
                     @"dropdown stringifies non-string values");

    // Event selection helpers are represented by typed callback wiring in DalaNode.
    resetEvents();
    DalaNode *button = decodeNode(nodeDict(90, DALA_KIND_BUTTON, @{@(DALA_FIELD_TEXT): @"Go"},
                                           @[eventBinding(DALA_EVENT_TAP, 77)], @[]));
    button.onTap();
    requireCondition(g_eventCount == 1 && g_lastRegId == 77 && g_lastKind == DALA_EVENT_TAP,
                     @"tap callback selects void tap event");

    resetEvents();
    DalaNode *field = decodeNode(nodeDict(91, DALA_KIND_TEXT_FIELD, @{},
                                          @[eventBinding(DALA_EVENT_CHANGE, 78),
                                            eventBinding(DALA_EVENT_SUBMIT, 79)], @[]));
    field.onChangeStr(@"hello");
    requireCondition(g_eventCount == 1 && g_lastRegId == 78 && g_lastKind == DALA_EVENT_CHANGE &&
                     [g_lastString isEqualToString:@"hello"],
                     @"text change selects string event");
    field.onSubmit();
    requireCondition(g_eventCount == 2 && g_lastRegId == 79 && g_lastKind == DALA_EVENT_SUBMIT,
                     @"submit selects submit event");
}

static void testUnknownKindFallback(void) {
    DalaNode *unknown = decodeNode(nodeDict(30, 250, @{}, nil, @[
        nodeDict(31, DALA_KIND_TEXT, @{@(DALA_FIELD_TEXT): @"Child"}, nil, nil),
    ]));
    requireCondition(unknown.nodeType == DalaNodeTypeUnknown,
                     @"unknown protocol kind maps to DalaNodeTypeUnknown");
    requireCondition(unknown.children.count == 1,
                     @"unknown kind preserves children for safe fallback");

    DalaNode *unknownString = [DalaNode fromDictionary:@{
        @"type": @"future_catalog_component",
        @"props": @{},
    }];
    requireCondition(unknownString != nil && unknownString.nodeType == DalaNodeTypeUnknown,
                     @"unknown string kind maps to DalaNodeTypeUnknown");

    DalaNode *known = decodeNode(nodeDict(32, DALA_KIND_COLUMN, @{}, nil, nil));
    requireCondition(known.nodeType == DalaNodeTypeColumn,
                     @"known node kind mapping unchanged");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        (void)argc;
        (void)argv;
        testTypedValueDecoding();
        testAuthoritativeEqualityAndProps();
        testChildIdentityAndOrder();
        testEventSignaturesAndCallbacks();
        testControlConfigurationHelpers();
        testUnknownKindFallback();
        printf("objc node harness: typed decoding, equality, children, events, unknown fallback passed\n");
        return 0;
    }
}
