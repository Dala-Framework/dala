// DalaNode.m — Dala UI tree node implementation.

#import "DalaNode.h"
#import "DalaBinaryProtocol.h"
#import "DalaProtocol.h"
#import "DalaUIBridge.h"
#import <math.h>

#if !DALA_NODE_UIKIT
// Foundation-only color stand-in so node decoding/equality can run in host tests.
@interface DalaHostColor : NSObject
@property (nonatomic, readonly) CGFloat red;
@property (nonatomic, readonly) CGFloat green;
@property (nonatomic, readonly) CGFloat blue;
@property (nonatomic, readonly) CGFloat alpha;
- (instancetype)initWithRed:(CGFloat)red
                      green:(CGFloat)green
                       blue:(CGFloat)blue
                      alpha:(CGFloat)alpha;
@end

@implementation DalaHostColor
- (instancetype)initWithRed:(CGFloat)red
                      green:(CGFloat)green
                       blue:(CGFloat)blue
                      alpha:(CGFloat)alpha {
    if ((self = [super init])) {
        _red = red;
        _green = green;
        _blue = blue;
        _alpha = alpha;
    }
    return self;
}

- (BOOL)isEqual:(id)object {
    if (self == object) return YES;
    if (![object isKindOfClass:[DalaHostColor class]]) return NO;
    DalaHostColor *other = (DalaHostColor *)object;
    return self.red == other.red && self.green == other.green &&
        self.blue == other.blue && self.alpha == other.alpha;
}

- (NSUInteger)hash {
    return [@(self.red) hash] ^ ([@(self.green) hash] << 1) ^
        ([@(self.blue) hash] << 2) ^ ([@(self.alpha) hash] << 3);
}
@end
#endif

static inline BOOL DalaNodeFloatEqual(CGFloat a, CGFloat b) {
    if (isnan(a) && isnan(b)) return YES;
    return a == b;
}

static inline BOOL DalaNodeObjectEqual(id _Nullable a, id _Nullable b) {
    return a == b || [a isEqual:b];
}

static inline BOOL DalaNodeCallbackPresenceEqual(id _Nullable a, id _Nullable b) {
    return (a != nil) == (b != nil);
}

static BOOL DalaNodeParseFiniteDouble(NSString *string, double *outValue) {
    if (string.length == 0) return NO;
    NSScanner *scanner = [NSScanner scannerWithString:string];
    double value = 0.0;
    if (![scanner scanDouble:&value] || !scanner.isAtEnd || !isfinite(value)) {
        return NO;
    }
    if (outValue) *outValue = value;
    return YES;
}

@implementation DalaNode

- (instancetype)init {
    if ((self = [super init])) {
        _textSize      = 14.0;
        _padding       = 0.0;
        _paddingTop    = -1.0;
        _paddingRight  = -1.0;
        _paddingBottom = -1.0;
        _paddingLeft   = -1.0;
        _fontWeight    = @"regular";
        _textAlign     = @"left";
        _italic        = NO;
        _lineHeight    = 0.0;
        _letterSpacing = 0.0;
        _thickness     = 1.0;
        _fixedSize     = 0.0;
        _value         = NAN;   // NaN = indeterminate (progress) or not-yet-set (slider)
        _minValue      = 0.0;
        _maxValue      = 1.0;
        _checked       = NO;
        _axis            = @"vertical";
        _showIndicator   = YES;
        _keyboardTypeStr = @"default";
        _returnKeyStr    = @"done";
        _underline       = YES;
        _contentModeStr  = @"fit";
        _selectedPage    = 0;
        _fixedWidth      = 0.0;
        _fixedHeight     = 0.0;
        _fillWidth       = NO;
        _cornerRadius    = 0.0;
        _gap             = 0.0;
        _disabled        = NO;
        _videoAutoplay = NO;
        _videoLoop     = NO;
        _videoControls = YES;
        _eventSignature = @[];
        _children      = [NSMutableArray array];
        _nodeId        = [[NSUUID UUID] UUIDString];  // Unique ID for SwiftUI ForEach
    }
    return self;
}

- (double)resolvedNumericValue {
    if (self.valueScalar) {
        switch (self.valueScalar.kind) {
            case DalaScalarKindInt64:
                return (double)[self.valueScalar asInt64WithDefault:0];
            case DalaScalarKindFloat64:
                return [self.valueScalar asDoubleWithDefault:NAN];
            case DalaScalarKindString: {
                double parsed = NAN;
                if (DalaNodeParseFiniteDouble(self.valueScalar.asString, &parsed)) {
                    return parsed;
                }
                if (DalaNodeParseFiniteDouble(self.selectedValue, &parsed)) {
                    return parsed;
                }
                return NAN;
            }
            case DalaScalarKindBool:
                return NAN;
        }
    }
    if (!isnan(self.value) && isfinite(self.value)) {
        return (double)self.value;
    }
    double parsed = NAN;
    if (DalaNodeParseFiniteDouble(self.selectedValue, &parsed)) {
        return parsed;
    }
    return NAN;
}

- (double)resolvedSliderValue {
    double resolved = self.resolvedNumericValue;
    if (isnan(resolved) || !isfinite(resolved)) {
        resolved = self.minValue;
    }
    if (resolved < self.minValue) resolved = self.minValue;
    if (resolved > self.maxValue) resolved = self.maxValue;
    return resolved;
}

- (NSString *)resolvedSelectedValue {
    return self.selectedValue ?: @"";
}

+ (NSArray<NSDictionary<NSString *, NSString *> *> *)normalizedDropdownOptions:(nullable NSArray *)options {
    if (![options isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *normalized = [NSMutableArray array];
    for (id item in options) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *dict = (NSDictionary *)item;
        id rawValue = dict[@"value"];
        id rawLabel = dict[@"label"];
        NSString *value = [rawValue isKindOfClass:[NSString class]] ? rawValue
            : ([rawValue respondsToSelector:@selector(stringValue)] ? [rawValue stringValue] : @"");
        NSString *label = [rawLabel isKindOfClass:[NSString class]] ? rawLabel : value;
        if (label.length == 0) label = value;
        [normalized addObject:@{@"label": label, @"value": value}];
    }
    return normalized;
}


- (BOOL)isEqualToNode:(id)object {
    if (self == object) return YES;
    if (![object isKindOfClass:[DalaNode class]]) return NO;
    DalaNode *rhs = (DalaNode *)object;

    if (self.nodeType != rhs.nodeType) return NO;
    if (self.stableId != rhs.stableId) return NO;
    if (self.layoutHash != rhs.layoutHash) return NO;
    if (!DalaNodeObjectEqual(self.nodeId, rhs.nodeId)) return NO;
    if (!DalaNodeObjectEqual(self.eventSignature, rhs.eventSignature)) return NO;

    // Layout, color, and text styling.
    if (!DalaNodeObjectEqual(self.backgroundColor, rhs.backgroundColor)) return NO;
    if (!DalaNodeFloatEqual(self.padding, rhs.padding)) return NO;
    if (!DalaNodeFloatEqual(self.paddingTop, rhs.paddingTop)) return NO;
    if (!DalaNodeFloatEqual(self.paddingRight, rhs.paddingRight)) return NO;
    if (!DalaNodeFloatEqual(self.paddingBottom, rhs.paddingBottom)) return NO;
    if (!DalaNodeFloatEqual(self.paddingLeft, rhs.paddingLeft)) return NO;
    if (!DalaNodeObjectEqual(self.text, rhs.text)) return NO;
    if (!DalaNodeFloatEqual(self.textSize, rhs.textSize)) return NO;
    if (!DalaNodeObjectEqual(self.textColor, rhs.textColor)) return NO;
    if (self.fillWidth != rhs.fillWidth) return NO;
    if (!DalaNodeFloatEqual(self.cornerRadius, rhs.cornerRadius)) return NO;
    if (!DalaNodeFloatEqual(self.gap, rhs.gap)) return NO;
    if (self.disabled != rhs.disabled) return NO;
    if (self.justifyContent != rhs.justifyContent) return NO;
    if (self.alignItems != rhs.alignItems) return NO;
    if (!DalaNodeObjectEqual(self.borderColor, rhs.borderColor)) return NO;
    if (!DalaNodeFloatEqual(self.borderWidth, rhs.borderWidth)) return NO;
    if (!DalaNodeObjectEqual(self.fontFamily, rhs.fontFamily)) return NO;
    if (!DalaNodeObjectEqual(self.fontWeight, rhs.fontWeight)) return NO;
    if (!DalaNodeObjectEqual(self.textAlign, rhs.textAlign)) return NO;
    if (self.italic != rhs.italic) return NO;
    if (!DalaNodeFloatEqual(self.lineHeight, rhs.lineHeight)) return NO;
    if (!DalaNodeFloatEqual(self.letterSpacing, rhs.letterSpacing)) return NO;

    // Component-specific scalar and collection props.
    if (self.checked != rhs.checked) return NO;
    if (!DalaNodeFloatEqual(self.minValue, rhs.minValue)) return NO;
    if (!DalaNodeFloatEqual(self.maxValue, rhs.maxValue)) return NO;
    if (!DalaNodeFloatEqual(self.thickness, rhs.thickness)) return NO;
    if (!DalaNodeObjectEqual(self.axis, rhs.axis)) return NO;
    if (self.showIndicator != rhs.showIndicator) return NO;
    if (!DalaNodeFloatEqual(self.fixedSize, rhs.fixedSize)) return NO;
    if (!DalaNodeFloatEqual(self.value, rhs.value)) return NO;
    if (!DalaNodeObjectEqual(self.color, rhs.color)) return NO;
    if (!DalaNodeObjectEqual(self.src, rhs.src)) return NO;
    if (!DalaNodeObjectEqual(self.contentModeStr, rhs.contentModeStr)) return NO;
    if (!DalaNodeFloatEqual(self.fixedWidth, rhs.fixedWidth)) return NO;
    if (!DalaNodeFloatEqual(self.fixedHeight, rhs.fixedHeight)) return NO;
    if (!DalaNodeObjectEqual(self.placeholderColor, rhs.placeholderColor)) return NO;
    if (!DalaNodeObjectEqual(self.placeholder, rhs.placeholder)) return NO;
    if (!DalaNodeObjectEqual(self.keyboardTypeStr, rhs.keyboardTypeStr)) return NO;
    if (!DalaNodeObjectEqual(self.returnKeyStr, rhs.returnKeyStr)) return NO;
    if (!DalaNodeObjectEqual(self.tabDefs, rhs.tabDefs)) return NO;
    if (!DalaNodeObjectEqual(self.activeTab, rhs.activeTab)) return NO;
    if (self.videoAutoplay != rhs.videoAutoplay) return NO;
    if (self.videoLoop != rhs.videoLoop) return NO;
    if (self.videoControls != rhs.videoControls) return NO;
    if (!DalaNodeObjectEqual(self.cameraFacing, rhs.cameraFacing)) return NO;
    if (!DalaNodeObjectEqual(self.webViewUrl, rhs.webViewUrl)) return NO;
    if (!DalaNodeObjectEqual(self.webViewAllow, rhs.webViewAllow)) return NO;
    if (self.webViewShowUrl != rhs.webViewShowUrl) return NO;
    if (!DalaNodeObjectEqual(self.webViewTitle, rhs.webViewTitle)) return NO;
    if (!DalaNodeObjectEqual(self.dropdownOptions, rhs.dropdownOptions)) return NO;
    if (!DalaNodeObjectEqual(self.selectedValue, rhs.selectedValue)) return NO;
    if (!DalaNodeObjectEqual(self.valueScalar, rhs.valueScalar)) return NO;
    if (self.underline != rhs.underline) return NO;
    if (self.selectedPage != rhs.selectedPage) return NO;
    if (!DalaNodeObjectEqual(self.richTextSpans, rhs.richTextSpans)) return NO;
    if (!DalaNodeObjectEqual(self.leadingActions, rhs.leadingActions)) return NO;
    if (!DalaNodeObjectEqual(self.trailingActions, rhs.trailingActions)) return NO;
    if (!DalaNodeObjectEqual(self.nativeViewModule, rhs.nativeViewModule)) return NO;
    if (!DalaNodeObjectEqual(self.nativeViewId, rhs.nativeViewId)) return NO;
    if (self.nativeViewHandle != rhs.nativeViewHandle) return NO;
    if (!DalaNodeObjectEqual(self.nativeViewProps, rhs.nativeViewProps)) return NO;
    if (!DalaNodeObjectEqual(self.accessibilityId, rhs.accessibilityId)) return NO;
    if (!DalaNodeObjectEqual(self.iconName, rhs.iconName)) return NO;
    if (!DalaNodeFloatEqual(self.scrolledPastThreshold, rhs.scrolledPastThreshold)) return NO;
    if (!DalaNodeObjectEqual(self.parallaxConfig, rhs.parallaxConfig)) return NO;
    if (!DalaNodeObjectEqual(self.fadeOnScrollConfig, rhs.fadeOnScrollConfig)) return NO;
    if (!DalaNodeObjectEqual(self.stickyWhenScrolledPastConfig,
                            rhs.stickyWhenScrolledPastConfig)) return NO;

    // Event callback presence; registration identity is covered by eventSignature.
    if (!DalaNodeCallbackPresenceEqual(self.onTap, rhs.onTap)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onChangeStr, rhs.onChangeStr)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onChangeBool, rhs.onChangeBool)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onChangeFloat, rhs.onChangeFloat)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onSelect, rhs.onSelect)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onLongPress, rhs.onLongPress)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onDoubleTap, rhs.onDoubleTap)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onSwipe, rhs.onSwipe)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onSwipeLeft, rhs.onSwipeLeft)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onSwipeRight, rhs.onSwipeRight)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onSwipeUp, rhs.onSwipeUp)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onSwipeDown, rhs.onSwipeDown)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onScroll, rhs.onScroll)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onDrag, rhs.onDrag)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onPinch, rhs.onPinch)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onRotate, rhs.onRotate)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onPointerMove, rhs.onPointerMove)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onScrollBegan, rhs.onScrollBegan)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onScrollEnded, rhs.onScrollEnded)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onScrollSettled, rhs.onScrollSettled)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onTopReached, rhs.onTopReached)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onScrolledPast, rhs.onScrolledPast)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onEndReached, rhs.onEndReached)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onFocus, rhs.onFocus)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onBlur, rhs.onBlur)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onSubmit, rhs.onSubmit)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onCompose, rhs.onCompose)) return NO;
    if (!DalaNodeCallbackPresenceEqual(self.onTabSelect, rhs.onTabSelect)) return NO;

    if (self.children.count != rhs.children.count) return NO;
    for (NSUInteger i = 0; i < self.children.count; i++) {
        if (![self.children[i] isEqualToNode:rhs.children[i]]) return NO;
    }
    return YES;
}

- (BOOL)isEqual:(id)object {
    return [self isEqualToNode:object];
}

- (NSUInteger)hash {
    NSUInteger hash = (NSUInteger)self.nodeType;
    hash = hash * 31 + (NSUInteger)(self.stableId ^ (self.stableId >> 32));
    hash = hash * 31 + self.nodeId.hash;
    hash = hash * 31 + (self.text ?: @"").hash;
    hash = hash * 31 + self.children.count;
    return hash;
}

+ (nullable instancetype)fromDictionary:(nonnull NSDictionary*)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;

    DalaNode *node = [[DalaNode alloc] init];

    // Generate unique ID (can be overridden by props if needed for debugging)
    node.nodeId = [[NSUUID UUID] UUIDString];

    // Node type
    NSString *typeStr = dict[@"type"];
    if ([typeStr isKindOfClass:[NSString class]]) {
        node.nodeType = [self nodeTypeFromString:typeStr];
    }

    // Props dictionary
    NSDictionary *props = dict[@"props"];
    if ([props isKindOfClass:[NSDictionary class]]) {
        [self applyProps:props toNode:node];
    }

    // Children
    NSArray *children = dict[@"children"];
    if ([children isKindOfClass:[NSArray class]]) {
        for (id childDict in children) {
            if ([childDict isKindOfClass:[NSDictionary class]]) {
                DalaNode *child = [DalaNode fromDictionary:childDict];
                if (child) {
                    [node.children addObject:child];
                }
            }
        }
    }

    return node;
}

+ (DalaNodeType)nodeTypeFromString:(NSString *)str {
    static NSDictionary *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            @"column":        @(DalaNodeTypeColumn),
            @"row":           @(DalaNodeTypeRow),
            @"label":         @(DalaNodeTypeLabel),
            @"text":          @(DalaNodeTypeLabel),
            @"button":        @(DalaNodeTypeButton),
            @"scroll":        @(DalaNodeTypeScroll),
            @"box":           @(DalaNodeTypeBox),
            @"divider":       @(DalaNodeTypeDivider),
            @"spacer":        @(DalaNodeTypeSpacer),
            @"progress":      @(DalaNodeTypeProgress),
            @"progress_bar":  @(DalaNodeTypeProgress),
            @"text_field":    @(DalaNodeTypeTextField),
            @"toggle":        @(DalaNodeTypeToggle),
            @"switch":        @(DalaNodeTypeToggle),
            @"slider":        @(DalaNodeTypeSlider),
            @"image":         @(DalaNodeTypeImage),
            @"lazy_list":     @(DalaNodeTypeLazyList),
            @"list":          @(DalaNodeTypeLazyList),
            @"tab_bar":       @(DalaNodeTypeTabBar),
            @"video":         @(DalaNodeTypeVideo),
            @"camera_preview": @(DalaNodeTypeCameraPreview),
            @"web_view":      @(DalaNodeTypeWebView),
            @"webview":       @(DalaNodeTypeWebView),
            @"native_view":   @(DalaNodeTypeNativeView),
            @"icon":          @(DalaNodeTypeIcon),
            @"modal":         @(DalaNodeTypeModal),
            @"pressable":     @(DalaNodeTypePressable),
            @"safe_area":     @(DalaNodeTypeSafeArea),
            @"card":          @(DalaNodeTypeCard),
            @"badge":         @(DalaNodeTypeBadge),
            @"chip":          @(DalaNodeTypeChip),
            @"snackbar":      @(DalaNodeTypeSnackbar),
            @"fab":           @(DalaNodeTypeFab),
            @"icon_button":   @(DalaNodeTypeIconButton),
            @"segmented_button": @(DalaNodeTypeSegmentedButton),
            @"app_bar":       @(DalaNodeTypeAppBar),
            @"nav_bar":       @(DalaNodeTypeNavBar),
            @"nav_drawer":    @(DalaNodeTypeNavDrawer),
            @"nav_rail":      @(DalaNodeTypeNavRail),
            @"menu":          @(DalaNodeTypeMenu),
            @"date_picker":   @(DalaNodeTypeDatePicker),
            @"time_picker":   @(DalaNodeTypeTimePicker),
            @"search_bar":    @(DalaNodeTypeSearchBar),
            @"carousel":      @(DalaNodeTypeCarousel),
            @"bottom_sheet":  @(DalaNodeTypeBottomSheet),
            @"tooltip":       @(DalaNodeTypeTooltip),
            @"checkbox":      @(DalaNodeTypeCheckbox),
            @"radio":         @(DalaNodeTypeRadio),
            @"activity_indicator": @(DalaNodeTypeActivityIndicator),
            @"refresh_control": @(DalaNodeTypeRefreshControl),
            @"status_bar":    @(DalaNodeTypeStatusBar),
            @"dropdown_select": @(DalaNodeTypeDropdownSelect),
            @"link":          @(DalaNodeTypeLink),
            @"pager":         @(DalaNodeTypePager),
            @"rich_text":     @(DalaNodeTypeRichText),
            @"swipe_actions": @(DalaNodeTypeSwipeActions),
        };
    });
    NSNumber *typeNum = map[str];
    return typeNum ? (DalaNodeType)typeNum.integerValue : DalaNodeTypeUnknown;
}

+ (void)applyProps:(NSDictionary *)props toNode:(DalaNode *)node {
    // Text
    id text = props[@"text"];
    if ([text isKindOfClass:[NSString class]]) node.text = text;

    // Colors (hex strings like "#FF0000")
    id bgColor = props[@"background_color"];
    if ([bgColor isKindOfClass:[NSString class]]) node.backgroundColor = [self colorFromHex:bgColor];

    // Also accept "background" as an alias for background_color
    id bgAlias = props[@"background"];
    if ([bgAlias isKindOfClass:[NSString class]] && !bgColor) node.backgroundColor = [self colorFromHex:bgAlias];

    id textColor = props[@"text_color"];
    if ([textColor isKindOfClass:[NSString class]]) node.textColor = [self colorFromHex:textColor];

    // Padding
    id padding = props[@"padding"];
    if ([padding isKindOfClass:[NSNumber class]]) node.padding = [padding doubleValue];

    id paddingTop = props[@"padding_top"];
    if ([paddingTop isKindOfClass:[NSNumber class]]) node.paddingTop = [paddingTop doubleValue];

    id paddingRight = props[@"padding_right"];
    if ([paddingRight isKindOfClass:[NSNumber class]]) node.paddingRight = [paddingRight doubleValue];

    id paddingBottom = props[@"padding_bottom"];
    if ([paddingBottom isKindOfClass:[NSNumber class]]) node.paddingBottom = [paddingBottom doubleValue];

    id paddingLeft = props[@"padding_left"];
    if ([paddingLeft isKindOfClass:[NSNumber class]]) node.paddingLeft = [paddingLeft doubleValue];

    // Text size
    id textSize = props[@"text_size"];
    if ([textSize isKindOfClass:[NSNumber class]]) node.textSize = [textSize doubleValue];

    // Font weight
    id fontWeight = props[@"font_weight"];
    if ([fontWeight isKindOfClass:[NSString class]]) node.fontWeight = fontWeight;

    // Font family
    id fontFamily = props[@"font_family"];
    if ([fontFamily isKindOfClass:[NSString class]]) node.fontFamily = fontFamily;

    // Text align
    id textAlign = props[@"text_align"];
    if ([textAlign isKindOfClass:[NSString class]]) node.textAlign = textAlign;

    // Italic
    id italic = props[@"italic"];
    if ([italic isKindOfClass:[NSNumber class]]) node.italic = [italic boolValue];

    // Line height
    id lineHeight = props[@"line_height"];
    if ([lineHeight isKindOfClass:[NSNumber class]]) node.lineHeight = [lineHeight doubleValue];

    // Letter spacing
    id letterSpacing = props[@"letter_spacing"];
    if ([letterSpacing isKindOfClass:[NSNumber class]]) node.letterSpacing = [letterSpacing doubleValue];

    // Corner radius
    id cornerRadius = props[@"corner_radius"];
    if ([cornerRadius isKindOfClass:[NSNumber class]]) node.cornerRadius = [cornerRadius doubleValue];

    // Fill width
    id fillWidth = props[@"fill_width"];
    if ([fillWidth isKindOfClass:[NSNumber class]]) node.fillWidth = [fillWidth boolValue];

    // Gap (spacing between children in column/row)
    id gap = props[@"gap"];
    if ([gap isKindOfClass:[NSNumber class]]) node.gap = [gap doubleValue];

    // Disabled
    id disabled = props[@"disabled"];
    if ([disabled isKindOfClass:[NSNumber class]]) node.disabled = [disabled boolValue];

    // Border
    id borderColor = props[@"border_color"];
    if ([borderColor isKindOfClass:[NSString class]]) node.borderColor = [self colorFromHex:borderColor];

    id borderWidth = props[@"border_width"];
    if ([borderWidth isKindOfClass:[NSNumber class]]) node.borderWidth = [borderWidth doubleValue];

    // Accessibility ID
    id accessibilityId = props[@"accessibility_id"];
    if ([accessibilityId isKindOfClass:[NSString class]]) node.accessibilityId = accessibilityId;

    // Flex layout (column/row)
    id justifyContent = props[@"justify_content"];
    if ([justifyContent isKindOfClass:[NSNumber class]]) node.justifyContent = [justifyContent unsignedCharValue];

    id alignItems = props[@"align_items"];
    if ([alignItems isKindOfClass:[NSNumber class]]) node.alignItems = [alignItems unsignedCharValue];

    // ── Component-specific props ─────────────────────────────────────────

    // Divider
    id thickness = props[@"thickness"];
    if ([thickness isKindOfClass:[NSNumber class]]) node.thickness = [thickness doubleValue];

    id color = props[@"color"];
    if ([color isKindOfClass:[NSString class]]) node.color = [self colorFromHex:color];

    // Spacer
    id fixedSize = props[@"fixed_size"];
    if ([fixedSize isKindOfClass:[NSNumber class]]) node.fixedSize = [fixedSize doubleValue];

    // Scroll axis
    id axis = props[@"axis"];
    if ([axis isKindOfClass:[NSString class]]) node.axis = axis;

    id horizontal = props[@"horizontal"];
    if ([horizontal isKindOfClass:[NSNumber class]] && [horizontal boolValue]) node.axis = @"horizontal";

    id showIndicator = props[@"show_indicator"];
    if ([showIndicator isKindOfClass:[NSNumber class]]) node.showIndicator = [showIndicator boolValue];

    // Progress / Slider value
    id value = props[@"value"];
    if ([value isKindOfClass:[NSNumber class]]) node.value = [value doubleValue];
    if ([value isKindOfClass:[NSString class]]) node.selectedValue = value;

    id progress = props[@"progress"];
    if ([progress isKindOfClass:[NSNumber class]]) node.value = [progress doubleValue];

    // Dropdown / Pager / Rich text / Swipe actions
    id selectedValue = props[@"selected_value"];
    if ([selectedValue isKindOfClass:[NSString class]]) node.selectedValue = selectedValue;

    id options = props[@"options"];
    if ([options isKindOfClass:[NSArray class]]) node.dropdownOptions = options;

    id selectedPage = props[@"selected_page"];
    if ([selectedPage isKindOfClass:[NSNumber class]]) node.selectedPage = [selectedPage intValue];
    id index = props[@"index"];
    if ([index isKindOfClass:[NSNumber class]]) node.selectedPage = [index intValue];

    id spans = props[@"spans"];
    if ([spans isKindOfClass:[NSArray class]]) node.richTextSpans = spans;

    id leadingActions = props[@"leading_actions"];
    if ([leadingActions isKindOfClass:[NSArray class]]) node.leadingActions = leadingActions;

    id trailingActions = props[@"trailing_actions"];
    if ([trailingActions isKindOfClass:[NSArray class]]) node.trailingActions = trailingActions;

    id minValue = props[@"min_value"];
    if ([minValue isKindOfClass:[NSNumber class]]) node.minValue = [minValue doubleValue];

    id maxValue = props[@"max_value"];
    if ([maxValue isKindOfClass:[NSNumber class]]) node.maxValue = [maxValue doubleValue];

    // Toggle / Switch
    id checked = props[@"checked"];
    if ([checked isKindOfClass:[NSNumber class]]) node.checked = [checked boolValue];

    // Text field
    id placeholder = props[@"placeholder"];
    if ([placeholder isKindOfClass:[NSString class]]) node.placeholder = placeholder;

    id keyboardType = props[@"keyboard_type"];
    if ([keyboardType isKindOfClass:[NSString class]]) node.keyboardTypeStr = keyboardType;

    id returnKey = props[@"return_key"];
    if ([returnKey isKindOfClass:[NSString class]]) node.returnKeyStr = returnKey;

    // Image
    id src = props[@"src"];
    if ([src isKindOfClass:[NSString class]]) node.src = src;

    id contentMode = props[@"resize_mode"];
    if ([contentMode isKindOfClass:[NSString class]]) {
        if ([contentMode isEqualToString:@"fill"]) {
            node.contentModeStr = @"fill";
        } else if ([contentMode isEqualToString:@"stretch"]) {
            node.contentModeStr = @"stretch";
        } else {
            node.contentModeStr = @"fit";
        }
    }

    id fixedWidth = props[@"width"];
    if ([fixedWidth isKindOfClass:[NSNumber class]]) node.fixedWidth = [fixedWidth doubleValue];

    id fixedHeight = props[@"height"];
    if ([fixedHeight isKindOfClass:[NSNumber class]]) node.fixedHeight = [fixedHeight doubleValue];

    id placeholderColor = props[@"placeholder_color"];
    if ([placeholderColor isKindOfClass:[NSString class]]) node.placeholderColor = [self colorFromHex:placeholderColor];

    // Icon
    id iconName = props[@"name"];
    if ([iconName isKindOfClass:[NSString class]]) node.iconName = iconName;

    // Tab bar
    id tabDefs = props[@"tabs"];
    if ([tabDefs isKindOfClass:[NSArray class]]) node.tabDefs = tabDefs;

    id activeTab = props[@"active_tab"];
    if ([activeTab isKindOfClass:[NSString class]]) node.activeTab = activeTab;

    // Video
    id autoplay = props[@"autoplay"];
    if ([autoplay isKindOfClass:[NSNumber class]]) node.videoAutoplay = [autoplay boolValue];

    id loop = props[@"loop"];
    if ([loop isKindOfClass:[NSNumber class]]) node.videoLoop = [loop boolValue];

    id controls = props[@"controls"];
    if ([controls isKindOfClass:[NSNumber class]]) node.videoControls = [controls boolValue];

    // Camera preview
    id facing = props[@"facing"];
    if ([facing isKindOfClass:[NSString class]]) node.cameraFacing = facing;

    // WebView / Link
    id webViewUrl = props[@"url"];
    if ([webViewUrl isKindOfClass:[NSString class]]) node.webViewUrl = webViewUrl;

    id underline = props[@"underline"];
    if ([underline isKindOfClass:[NSNumber class]]) node.underline = [underline boolValue];

    id label = props[@"label"];
    if ([label isKindOfClass:[NSString class]] && node.text == nil) node.text = label;

    id webViewAllow = props[@"allow"];
    if ([webViewAllow isKindOfClass:[NSString class]]) node.webViewAllow = webViewAllow;

    id webViewShowUrl = props[@"show_url"];
    if ([webViewShowUrl isKindOfClass:[NSNumber class]]) node.webViewShowUrl = [webViewShowUrl boolValue];

    id webViewTitle = props[@"title"];
    if ([webViewTitle isKindOfClass:[NSString class]]) node.webViewTitle = webViewTitle;

    // Native view
    id nativeViewModule = props[@"module"];
    if ([nativeViewModule isKindOfClass:[NSString class]]) node.nativeViewModule = nativeViewModule;

    id nativeViewId = props[@"id"];
    if ([nativeViewId isKindOfClass:[NSString class]]) node.nativeViewId = nativeViewId;

    id nativeViewHandle = props[@"component_handle"];
    if ([nativeViewHandle isKindOfClass:[NSNumber class]]) node.nativeViewHandle = [nativeViewHandle intValue];

    node.nativeViewProps = props;
}

/// Create a DalaNode tree from binary protocol v5 data.
+ (nullable instancetype)fromBinary:(const UInt8 *)bytes length:(NSUInteger)length {
    NSData *data = [NSData dataWithBytes:bytes length:length];
    return [self decodeBinaryData:data];
}

+ (nullable instancetype)decodeBinaryData:(NSData *)data {
    NSError *error = nil;
    NSDictionary *tree = [DalaBinaryProtocol decodeFullTree:data error:&error];
    if (!tree) {
        NSLog(@"[Dala] Failed to decode binary tree: %@", error.localizedDescription);
        return nil;
    }
    if (tree.count == 0) {
        DalaNode *empty = [[DalaNode alloc] init];
        empty.nodeType = DalaNodeTypeColumn;
        empty.protocolTree = tree;
        return empty;
    }
    DalaNode *root = [self nodeFromProtocolNode:tree];
    root.protocolTree = tree;
    return root;
}

+ (nullable instancetype)applyPatchesData:(NSData *)data toRoot:(DalaNode *)root {
    if (!root.protocolTree) {
        NSLog(@"[Dala] Cannot apply patches: no retained protocol tree");
        return nil;
    }
    NSError *error = nil;
    NSDictionary *updatedTree = [DalaBinaryProtocol applyPatches:data
                                                           toTree:root.protocolTree
                                                            error:&error];
    if (!updatedTree) {
        NSLog(@"[Dala] Failed to apply binary patches: %@", error.localizedDescription);
        return nil;
    }
    DalaNode *newRoot = [self nodeFromProtocolNode:updatedTree];
    newRoot.protocolTree = updatedTree;
    return newRoot;
}

+ (nullable instancetype)nodeFromProtocolNode:(NSDictionary *)dict {
    DalaNode *node = [[DalaNode alloc] init];
    node.stableId = [dict[@"id"] unsignedLongLongValue];
    node.layoutHash = [dict[@"layout_hash"] unsignedLongLongValue];
    node.nodeId = [NSString stringWithFormat:@"%llu", node.stableId];
    node.nodeType = [self nodeTypeFromByte:[dict[@"kind"] unsignedCharValue]];
    [self applyProtocolProps:dict[@"props"] toNode:node];
    [self applyProtocolEvents:dict[@"events"] toNode:node];

    for (NSDictionary *childDict in dict[@"children"]) {
        DalaNode *child = [self nodeFromProtocolNode:childDict];
        if (child) [node.children addObject:child];
    }
    return node;
}

+ (nullable instancetype)decodeProtocolTreeDictionary:(NSDictionary *)dict {
    return [self nodeFromProtocolNode:dict];
}

static void dala_send_json_event(uint64_t regId, uint8_t kind, NSDictionary *payload) {
    NSError *jsonError = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:&jsonError];
    if (!data) {
        dala_ui_event_json(regId, kind, "{}");
        return;
    }
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    dala_ui_event_json(regId, kind, json.UTF8String ?: "{}");
}

+ (void)applyProtocolEvents:(NSArray *)events toNode:(DalaNode *)node {
    if (![events isKindOfClass:[NSArray class]]) {
        node.eventSignature = @[];
        return;
    }

    NSMutableArray<NSDictionary<NSString *, NSNumber *> *> *signature = [NSMutableArray array];
    for (NSDictionary *binding in events) {
        if (![binding isKindOfClass:[NSDictionary class]]) continue;
        uint8_t kind = [binding[@"kind"] unsignedCharValue];
        uint64_t regId = [binding[@"reg_id"] unsignedLongLongValue];
        [signature addObject:@{
            @"kind": @(kind),
            @"reg_id": @(regId),
        }];

        switch (kind) {
            case DALA_EVENT_TAP:
                node.onTap = ^{ dala_ui_event_void(regId, DALA_EVENT_TAP); };
                break;
            case DALA_EVENT_CHANGE:
                node.onChangeStr = ^(NSString *v) {
                    dala_ui_event_string(regId, DALA_EVENT_CHANGE, v.UTF8String ?: "");
                };
                node.onChangeFloat = ^(double v) {
                    dala_ui_event_double(regId, DALA_EVENT_CHANGE, v);
                };
                node.onChangeBool = ^(BOOL v) {
                    dala_ui_event_bool(regId, DALA_EVENT_CHANGE, v ? 1 : 0);
                };
                break;
            case DALA_EVENT_FOCUS:
                node.onFocus = ^{ dala_ui_event_void(regId, DALA_EVENT_FOCUS); };
                break;
            case DALA_EVENT_BLUR:
                node.onBlur = ^{ dala_ui_event_void(regId, DALA_EVENT_BLUR); };
                break;
            case DALA_EVENT_SUBMIT:
                node.onSubmit = ^{ dala_ui_event_void(regId, DALA_EVENT_SUBMIT); };
                break;
            case DALA_EVENT_SELECT:
                node.onSelect = ^{ dala_ui_event_void(regId, DALA_EVENT_SELECT); };
                node.onChangeStr = ^(NSString *v) {
                    dala_ui_event_string(regId, DALA_EVENT_SELECT, v.UTF8String ?: "");
                };
                node.onTabSelect = ^(NSString *v) {
                    dala_ui_event_string(regId, DALA_EVENT_SELECT, v.UTF8String ?: "");
                };
                break;
            case DALA_EVENT_COMPOSE:
                node.onCompose = ^(NSString *text, NSString *phase) {
                    dala_send_json_event(regId, DALA_EVENT_COMPOSE, @{
                        @"text": text ?: @"",
                        @"phase": phase ?: @"updating",
                    });
                };
                break;
            case DALA_EVENT_LONG_PRESS:
                node.onLongPress = ^{ dala_ui_event_void(regId, DALA_EVENT_LONG_PRESS); };
                break;
            case DALA_EVENT_DOUBLE_TAP:
                node.onDoubleTap = ^{ dala_ui_event_void(regId, DALA_EVENT_DOUBLE_TAP); };
                break;
            case DALA_EVENT_SWIPE:
                node.onSwipe = ^(NSString *direction) {
                    dala_send_json_event(regId, DALA_EVENT_SWIPE, @{
                        @"direction": direction ?: @"",
                    });
                };
                break;
            case DALA_EVENT_SWIPE_LEFT:
                node.onSwipeLeft = ^{ dala_ui_event_void(regId, DALA_EVENT_SWIPE_LEFT); };
                break;
            case DALA_EVENT_SWIPE_RIGHT:
                node.onSwipeRight = ^{ dala_ui_event_void(regId, DALA_EVENT_SWIPE_RIGHT); };
                break;
            case DALA_EVENT_SWIPE_UP:
                node.onSwipeUp = ^{ dala_ui_event_void(regId, DALA_EVENT_SWIPE_UP); };
                break;
            case DALA_EVENT_SWIPE_DOWN:
                node.onSwipeDown = ^{ dala_ui_event_void(regId, DALA_EVENT_SWIPE_DOWN); };
                break;
            case DALA_EVENT_SCROLL:
                node.onScroll = ^(CGFloat dx, CGFloat dy, CGFloat x, CGFloat y,
                                  CGFloat vx, CGFloat vy, NSString *phase) {
                    dala_send_json_event(regId, DALA_EVENT_SCROLL, @{
                        @"x": @(x), @"y": @(y), @"dx": @(dx), @"dy": @(dy),
                        @"velocity_x": @(vx), @"velocity_y": @(vy),
                        @"phase": phase ?: @"dragging",
                    });
                };
                break;
            case DALA_EVENT_DRAG:
                node.onDrag = ^(CGFloat dx, CGFloat dy, CGFloat x, CGFloat y, NSString *phase) {
                    dala_send_json_event(regId, DALA_EVENT_DRAG, @{
                        @"x": @(x), @"y": @(y), @"dx": @(dx), @"dy": @(dy),
                        @"phase": phase ?: @"dragging",
                    });
                };
                break;
            case DALA_EVENT_PINCH:
                node.onPinch = ^(CGFloat scale, CGFloat velocity, NSString *phase) {
                    dala_send_json_event(regId, DALA_EVENT_PINCH, @{
                        @"scale": @(scale), @"velocity": @(velocity),
                        @"phase": phase ?: @"dragging",
                    });
                };
                break;
            case DALA_EVENT_ROTATE:
                node.onRotate = ^(CGFloat degrees, CGFloat velocity, NSString *phase) {
                    dala_send_json_event(regId, DALA_EVENT_ROTATE, @{
                        @"degrees": @(degrees), @"velocity": @(velocity),
                        @"phase": phase ?: @"dragging",
                    });
                };
                break;
            case DALA_EVENT_POINTER_MOVE:
                node.onPointerMove = ^(CGFloat x, CGFloat y) {
                    dala_send_json_event(regId, DALA_EVENT_POINTER_MOVE, @{
                        @"x": @(x), @"y": @(y),
                    });
                };
                break;
            case DALA_EVENT_SCROLL_BEGAN:
                node.onScrollBegan = ^{ dala_ui_event_void(regId, DALA_EVENT_SCROLL_BEGAN); };
                break;
            case DALA_EVENT_SCROLL_ENDED:
                node.onScrollEnded = ^{ dala_ui_event_void(regId, DALA_EVENT_SCROLL_ENDED); };
                break;
            case DALA_EVENT_SCROLL_SETTLED:
                node.onScrollSettled = ^{ dala_ui_event_void(regId, DALA_EVENT_SCROLL_SETTLED); };
                break;
            case DALA_EVENT_TOP_REACHED:
                node.onTopReached = ^{ dala_ui_event_void(regId, DALA_EVENT_TOP_REACHED); };
                break;
            case DALA_EVENT_SCROLLED_PAST:
                node.onScrolledPast = ^{ dala_ui_event_void(regId, DALA_EVENT_SCROLLED_PAST); };
                break;
            case DALA_EVENT_END_REACHED:
                node.onEndReached = ^{ dala_ui_event_void(regId, DALA_EVENT_END_REACHED); };
                break;
            case DALA_EVENT_ACTION:
            case DALA_EVENT_DISMISS:
                node.onTap = ^{ dala_ui_event_void(regId, kind); };
                break;
            default:
                break;
        }
    }

    node.eventSignature = [signature sortedArrayUsingComparator:
        ^NSComparisonResult(NSDictionary<NSString *, NSNumber *> *lhs,
                            NSDictionary<NSString *, NSNumber *> *rhs) {
            NSComparisonResult kindResult = [lhs[@"kind"] compare:rhs[@"kind"]];
            if (kindResult != NSOrderedSame) return kindResult;
            return [lhs[@"reg_id"] compare:rhs[@"reg_id"]];
        }];
}

+ (void)applyProtocolProps:(NSDictionary<NSNumber *, id> *)props toNode:(DalaNode *)node {
    for (NSNumber *tagNumber in props) {
        uint8_t tag = tagNumber.unsignedCharValue;
        id value = props[tagNumber];
        switch (tag) {
            case DALA_FIELD_TEXT:
            case DALA_FIELD_TITLE:
            case DALA_FIELD_LABEL:
                if ([value isKindOfClass:[NSString class]]) node.text = value;
                break;
            case DALA_FIELD_COLOR:
                if ([value isKindOfClass:[NSString class]]) node.textColor = [self colorFromHex:value];
                break;
            case DALA_FIELD_BACKGROUND:
                if ([value isKindOfClass:[NSString class]]) node.backgroundColor = [self colorFromHex:value];
                break;
            case DALA_FIELD_WIDTH:
                if ([value isKindOfClass:[NSNumber class]]) node.fixedWidth = [value doubleValue];
                break;
            case DALA_FIELD_HEIGHT:
                if ([value isKindOfClass:[NSNumber class]]) node.fixedHeight = [value doubleValue];
                break;
            case DALA_FIELD_PADDING:
                if ([value isKindOfClass:[NSNumber class]]) node.padding = [value doubleValue];
                break;
            case DALA_FIELD_JUSTIFY_CONTENT:
                if ([value isKindOfClass:[NSNumber class]]) node.justifyContent = [value unsignedCharValue];
                break;
            case DALA_FIELD_ALIGN_ITEMS:
                if ([value isKindOfClass:[NSNumber class]]) node.alignItems = [value unsignedCharValue];
                break;
            case DALA_FIELD_THICKNESS:
                if ([value isKindOfClass:[NSNumber class]]) node.thickness = [value doubleValue];
                break;
            case DALA_FIELD_FIXED_SIZE:
                if ([value isKindOfClass:[NSNumber class]]) node.fixedSize = [value doubleValue];
                break;
            case DALA_FIELD_URL:
                if ([value isKindOfClass:[NSString class]]) node.webViewUrl = value;
                break;
            case DALA_FIELD_PLACEHOLDER:
                if ([value isKindOfClass:[NSString class]]) node.placeholder = value;
                break;
            case DALA_FIELD_DISABLED:
                if ([value isKindOfClass:[NSNumber class]]) node.disabled = [value boolValue];
                break;
            case DALA_FIELD_UNDERLINE:
                if ([value isKindOfClass:[NSNumber class]]) node.underline = [value boolValue];
                break;
            case DALA_FIELD_SHOW_INDICATOR:
                if ([value isKindOfClass:[NSNumber class]]) node.showIndicator = [value boolValue];
                break;
            case DALA_FIELD_INDEX:
                if ([value isKindOfClass:[NSNumber class]]) node.selectedPage = [value intValue];
                break;
            case DALA_FIELD_VALUE:
                if ([value isKindOfClass:[DalaScalar class]]) {
                    DalaScalar *scalar = (DalaScalar *)value;
                    node.valueScalar = scalar;
                    switch (scalar.kind) {
                        case DalaScalarKindString: {
                            NSString *stringValue = [scalar asString];
                            node.selectedValue = stringValue;
                            double parsed = 0.0;
                            if (DalaNodeParseFiniteDouble(stringValue, &parsed)) {
                                node.value = parsed;
                            }
                            break;
                        }
                        case DalaScalarKindBool:
                            node.checked = [scalar asBoolWithDefault:NO];
                            break;
                        case DalaScalarKindInt64:
                            node.value = (double)[scalar asInt64WithDefault:0];
                            break;
                        case DalaScalarKindFloat64:
                            node.value = [scalar asDoubleWithDefault:NAN];
                            break;
                    }
                } else if ([value isKindOfClass:[NSString class]]) {
                    node.selectedValue = value;
                }
                break;
            case DALA_FIELD_OPTIONS:
                if ([value isKindOfClass:[NSArray class]]) node.dropdownOptions = value;
                break;
            case DALA_FIELD_SPANS:
                if ([value isKindOfClass:[NSArray class]]) node.richTextSpans = value;
                break;
            case DALA_FIELD_LEADING_ACTIONS:
                if ([value isKindOfClass:[NSArray class]]) node.leadingActions = value;
                break;
            case DALA_FIELD_TRAILING_ACTIONS:
                if ([value isKindOfClass:[NSArray class]]) node.trailingActions = value;
                break;
            default:
                // flex_grow and future unknown tags are not rendered by DalaNode yet.
                break;
        }
    }
}

+ (DalaNodeType)nodeTypeFromByte:(uint8_t)byte {
    // Must match the generated v4 protocol node kind IDs (DalaProtocol.h).
    switch (byte) {
        case 0:  return DalaNodeTypeActivityIndicator;
        case 1:  return DalaNodeTypeAppBar;
        case 2:  return DalaNodeTypeBox;          // avatar (no dedicated iOS node type yet)
        case 3:  return DalaNodeTypeBadge;
        case 4:  return DalaNodeTypeBottomSheet;
        case 5:  return DalaNodeTypeBox;
        case 6:  return DalaNodeTypeButton;
        case 7:  return DalaNodeTypeCameraPreview;
        case 8:  return DalaNodeTypeCard;
        case 9:  return DalaNodeTypeCarousel;
        case 10: return DalaNodeTypeCheckbox;
        case 11: return DalaNodeTypeChip;
        case 12: return DalaNodeTypeColumn;
        case 13: return DalaNodeTypeDatePicker;
        case 14: return DalaNodeTypeDivider;
        case 15: return DalaNodeTypeBox;          // empty_state (no dedicated iOS node type yet)
        case 16: return DalaNodeTypeFab;
        case 17: return DalaNodeTypeBox;          // grid (no dedicated iOS node type yet)
        case 18: return DalaNodeTypeIcon;
        case 19: return DalaNodeTypeIconButton;
        case 20: return DalaNodeTypeImage;
        case 21: return DalaNodeTypeLazyList;
        case 22: return DalaNodeTypeBox;          // list_item (tap-aware container)
        case 23: return DalaNodeTypeMenu;
        case 24: return DalaNodeTypeModal;
        case 25: return DalaNodeTypeNativeView;
        case 26: return DalaNodeTypeNavBar;
        case 27: return DalaNodeTypeNavDrawer;
        case 28: return DalaNodeTypeNavRail;
        case 29: return DalaNodeTypePressable;
        case 30: return DalaNodeTypeProgress;
        case 31: return DalaNodeTypeRadio;
        case 32: return DalaNodeTypeRefreshControl;
        case 33: return DalaNodeTypeRow;
        case 34: return DalaNodeTypeSafeArea;
        case 35: return DalaNodeTypeScroll;
        case 36: return DalaNodeTypeSearchBar;
        case 37: return DalaNodeTypeSegmentedButton;
        case 38: return DalaNodeTypeBox;          // skeleton (no dedicated iOS node type yet)
        case 39: return DalaNodeTypeSlider;
        case 40: return DalaNodeTypeSnackbar;
        case 41: return DalaNodeTypeSpacer;
        case 42: return DalaNodeTypeStatusBar;
        case 43: return DalaNodeTypeBox;          // stepper (no dedicated iOS node type yet)
        case 44: return DalaNodeTypeToggle;       // switch
        case 45: return DalaNodeTypeTabBar;
        case 46: return DalaNodeTypeLabel;        // text
        case 47: return DalaNodeTypeTextField;
        case 48: return DalaNodeTypeTimePicker;
        case 49: return DalaNodeTypeToggle;
        case 50: return DalaNodeTypeTooltip;
        case 51: return DalaNodeTypeVideo;
        case 52: return DalaNodeTypeWebView;
        case 53: return DalaNodeTypeDropdownSelect;
        case 54: return DalaNodeTypeLink;
        case 55: return DalaNodeTypePager;
        case 56: return DalaNodeTypeRichText;
        case 57: return DalaNodeTypeSwipeActions;
        default: return DalaNodeTypeUnknown;
    }
}

+ (DalaNodeColor *)colorFromHex:(NSString *)hex {
    if (![hex hasPrefix:@"#"]) return nil;
    NSString *clean = [hex substringFromIndex:1];

    // Validate hex string length (expect 6 characters: RRGGBB)
    if (clean.length != 6) {
        NSLog(@"[Dala] Invalid hex color: %@ (expected 6 chars, got %lu)", hex, (unsigned long)clean.length);
        return nil;
    }

    unsigned int rgb = 0;
    NSScanner *scanner = [NSScanner scannerWithString:clean];
    [scanner scanHexInt:&rgb];
    CGFloat red = ((rgb >> 16) & 0xFF) / 255.0;
    CGFloat green = ((rgb >> 8) & 0xFF) / 255.0;
    CGFloat blue = (rgb & 0xFF) / 255.0;
#if DALA_NODE_UIKIT
    return [UIColor colorWithRed:red green:green blue:blue alpha:1.0];
#else
    return [[DalaHostColor alloc] initWithRed:red green:green blue:blue alpha:1.0];
#endif
}

@end
