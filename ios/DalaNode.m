// DalaNode.m — Dala UI tree node implementation.

#import "DalaNode.h"
#import <math.h>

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
        _children      = [NSMutableArray array];
        _nodeId        = [[NSUUID UUID] UUIDString];  // Unique ID for SwiftUI ForEach
    }
    return self;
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
return typeNum ? (DalaNodeType)typeNum.integerValue : DalaNodeTypeColumn;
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

/// Create a DalaNode tree from binary protocol v3 data.
+ (nullable instancetype)fromBinary:(const UInt8 *)bytes length:(NSUInteger)length {
    if (length < 16) return nil;

    // Validate magic header
    if (bytes[0] != 0xDA || bytes[1] != 0xA1) return nil;

    NSUInteger i = 2;
    uint16_t version = (uint16_t)(bytes[i] | (bytes[i+1] << 8));
    i += 2;
    if (version != 3) return nil;

    // Skip flags (u16) and node_count (u64)
    i += 2 + 8;

    return [self decodeTreeNodeV3:bytes length:length index:&i];
}

+ (nullable instancetype)decodeTreeNodeV3:(const UInt8 *)bytes length:(NSUInteger)length index:(NSUInteger *)i {
    if (*i + 17 > length) return nil;

    DalaNode *node = [[DalaNode alloc] init];

    // Node ID (u64)
    // Skip ID for now - just advance
    *i += 8;

    // Node type (u8)
    uint8_t typeByte = bytes[*i];
    *i += 1;
    node.nodeType = [self nodeTypeFromByte:typeByte];

    // Props
    if (*i >= length) return nil;
    uint8_t fieldCount = bytes[*i];
    *i += 1;
    for (uint8_t f = 0; f < fieldCount && *i < length; f++) {
        uint8_t tag = bytes[*i];
        *i += 1;
        [self decodeField:tag bytes:bytes length:length index:i toNode:node];
    }

    // Children
    if (*i + 4 > length) return nil;
    uint32_t childCount = (uint32_t)(bytes[*i] | (bytes[*i+1] << 8) | (bytes[*i+2] << 16) | (bytes[*i+3] << 24));
    *i += 4;

    // Skip child IDs (u64 each)
    if (*i + childCount * 8 > length) return nil;
    *i += childCount * 8;

    // Decode child nodes recursively
    for (uint32_t c = 0; c < childCount; c++) {
        DalaNode *child = [self decodeTreeNodeV3:bytes length:length index:i];
        if (child) {
            [node.children addObject:child];
        }
    }

    return node;
}

+ (DalaNodeType)nodeTypeFromByte:(uint8_t)byte {
    // Must match Dala.Ui.Renderer.Encoder @component_kind_order indices.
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
        case 22: return DalaNodeTypeLazyList;     // list_item fallback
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
        default: return DalaNodeTypeColumn;
    }
}

+ (void)decodeField:(uint8_t)tag bytes:(const UInt8 *)bytes length:(NSUInteger)length index:(NSUInteger *)i toNode:(DalaNode *)node {
    switch (tag) {
        case 1: { // text
            if (*i + 2 > length) return;
            uint16_t len = (uint16_t)(bytes[*i] | (bytes[*i+1] << 8));
            *i += 2;
            if (*i + len > length) return;
            node.text = [[NSString alloc] initWithBytes:bytes + *i length:len encoding:NSUTF8StringEncoding];
            *i += len;
            break;
        }
        case 2: { // title
            if (*i + 2 > length) return;
            uint16_t len = (uint16_t)(bytes[*i] | (bytes[*i+1] << 8));
            *i += 2;
            if (*i + len > length) return;
            node.text = [[NSString alloc] initWithBytes:bytes + *i length:len encoding:NSUTF8StringEncoding];
            *i += len;
            break;
        }
        case 3: { // color
            if (*i + 2 > length) return;
            uint16_t len = (uint16_t)(bytes[*i] | (bytes[*i+1] << 8));
            *i += 2;
            if (*i + len > length) return;
            NSString *hex = [[NSString alloc] initWithBytes:bytes + *i length:len encoding:NSUTF8StringEncoding];
            node.textColor = [self colorFromHex:hex];
            *i += len;
            break;
        }
        case 4: { // background
            if (*i + 2 > length) return;
            uint16_t len = (uint16_t)(bytes[*i] | (bytes[*i+1] << 8));
            *i += 2;
            if (*i + len > length) return;
            NSString *hex = [[NSString alloc] initWithBytes:bytes + *i length:len encoding:NSUTF8StringEncoding];
            node.backgroundColor = [self colorFromHex:hex];
            *i += len;
            break;
        }
        case 5: { // on_tap handle
            if (*i + 8 > length) return;
            uint64_t handle = 0;
            memcpy(&handle, bytes + *i, 8);
            *i += 8;
            int h = (int)handle;
            node.onTap = ^{ extern void dala_send_tap(int handle); dala_send_tap(h); };
            break;
        }
        case 6: { // width
            if (*i + 4 > length) return;
            float val;
            memcpy(&val, bytes + *i, 4);
            node.fixedWidth = val;
            *i += 4;
            break;
        }
        case 7: { // height
            if (*i + 4 > length) return;
            float val;
            memcpy(&val, bytes + *i, 4);
            node.fixedHeight = val;
            *i += 4;
            break;
        }
        case 8: { // padding
            if (*i + 4 > length) return;
            float val;
            memcpy(&val, bytes + *i, 4);
            node.padding = val;
            *i += 4;
            break;
        }
        case 9: { // flex_grow
            if (*i + 4 > length) return;
            // skip — not used on native side yet
            *i += 4;
            break;
        }
        case 10: { // flex_direction
            if (*i + 1 > length) return;
            // skip — node type already determines direction
            *i += 1;
            break;
        }
        case 11: { // justify_content
            if (*i + 1 > length) return;
            node.justifyContent = bytes[*i];
            *i += 1;
            break;
        }
        case 12: { // align_items
            if (*i + 1 > length) return;
            node.alignItems = bytes[*i];
            *i += 1;
            break;
        }
        case 13: { // thickness
            if (*i + 4 > length) return;
            float val;
            memcpy(&val, bytes + *i, 4);
            node.thickness = val;
            *i += 4;
            break;
        }
        case 14: { // fixed_size
            if (*i + 4 > length) return;
            float val;
            memcpy(&val, bytes + *i, 4);
            node.fixedSize = val;
            *i += 4;
            break;
        }
        case 15: { // on_change handle
            if (*i + 8 > length) return;
            uint64_t handle = 0; memcpy(&handle, bytes + *i, 8); *i += 8;
            int h = (int)handle;
            node.onChangeStr = ^(NSString *v) {
                extern void dala_send_change_str(int handle, const char *value);
                dala_send_change_str(h, v.UTF8String ?: "");
            };
            node.onChangeFloat = ^(double v) {
                extern void dala_send_change_float(int handle, double value);
                dala_send_change_float(h, v);
            };
            break;
        }
        case 16: { // on_action handle (string action id)
            if (*i + 8 > length) return;
            uint64_t handle = 0; memcpy(&handle, bytes + *i, 8); *i += 8;
            int h = (int)handle;
            node.onChangeStr = ^(NSString *v) {
                extern void dala_send_change_str(int handle, const char *value);
                dala_send_change_str(h, v.UTF8String ?: "");
            };
            break;
        }
        case 17: { // on_dismiss handle
            if (*i + 8 > length) return;
            uint64_t handle = 0; memcpy(&handle, bytes + *i, 8); *i += 8;
            int h = (int)handle;
            node.onTap = ^{ extern void dala_send_tap(int handle); dala_send_tap(h); };
            break;
        }
        case 18: { // label
            if (*i + 2 > length) return;
            uint16_t len = (uint16_t)(bytes[*i] | (bytes[*i+1] << 8)); *i += 2;
            if (*i + len > length) return;
            node.text = [[NSString alloc] initWithBytes:bytes + *i length:len encoding:NSUTF8StringEncoding];
            *i += len; break;
        }
        case 19: { // url
            if (*i + 2 > length) return;
            uint16_t len = (uint16_t)(bytes[*i] | (bytes[*i+1] << 8)); *i += 2;
            if (*i + len > length) return;
            node.webViewUrl = [[NSString alloc] initWithBytes:bytes + *i length:len encoding:NSUTF8StringEncoding];
            *i += len; break;
        }
        case 20: { // placeholder
            if (*i + 2 > length) return;
            uint16_t len = (uint16_t)(bytes[*i] | (bytes[*i+1] << 8)); *i += 2;
            if (*i + len > length) return;
            node.placeholder = [[NSString alloc] initWithBytes:bytes + *i length:len encoding:NSUTF8StringEncoding];
            *i += len; break;
        }
        case 21: { // disabled
            if (*i + 1 > length) return;
            node.disabled = bytes[*i] != 0; *i += 1; break;
        }
        case 22: { // underline
            if (*i + 1 > length) return;
            node.underline = bytes[*i] != 0; *i += 1; break;
        }
        case 23: { // show_indicator
            if (*i + 1 > length) return;
            node.showIndicator = bytes[*i] != 0; *i += 1; break;
        }
        case 24: { // index / selected_page
            if (*i + 4 > length) return;
            int32_t val = 0; memcpy(&val, bytes + *i, 4);
            node.selectedPage = (int)val; *i += 4; break;
        }
        case 25: { // value / selected_value
            if (*i + 2 > length) return;
            uint16_t len = (uint16_t)(bytes[*i] | (bytes[*i+1] << 8)); *i += 2;
            if (*i + len > length) return;
            node.selectedValue = [[NSString alloc] initWithBytes:bytes + *i length:len encoding:NSUTF8StringEncoding];
            *i += len; break;
        }
        case 26: { // options (json)
            if (*i + 2 > length) return;
            uint16_t len = (uint16_t)(bytes[*i] | (bytes[*i+1] << 8)); *i += 2;
            if (*i + len > length) return;
            NSString *json = [[NSString alloc] initWithBytes:bytes + *i length:len encoding:NSUTF8StringEncoding];
            *i += len;
            NSData *d = [json dataUsingEncoding:NSUTF8StringEncoding];
            id obj = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            if ([obj isKindOfClass:[NSArray class]]) node.dropdownOptions = obj;
            break;
        }
        case 27: { // spans (json)
            if (*i + 2 > length) return;
            uint16_t len = (uint16_t)(bytes[*i] | (bytes[*i+1] << 8)); *i += 2;
            if (*i + len > length) return;
            NSString *json = [[NSString alloc] initWithBytes:bytes + *i length:len encoding:NSUTF8StringEncoding];
            *i += len;
            NSData *d = [json dataUsingEncoding:NSUTF8StringEncoding];
            id obj = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            if ([obj isKindOfClass:[NSArray class]]) node.richTextSpans = obj;
            break;
        }
        case 28: { // leading_actions (json)
            if (*i + 2 > length) return;
            uint16_t len = (uint16_t)(bytes[*i] | (bytes[*i+1] << 8)); *i += 2;
            if (*i + len > length) return;
            NSString *json = [[NSString alloc] initWithBytes:bytes + *i length:len encoding:NSUTF8StringEncoding];
            *i += len;
            NSData *d = [json dataUsingEncoding:NSUTF8StringEncoding];
            id obj = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            if ([obj isKindOfClass:[NSArray class]]) node.leadingActions = obj;
            break;
        }
        case 29: { // trailing_actions (json)
            if (*i + 2 > length) return;
            uint16_t len = (uint16_t)(bytes[*i] | (bytes[*i+1] << 8)); *i += 2;
            if (*i + len > length) return;
            NSString *json = [[NSString alloc] initWithBytes:bytes + *i length:len encoding:NSUTF8StringEncoding];
            *i += len;
            NSData *d = [json dataUsingEncoding:NSUTF8StringEncoding];
            id obj = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            if ([obj isKindOfClass:[NSArray class]]) node.trailingActions = obj;
            break;
        }
        default:
            break;
    }
}

+ (UIColor *)colorFromHex:(NSString *)hex {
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
    return [UIColor colorWithRed:((rgb>>16)&0xFF)/255.0 green:((rgb>>8)&0xFF)/255.0 blue:(rgb&0xFF)/255.0 alpha:1.0];
}

@end
