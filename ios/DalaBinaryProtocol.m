// DalaBinaryProtocol.m — pure Foundation v5 binary protocol implementation.

#import "DalaBinaryProtocol.h"
#import "DalaProtocol.h"
#import <math.h>

NSErrorDomain const DalaBinaryProtocolErrorDomain = @"DalaBinaryProtocolErrorDomain";
NSErrorUserInfoKey const DalaBinaryProtocolErrorKindKey = @"DalaBinaryProtocolErrorKind";

static NSError *DalaProtocolError(NSString * _Nullable kind, NSString *message) {
    NSMutableDictionary *userInfo =
        [NSMutableDictionary dictionaryWithObject:message forKey:NSLocalizedDescriptionKey];
    if (kind) userInfo[DalaBinaryProtocolErrorKindKey] = kind;
    return [NSError errorWithDomain:DalaBinaryProtocolErrorDomain
                               code:1
                           userInfo:userInfo];
}

static BOOL fail(NSError * _Nullable * _Nullable error, NSString *message) {
    if (error) *error = DalaProtocolError(nil, message);
    return NO;
}

static BOOL fail_kind(NSError * _Nullable * _Nullable error, NSString *kind,
                      NSString *message) {
    if (error) *error = DalaProtocolError(kind, message);
    return NO;
}

@implementation DalaScalar {
    NSString *_stringValue;
    BOOL _boolValue;
    int64_t _int64Value;
    double _float64Value;
}

- (instancetype)initWithKind:(DalaScalarKind)kind
                     string:(NSString * _Nullable)stringValue
                       bool:(BOOL)boolValue
                      int64:(int64_t)int64Value
                    float64:(double)float64Value {
    if ((self = [super init])) {
        _kind = kind;
        _stringValue = [stringValue copy];
        _boolValue = boolValue;
        _int64Value = int64Value;
        _float64Value = float64Value;
    }
    return self;
}

+ (instancetype)scalarWithString:(NSString *)value {
    return [[self alloc] initWithKind:DalaScalarKindString
                               string:value
                                 bool:NO
                                int64:0
                              float64:0.0];
}

+ (instancetype)scalarWithBool:(BOOL)value {
    return [[self alloc] initWithKind:DalaScalarKindBool
                               string:nil
                                 bool:value
                                int64:0
                              float64:0.0];
}

+ (instancetype)scalarWithInt64:(int64_t)value {
    return [[self alloc] initWithKind:DalaScalarKindInt64
                               string:nil
                                 bool:NO
                                int64:value
                              float64:0.0];
}

+ (nullable instancetype)scalarWithFloat64:(double)value {
    if (!isfinite(value)) return nil;
    if (value == 0.0) value = 0.0;
    return [[self alloc] initWithKind:DalaScalarKindFloat64
                               string:nil
                                 bool:NO
                                int64:0
                              float64:value];
}

- (uint8_t)marker {
    return (uint8_t)self.kind;
}

- (NSString *)kindName {
    switch (self.kind) {
        case DalaScalarKindString: return @"string";
        case DalaScalarKindBool: return @"bool";
        case DalaScalarKindInt64: return @"int64";
        case DalaScalarKindFloat64: return @"float64";
    }
    return @"unknown";
}

- (BOOL)isString { return self.kind == DalaScalarKindString; }
- (BOOL)isBool { return self.kind == DalaScalarKindBool; }
- (BOOL)isInt64 { return self.kind == DalaScalarKindInt64; }
- (BOOL)isFloat64 { return self.kind == DalaScalarKindFloat64; }

- (nullable NSString *)asString {
    return self.kind == DalaScalarKindString ? _stringValue : nil;
}

- (BOOL)asBoolWithDefault:(BOOL)fallback {
    return self.kind == DalaScalarKindBool ? _boolValue : fallback;
}

- (int64_t)asInt64WithDefault:(int64_t)fallback {
    return self.kind == DalaScalarKindInt64 ? _int64Value : fallback;
}

- (double)asDoubleWithDefault:(double)fallback {
    if (self.kind == DalaScalarKindFloat64) return _float64Value;
    if (self.kind == DalaScalarKindInt64) return (double)_int64Value;
    return fallback;
}

- (id)copyWithZone:(NSZone * _Nullable)zone {
    (void)zone;
    return self;
}

- (BOOL)isEqual:(id)object {
    if (self == object) return YES;
    if (![object isKindOfClass:[DalaScalar class]]) return NO;
    DalaScalar *other = (DalaScalar *)object;
    if (self.kind != other.kind) return NO;
    switch (self.kind) {
        case DalaScalarKindString:
            return self->_stringValue == other->_stringValue ||
                [self->_stringValue isEqualToString:other->_stringValue];
        case DalaScalarKindBool:
            return self->_boolValue == other->_boolValue;
        case DalaScalarKindInt64:
            return self->_int64Value == other->_int64Value;
        case DalaScalarKindFloat64:
            return self->_float64Value == other->_float64Value;
    }
    return NO;
}

- (NSUInteger)hash {
    switch (self.kind) {
        case DalaScalarKindString:
            return [self->_stringValue hash] ^ (NSUInteger)self.kind;
        case DalaScalarKindBool:
            return (self->_boolValue ? 1231 : 1237) ^ (NSUInteger)self.kind;
        case DalaScalarKindInt64:
            return (NSUInteger)self->_int64Value ^ (NSUInteger)self.kind;
        case DalaScalarKindFloat64:
            return [@(self->_float64Value) hash] ^ (NSUInteger)self.kind;
    }
    return (NSUInteger)self.kind;
}

- (NSString *)description {
    switch (self.kind) {
        case DalaScalarKindString: return self->_stringValue ?: @"";
        case DalaScalarKindBool: return self->_boolValue ? @"true" : @"false";
        case DalaScalarKindInt64: return [NSString stringWithFormat:@"%lld", self->_int64Value];
        case DalaScalarKindFloat64: return [NSString stringWithFormat:@"%g", self->_float64Value];
    }
    return @"";
}

@end

// ── Bounds-checked little-endian readers ──────────────────────────────

static BOOL take_bytes(const uint8_t *bytes, NSUInteger length, NSUInteger *i,
                       NSUInteger n, const uint8_t ** _Nullable out) {
    if (n > length - *i) return NO;
    if (out) *out = bytes + *i;
    *i += n;
    return YES;
}

static BOOL read_u8(const uint8_t *bytes, NSUInteger length, NSUInteger *i,
                    uint8_t *out) {
    const uint8_t *p = NULL;
    if (!take_bytes(bytes, length, i, 1, &p)) return NO;
    *out = p[0];
    return YES;
}

static BOOL read_u16(const uint8_t *bytes, NSUInteger length, NSUInteger *i,
                     uint16_t *out) {
    const uint8_t *p = NULL;
    if (!take_bytes(bytes, length, i, 2, &p)) return NO;
    *out = (uint16_t)(p[0] | ((uint16_t)p[1] << 8));
    return YES;
}

static BOOL read_u32(const uint8_t *bytes, NSUInteger length, NSUInteger *i,
                     uint32_t *out) {
    const uint8_t *p = NULL;
    if (!take_bytes(bytes, length, i, 4, &p)) return NO;
    *out = (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
           ((uint32_t)p[3] << 24);
    return YES;
}


static BOOL read_u64(const uint8_t *bytes, NSUInteger length, NSUInteger *i,
                     uint64_t *out) {
    const uint8_t *p = NULL;
    if (!take_bytes(bytes, length, i, 8, &p)) return NO;
    uint64_t value = 0;
    for (int k = 7; k >= 0; k--) {
        value = (value << 8) | p[k];
    }
    *out = value;
    return YES;
}

static NSString * _Nullable read_utf8(const uint8_t *bytes, NSUInteger length,
                                      NSUInteger *i, NSUInteger len) {
    const uint8_t *p = NULL;
    if (!take_bytes(bytes, length, i, len, &p)) return nil;
    NSData *data = [NSData dataWithBytes:p length:len];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

struct DalaHeader {
    uint8_t msg_type;
    uint32_t count;
    uint64_t generation;
};

static BOOL parse_header(const uint8_t *bytes, NSUInteger length, NSUInteger *i,
                         uint8_t expected_type, struct DalaHeader *out,
                         NSError * _Nullable * _Nullable error) {
    uint8_t m0, m1, msg_type, reserved;
    uint16_t version, flags;
    uint32_t count;
    uint64_t generation;

    if (!read_u8(bytes, length, i, &m0) || !read_u8(bytes, length, i, &m1)) {
        return fail(error, @"truncated header magic");
    }
    if (m0 != DALA_PROTOCOL_MAGIC_0 || m1 != DALA_PROTOCOL_MAGIC_1) {
        return fail(error, @"invalid magic header");
    }
    if (!read_u16(bytes, length, i, &version) ||
        !read_u16(bytes, length, i, &flags) ||
        !read_u8(bytes, length, i, &msg_type) ||
        !read_u8(bytes, length, i, &reserved) ||
        !read_u64(bytes, length, i, &generation) ||
        !read_u32(bytes, length, i, &count)) {
        return fail(error, @"truncated header");
    }
    if (version != DALA_PROTOCOL_VERSION) {
        return fail(error, [NSString stringWithFormat:@"unsupported protocol version %u", version]);
    }
    if (flags != 0) {
        return fail(error, [NSString stringWithFormat:@"unsupported protocol flags 0x%04x", flags]);
    }
    if (msg_type != expected_type) {
        return fail(error, [NSString stringWithFormat:@"unexpected message type %u", msg_type]);
    }
    if (count > DALA_MAX_NODE_COUNT && expected_type == DALA_MSG_TYPE_FULL_TREE) {
        return fail(error, @"limit exceeded: node_count");
    }
    if (count > DALA_MAX_OP_COUNT && expected_type == DALA_MSG_TYPE_PATCH_FRAME) {
        return fail(error, @"limit exceeded: op_count");
    }
    out->msg_type = msg_type;
    out->count = count;
    out->generation = generation;
    return YES;
}

// ── Property decoding ────────────────────────────────────────────────

static DalaScalar * _Nullable decode_scalar(const uint8_t *payload, NSUInteger len,
                                            NSError * _Nullable * _Nullable error) {
    if (len == 0) {
        fail_kind(error, @"invalid_scalar_marker", @"missing scalar marker for tag 25");
        return nil;
    }
    uint8_t marker = payload[0];
    switch (marker) {
        case DALA_SCALAR_MARKER_STRING: {
            NSData *data = [NSData dataWithBytes:payload + 1 length:len - 1];
            NSString *value = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if (!value) {
                fail_kind(error, @"invalid_utf8", @"invalid UTF-8 scalar string for tag 25");
                return nil;
            }
            return [DalaScalar scalarWithString:value];
        }
        case DALA_SCALAR_MARKER_BOOL: {
            if (len != 2) {
                fail_kind(error, @"invalid_scalar_width",
                          [NSString stringWithFormat:@"invalid scalar bool width %lu for tag 25",
                           (unsigned long)(len - 1)]);
                return nil;
            }
            if (payload[1] > 1) {
                fail_kind(error, @"invalid_scalar_bool",
                          [NSString stringWithFormat:@"invalid scalar bool byte %u for tag 25",
                           payload[1]]);
                return nil;
            }
            return [DalaScalar scalarWithBool:payload[1] == 1];
        }
        case DALA_SCALAR_MARKER_INT64:
        case DALA_SCALAR_MARKER_FLOAT64: {
            if (len != 9) {
                fail_kind(error, @"invalid_scalar_width",
                          [NSString stringWithFormat:@"invalid scalar width %lu for tag 25",
                           (unsigned long)(len - 1)]);
                return nil;
            }
            uint64_t raw = 0;
            for (int k = 7; k >= 0; k--) {
                raw = (raw << 8) | payload[1 + k];
            }
            if (marker == DALA_SCALAR_MARKER_INT64) {
                return [DalaScalar scalarWithInt64:(int64_t)raw];
            }
            double value = 0.0;
            memcpy(&value, &raw, sizeof(value));
            if (!isfinite(value)) {
                fail_kind(error, @"non_finite_float", @"non-finite float64 scalar for tag 25");
                return nil;
            }
            return [DalaScalar scalarWithFloat64:value];
        }
        default:
            fail_kind(error, @"invalid_scalar_marker",
                      [NSString stringWithFormat:@"invalid scalar marker %u for tag 25", marker]);
            return nil;
    }
}

static BOOL decode_props(const uint8_t *bytes, NSUInteger length, NSUInteger *i,
                         NSDictionary<NSNumber *, NSString *> *strings,
                         NSMutableDictionary **outProps,
                         NSMutableArray<NSNumber *> **outTags,
                         NSError * _Nullable * _Nullable error) {
    uint16_t count;
    if (!read_u16(bytes, length, i, &count)) {
        return fail(error, @"truncated property count");
    }
    if (count > DALA_MAX_PROPS_PER_NODE) {
        return fail(error, @"limit exceeded: prop_count");
    }

    NSMutableDictionary *props = [NSMutableDictionary dictionary];
    NSMutableArray<NSNumber *> *tags = [NSMutableArray array];

    for (uint16_t n = 0; n < count; n++) {
        uint8_t tag;
        uint16_t len;
        const uint8_t *payload = NULL;
        if (!read_u8(bytes, length, i, &tag) ||
            !read_u16(bytes, length, i, &len) ||
            !take_bytes(bytes, length, i, len, &payload)) {
            return fail(error, @"truncated property");
        }
        if (len > DALA_MAX_STRING_LENGTH) {
            return fail(error, @"limit exceeded: property_length");
        }

        if (tag >= 128 && tag <= 131) {
            if (len != 2) {
                return fail(error, [NSString stringWithFormat:@"invalid width for interned tag %u", tag]);
            }
            uint16_t string_id = (uint16_t)(payload[0] | ((uint16_t)payload[1] << 8));
            NSString *str = strings[@(string_id)];
            if (!str) {
                return fail(error, [NSString stringWithFormat:@"unknown interned string id %u", string_id]);
            }
            uint8_t baseTag = (uint8_t)(tag - 127); // 128->1 ... 131->4
            NSNumber *key = @(baseTag);
            if (props[key]) {
                return fail(error, [NSString stringWithFormat:@"duplicate property tag %u", baseTag]);
            }
            props[key] = str;
            [tags addObject:key];
            continue;
        }

        NSNumber *key = @(tag);
        id value = nil;
        BOOL known = YES;

        if (tag == DALA_FIELD_TEXT || tag == DALA_FIELD_TITLE ||
            tag == DALA_FIELD_COLOR || tag == DALA_FIELD_BACKGROUND ||
            tag == DALA_FIELD_LABEL || tag == DALA_FIELD_URL ||
            tag == DALA_FIELD_PLACEHOLDER) {
            NSData *data = [NSData dataWithBytes:payload length:len];
            value = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if (!value) return fail_kind(error, @"invalid_utf8", @"invalid UTF-8 property");
        } else if (tag == DALA_FIELD_VALUE) {
            value = decode_scalar(payload, len, error);
            if (!value) return NO;
        } else if (tag == DALA_FIELD_WIDTH || tag == DALA_FIELD_HEIGHT ||
                   tag == DALA_FIELD_PADDING || tag == DALA_FIELD_FLEX_GROW ||
                   tag == DALA_FIELD_THICKNESS || tag == DALA_FIELD_FIXED_SIZE) {
            if (len != 4) return fail(error, @"invalid f32 property width");
            uint32_t raw = (uint32_t)payload[0] | ((uint32_t)payload[1] << 8) |
                           ((uint32_t)payload[2] << 16) | ((uint32_t)payload[3] << 24);
            float f = 0;
            memcpy(&f, &raw, sizeof(float));
            value = @(f);
        } else if (tag == DALA_FIELD_FLEX_DIRECTION) {
            if (len != 1) return fail(error, @"invalid enum8 property width");
            if (payload[0] != 0 && payload[0] != 1) return fail(error, @"invalid enum value");
            value = @(payload[0]);
        } else if (tag == DALA_FIELD_JUSTIFY_CONTENT || tag == DALA_FIELD_ALIGN_ITEMS) {
            if (len != 1) return fail(error, @"invalid enum8 property width");
            if (payload[0] > 3) return fail(error, @"invalid enum value");
            value = @(payload[0]);
        } else if (tag == DALA_FIELD_DISABLED || tag == DALA_FIELD_UNDERLINE ||
                   tag == DALA_FIELD_SHOW_INDICATOR) {
            if (len != 1) return fail(error, @"invalid bool property width");
            if (payload[0] > 1) return fail(error, @"invalid bool value");
            value = @(payload[0] != 0);
        } else if (tag == DALA_FIELD_INDEX) {
            if (len != 4) return fail(error, @"invalid i32 property width");
            uint32_t raw = (uint32_t)payload[0] | ((uint32_t)payload[1] << 8) |
                           ((uint32_t)payload[2] << 16) | ((uint32_t)payload[3] << 24);
            value = @((int32_t)raw);
        } else if (tag == DALA_FIELD_OPTIONS || tag == DALA_FIELD_SPANS ||
                   tag == DALA_FIELD_LEADING_ACTIONS || tag == DALA_FIELD_TRAILING_ACTIONS) {
            NSData *data = [NSData dataWithBytes:payload length:len];
            NSError *jsonError = nil;
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
            if (!json || jsonError) return fail(error, @"invalid JSON property");
            value = json;
        } else {
            known = NO;
        }

        if (known) {
            if (props[key]) {
                return fail(error, [NSString stringWithFormat:@"duplicate property tag %u", tag]);
            }
            props[key] = value;
            [tags addObject:key];
        }
        // Unknown tags were already consumed by their TLV length.
    }

    *outProps = props;
    if (outTags) *outTags = tags;
    return YES;
}

// ── Event bindings decoding ──────────────────────────────────────────

static BOOL decode_event_bindings(const uint8_t *bytes, NSUInteger length, NSUInteger *i,
                                  NSMutableArray **outEvents,
                                  NSError * _Nullable * _Nullable error) {
    uint16_t count;
    if (!read_u16(bytes, length, i, &count)) {
        return fail(error, @"truncated event count");
    }
    if (count > DALA_MAX_EVENTS_PER_NODE) {
        return fail(error, @"limit exceeded: event_count");
    }
    NSMutableArray *events = [NSMutableArray arrayWithCapacity:count];
    NSMutableSet<NSNumber *> *seenKinds = [NSMutableSet set];
    for (uint16_t n = 0; n < count; n++) {
        uint8_t kind;
        uint64_t regId;
        if (!read_u8(bytes, length, i, &kind) ||
            !read_u64(bytes, length, i, &regId)) {
            return fail(error, @"truncated event binding");
        }
        if (strcmp(DalaEventKindName(kind), "unknown") == 0) {
            return fail(error, [NSString stringWithFormat:@"unknown event kind %u", kind]);
        }
        if ([seenKinds containsObject:@(kind)]) {
            return fail(error, [NSString stringWithFormat:@"duplicate event binding kind %u", kind]);
        }
        [seenKinds addObject:@(kind)];
        [events addObject:@{@"kind": @(kind), @"reg_id": @(regId)}];
    }
    *outEvents = events;
    return YES;
}

// ── Node decoding ────────────────────────────────────────────────────

static NSMutableDictionary * _Nullable decode_node(
    const uint8_t *bytes, NSUInteger length, NSUInteger *i, NSUInteger depth,
    NSDictionary<NSNumber *, NSString *> *strings,
    NSMutableSet<NSNumber *> *seenIds,
    NSError * _Nullable * _Nullable error) {
    if (depth > DALA_MAX_TREE_DEPTH) {
        fail(error, @"limit exceeded: tree_depth");
        return nil;
    }

    uint64_t nodeId;
    uint8_t kind;
    uint64_t layoutHash;
    if (!read_u64(bytes, length, i, &nodeId) ||
        !read_u8(bytes, length, i, &kind) ||
        !read_u64(bytes, length, i, &layoutHash)) {
        fail(error, @"truncated node header");
        return nil;
    }

    if (kind >= 58) {
        fail(error, [NSString stringWithFormat:@"unknown node kind %u", kind]);
        return nil;
    }
    if ([seenIds containsObject:@(nodeId)]) {
        fail(error, [NSString stringWithFormat:@"duplicate node id %llu", nodeId]);
        return nil;
    }
    [seenIds addObject:@(nodeId)];

    NSMutableDictionary *props = nil;
    if (!decode_props(bytes, length, i, strings, &props, NULL, error)) return nil;

    NSMutableArray *events = nil;
    if (!decode_event_bindings(bytes, length, i, &events, error)) return nil;

    uint32_t childCount;
    if (!read_u32(bytes, length, i, &childCount)) {
        fail(error, @"truncated child count");
        return nil;
    }
    if (childCount > DALA_MAX_CHILDREN_PER_NODE) {
        fail(error, @"limit exceeded: children_per_node");
        return nil;
    }
    if ((NSUInteger)childCount * 8 > length - *i) {
        fail(error, @"truncated child ids");
        return nil;
    }

    NSMutableArray<NSNumber *> *expectedChildIds = [NSMutableArray arrayWithCapacity:childCount];
    for (uint32_t c = 0; c < childCount; c++) {
        uint64_t cid = 0;
        if (!read_u64(bytes, length, i, &cid)) {
            fail(error, @"truncated child id");
            return nil;
        }
        [expectedChildIds addObject:@(cid)];
    }

    NSMutableArray *children = [NSMutableArray arrayWithCapacity:childCount];
    for (uint32_t c = 0; c < childCount; c++) {
        NSMutableDictionary *child = decode_node(bytes, length, i, depth + 1, strings, seenIds, error);
        if (!child) return nil;
        if (![child[@"id"] isEqual:expectedChildIds[c]]) {
            fail(error, @"child id mismatch");
            return nil;
        }
        [children addObject:child];
    }

    return [@{
        @"id": @(nodeId),
        @"kind": @(kind),
        @"layout_hash": @(layoutHash),
        @"props": props,
        @"events": events,
        @"children": children,
    } mutableCopy];
}

static uint64_t node_id(NSDictionary *node) {
    return [node[@"id"] unsignedLongLongValue];
}

static NSArray *node_children(NSDictionary *node) {
    return node[@"children"];
}

static NSMutableDictionary *find_node(NSDictionary *node, uint64_t target) {
    if (node_id(node) == target) return (NSMutableDictionary *)node;
    for (NSDictionary *child in node_children(node)) {
        NSMutableDictionary *found = find_node(child, target);
        if (found) return found;
    }
    return nil;
}

static NSMutableDictionary *find_parent_of(NSDictionary *node, uint64_t target,
                                          NSUInteger *outIndex,
                                          NSMutableArray **outSiblings) {
    NSArray *children = node_children(node);
    for (NSUInteger idx = 0; idx < children.count; idx++) {
        NSDictionary *child = children[idx];
        if (node_id(child) == target) {
            if (outIndex) *outIndex = idx;
            if (outSiblings) *outSiblings = (NSMutableArray *)children;
            return (NSMutableDictionary *)node;
        }
        NSMutableDictionary *found = find_parent_of(child, target, outIndex, outSiblings);
        if (found) return found;
    }
    return nil;
}

static BOOL collect_ids(NSDictionary *node, NSMutableSet<NSNumber *> *ids) {
    NSNumber *key = @(node_id(node));
    if ([ids containsObject:key]) return NO;
    [ids addObject:key];
    for (NSDictionary *child in node_children(node)) {
        if (!collect_ids(child, ids)) return NO;
    }
    return YES;
}

static void remove_ids(NSDictionary *node, NSMutableSet<NSNumber *> *ids) {
    [ids removeObject:@(node_id(node))];
    for (NSDictionary *child in node_children(node)) {
        remove_ids(child, ids);
    }
}

static id deep_mutable_copy(id obj) {
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *copy = [NSMutableDictionary dictionaryWithCapacity:[obj count]];
        for (id key in obj) {
            copy[key] = deep_mutable_copy(obj[key]);
        }
        return copy;
    }
    if ([obj isKindOfClass:[NSArray class]]) {
        NSMutableArray *copy = [NSMutableArray arrayWithCapacity:[obj count]];
        for (id item in obj) {
            [copy addObject:deep_mutable_copy(item)];
        }
        return copy;
    }
    return obj;
}

@implementation DalaBinaryProtocol

static uint64_t fnv1a_feed(uint64_t hash, const uint8_t *bytes, NSUInteger count) {
    for (NSUInteger i = 0; i < count; i++) {
        hash ^= bytes[i];
        hash *= 1099511628211ULL;
    }
    return hash;
}

static void feed_optional_f32(uint64_t *hash, NSDictionary *props, NSNumber *tagKey) {
    id value = props[tagKey];
    if ([value isKindOfClass:[NSNumber class]]) {
        float f = [value floatValue];
        uint32_t bits = 0;
        memcpy(&bits, &f, sizeof(bits));
        uint8_t data[5];
        data[0] = 1;
        data[1] = (uint8_t)(bits & 0xFF);
        data[2] = (uint8_t)((bits >> 8) & 0xFF);
        data[3] = (uint8_t)((bits >> 16) & 0xFF);
        data[4] = (uint8_t)((bits >> 24) & 0xFF);
        *hash = fnv1a_feed(*hash, data, 5);
    } else {
        uint8_t present = 0;
        *hash = fnv1a_feed(*hash, &present, 1);
    }
}

static uint8_t enum_prop_byte(NSDictionary *props, NSNumber *tagKey) {
    id value = props[tagKey];
    return [value isKindOfClass:[NSNumber class]] ? [value unsignedCharValue] : 0;
}

static void recompute_layout_hashes(NSMutableDictionary *node) {
    NSDictionary *props = node[@"props"];
    uint64_t hash = 14695981039346656037ULL;
    uint8_t kind = [node[@"kind"] unsignedCharValue];
    hash = fnv1a_feed(hash, &kind, 1);
    feed_optional_f32(&hash, props, @(DALA_FIELD_WIDTH));
    feed_optional_f32(&hash, props, @(DALA_FIELD_HEIGHT));
    feed_optional_f32(&hash, props, @(DALA_FIELD_PADDING));
    feed_optional_f32(&hash, props, @(DALA_FIELD_FLEX_GROW));
    uint8_t enums[3] = {
        enum_prop_byte(props, @(DALA_FIELD_FLEX_DIRECTION)),
        enum_prop_byte(props, @(DALA_FIELD_JUSTIFY_CONTENT)),
        enum_prop_byte(props, @(DALA_FIELD_ALIGN_ITEMS)),
    };
    hash = fnv1a_feed(hash, enums, 3);
    uint32_t childCount = (uint32_t)[node[@"children"] count];
    uint8_t countBytes[4] = {
        (uint8_t)(childCount & 0xFF),
        (uint8_t)((childCount >> 8) & 0xFF),
        (uint8_t)((childCount >> 16) & 0xFF),
        (uint8_t)((childCount >> 24) & 0xFF),
    };
    hash = fnv1a_feed(hash, countBytes, 4);
    node[@"layout_hash"] = @(hash);

    for (NSMutableDictionary *child in node[@"children"]) {
        recompute_layout_hashes(child);
    }
}

static BOOL mask_matches(NSArray<NSNumber *> *tags, uint64_t mask,
                         NSError * _Nullable * _Nullable error) {
    uint64_t expected = 0;
    for (NSNumber *tagNumber in tags) {
        uint8_t tag = tagNumber.unsignedCharValue;
        if (tag == 0 || tag > 64) {
            return fail(error, @"unmaskable property tag");
        }
        expected |= (1ULL << (tag - 1));
    }
    if (mask != expected) {
        return fail(error, @"field mask mismatch");
    }
    return YES;
}

+ (nullable NSDictionary *)decodeFullTree:(NSData *)data
                                    error:(NSError * _Nullable * _Nullable)error {
    const uint8_t *bytes = data.bytes;
    NSUInteger length = data.length;
    NSUInteger i = 0;
    struct DalaHeader header;
    if (!parse_header(bytes, length, &i, DALA_MSG_TYPE_FULL_TREE, &header, error)) {
        return nil;
    }
    if (header.count == 0) {
        if (i != length) {
            fail(error, @"trailing bytes after message");
            return nil;
        }
        return @{@"generation": @(header.generation)};
    }

    NSMutableSet<NSNumber *> *seenIds = [NSMutableSet set];
    NSMutableDictionary *root = decode_node(bytes, length, &i, 0, @{}, seenIds, error);
    if (!root) return nil;

    if (seenIds.count != header.count) {
        fail(error, @"node count mismatch");
        return nil;
    }
    if (i != length) {
        fail(error, @"trailing bytes after message");
        return nil;
    }
    root[@"generation"] = @(header.generation);
    return root;
}

+ (nullable NSDictionary *)applyPatches:(NSData *)data
                                 toTree:(NSDictionary *)tree
                                  error:(NSError * _Nullable * _Nullable)error {
    const uint8_t *bytes = data.bytes;
    NSUInteger length = data.length;
    NSUInteger i = 0;
    struct DalaHeader header;
    if (!parse_header(bytes, length, &i, DALA_MSG_TYPE_PATCH_FRAME, &header, error)) {
        return nil;
    }

    uint64_t currentGeneration = [tree[@"generation"] unsignedLongLongValue];
    if (header.generation <= currentGeneration) {
        fail(error, [NSString stringWithFormat:@"stale render generation %llu (current %llu)",
                     header.generation, currentGeneration]);
        return nil;
    }

    NSMutableDictionary *staged = deep_mutable_copy(tree);
    NSMutableDictionary<NSNumber *, NSString *> *strings = [NSMutableDictionary dictionary];

    for (uint32_t opIndex = 0; opIndex < header.count; opIndex++) {
        uint8_t opcode;
        if (!read_u8(bytes, length, &i, &opcode)) {
            fail(error, @"truncated opcode");
            return nil;
        }

        switch (opcode) {
            case DALA_OP_CREATE_NODE: {
                uint64_t parentId;
                uint32_t index;
                if (!read_u64(bytes, length, &i, &parentId) ||
                    !read_u32(bytes, length, &i, &index)) {
                    fail(error, @"truncated CREATE_NODE");
                    return nil;
                }
                NSMutableSet<NSNumber *> *subtreeIds = [NSMutableSet set];
                NSMutableDictionary *subtree = decode_node(bytes, length, &i, 0, strings, subtreeIds, error);
                if (!subtree) return nil;
                NSMutableDictionary *parent = find_node(staged, parentId);
                if (!parent) {
                    fail(error, @"unknown parent node");
                    return nil;
                }
                NSMutableSet<NSNumber *> *existing = [NSMutableSet set];
                collect_ids(staged, existing);
                for (NSNumber *existingId in subtreeIds) {
                    if ([existing containsObject:existingId]) {
                        fail(error, @"duplicate node id");
                        return nil;
                    }
                }
                NSMutableArray *children = parent[@"children"];
                if (index <= children.count) {
                    [children insertObject:subtree atIndex:index];
                } else {
                    [children addObject:subtree];
                }
                break;
            }
            case DALA_OP_REMOVE: {
                uint64_t targetId;
                if (!read_u64(bytes, length, &i, &targetId)) {
                    fail(error, @"truncated REMOVE");
                    return nil;
                }
                NSUInteger idx = 0;
                NSMutableArray *siblings = nil;
                NSMutableDictionary *parent = find_parent_of(staged, targetId, &idx, &siblings);
                if (parent) {
                    [siblings removeObjectAtIndex:idx];
                } else if (node_id(staged) == targetId) {
                    fail(error, @"cannot remove root via patch");
                    return nil;
                } else {
                    fail(error, @"unknown node id");
                    return nil;
                }
                break;
            }
            case DALA_OP_UPDATE: {
                uint64_t targetId;
                if (!read_u64(bytes, length, &i, &targetId)) {
                    fail(error, @"truncated UPDATE");
                    return nil;
                }
                NSMutableDictionary *props = nil;
                if (!decode_props(bytes, length, &i, strings, &props, NULL, error)) return nil;
                NSMutableDictionary *node = find_node(staged, targetId);
                if (!node) {
                    fail(error, @"unknown node id");
                    return nil;
                }
                node[@"props"] = props;
                break;
            }
            case DALA_OP_PATCH_NODE: {
                uint64_t targetId, mask;
                if (!read_u64(bytes, length, &i, &targetId) ||
                    !read_u64(bytes, length, &i, &mask)) {
                    fail(error, @"truncated PATCH_NODE");
                    return nil;
                }
                NSMutableDictionary *props = nil;
                NSMutableArray<NSNumber *> *tags = nil;
                if (!decode_props(bytes, length, &i, strings, &props, &tags, error)) return nil;
                if (!mask_matches(tags, mask, error)) return nil;
                NSMutableDictionary *node = find_node(staged, targetId);
                if (!node) {
                    fail(error, @"unknown node id");
                    return nil;
                }
                NSMutableDictionary *merged = deep_mutable_copy(node[@"props"]);
                for (NSNumber *tag in tags) {
                    merged[tag] = props[tag];
                }
                node[@"props"] = merged;
                break;
            }
            case DALA_OP_REGISTER_STRING: {
                uint16_t stringId, len;
                if (!read_u16(bytes, length, &i, &stringId) ||
                    !read_u16(bytes, length, &i, &len)) {
                    fail(error, @"truncated REGISTER_STRING");
                    return nil;
                }
                NSString *text = read_utf8(bytes, length, &i, len);
                if (!text) {
                    fail(error, @"invalid UTF-8 or truncated string");
                    return nil;
                }
                strings[@(stringId)] = text;
                break;
            }
            case DALA_OP_SET_TEXT: {
                uint64_t targetId;
                uint16_t len;
                if (!read_u64(bytes, length, &i, &targetId) ||
                    !read_u16(bytes, length, &i, &len)) {
                    fail(error, @"truncated SET_TEXT");
                    return nil;
                }
                NSString *text = read_utf8(bytes, length, &i, len);
                if (!text) {
                    fail(error, @"invalid UTF-8 or truncated SET_TEXT");
                    return nil;
                }
                NSMutableDictionary *node = find_node(staged, targetId);
                if (!node) {
                    fail(error, @"unknown node id");
                    return nil;
                }
                NSMutableDictionary *props = deep_mutable_copy(node[@"props"]);
                props[@(DALA_FIELD_TEXT)] = text;
                node[@"props"] = props;
                break;
            }
            case DALA_OP_SET_STYLE: {
                uint64_t targetId;
                if (!read_u64(bytes, length, &i, &targetId)) {
                    fail(error, @"truncated SET_STYLE");
                    return nil;
                }
                NSMutableDictionary *props = nil;
                NSMutableArray<NSNumber *> *tags = nil;
                if (!decode_props(bytes, length, &i, strings, &props, &tags, error)) return nil;
                NSMutableDictionary *node = find_node(staged, targetId);
                if (!node) {
                    fail(error, @"unknown node id");
                    return nil;
                }
                NSMutableDictionary *merged = deep_mutable_copy(node[@"props"]);
                for (NSNumber *tag in tags) {
                    merged[tag] = props[tag];
                }
                node[@"props"] = merged;
                break;
            }
            case DALA_OP_UPDATE_EVENTS: {
                uint64_t targetId;
                if (!read_u64(bytes, length, &i, &targetId)) {
                    fail(error, @"truncated UPDATE_EVENTS");
                    return nil;
                }
                NSMutableArray *events = nil;
                if (!decode_event_bindings(bytes, length, &i, &events, error)) return nil;
                NSMutableDictionary *node = find_node(staged, targetId);
                if (!node) {
                    fail(error, @"unknown node id");
                    return nil;
                }
                node[@"events"] = events;
                break;
            }
            case DALA_OP_EVENT: {
                uint64_t targetId, timestamp;
                uint8_t eventType;
                uint16_t payloadLen;
                if (!read_u64(bytes, length, &i, &targetId) ||
                    !read_u8(bytes, length, &i, &eventType) ||
                    !read_u64(bytes, length, &i, &timestamp) ||
                    !read_u16(bytes, length, &i, &payloadLen) ||
                    !take_bytes(bytes, length, &i, payloadLen, NULL)) {
                    fail(error, @"truncated EVENT");
                    return nil;
                }
                break;
            }
            case DALA_OP_REPLACE_NODE: {
                uint64_t oldId;
                if (!read_u64(bytes, length, &i, &oldId)) {
                    fail(error, @"truncated REPLACE_NODE");
                    return nil;
                }
                NSMutableSet<NSNumber *> *subtreeIds = [NSMutableSet set];
                NSMutableDictionary *replacement = decode_node(bytes, length, &i, 0, strings, subtreeIds, error);
                if (!replacement) return nil;

                NSMutableDictionary *oldNode = find_node(staged, oldId);
                if (!oldNode) {
                    fail(error, @"unknown node id");
                    return nil;
                }
                NSMutableSet<NSNumber *> *existing = [NSMutableSet set];
                collect_ids(staged, existing);
                remove_ids(oldNode, existing);
                for (NSNumber *existingId in subtreeIds) {
                    if ([existing containsObject:existingId]) {
                        fail(error, @"duplicate node id");
                        return nil;
                    }
                }

                NSUInteger idx = 0;
                NSMutableArray *siblings = nil;
                NSMutableDictionary *parent = find_parent_of(staged, oldId, &idx, &siblings);
                if (parent) {
                    siblings[idx] = replacement;
                } else if (node_id(staged) == oldId) {
                    staged = replacement;
                } else {
                    fail(error, @"unknown node id");
                    return nil;
                }
                break;
            }
            default:
                fail(error, [NSString stringWithFormat:@"unknown opcode 0x%02x", opcode]);
                return nil;
        }
    }

    if (i != length) {
        fail(error, @"trailing bytes after message");
        return nil;
    }
    recompute_layout_hashes(staged);
    staged[@"generation"] = @(header.generation);
    return staged;
}

+ (nullable NSArray<NSDictionary *> *)decodePatchFrame:(NSData *)data
                                                error:(NSError * _Nullable * _Nullable)error {
    // Parse the frame with an empty tree where possible; ops that require a
    // target are summarized after structural decoding via a synthetic tree.
    // For vector validation we decode into a minimal tree built from ops, but
    // validate all op framing and tags here.
    const uint8_t *bytes = data.bytes;
    NSUInteger length = data.length;
    NSUInteger i = 0;
    struct DalaHeader header;
    if (!parse_header(bytes, length, &i, DALA_MSG_TYPE_PATCH_FRAME, &header, error)) {
        return nil;
    }

    NSMutableArray<NSDictionary *> *ops = [NSMutableArray array];
    NSMutableDictionary<NSNumber *, NSString *> *strings = [NSMutableDictionary dictionary];

    for (uint32_t opIndex = 0; opIndex < header.count; opIndex++) {
        uint8_t opcode;
        if (!read_u8(bytes, length, &i, &opcode)) {
            fail(error, @"truncated opcode");
            return nil;
        }
        NSString *opName = nil;
        switch (opcode) {
            case DALA_OP_CREATE_NODE: opName = @"create_node"; break;
            case DALA_OP_REMOVE: opName = @"remove"; break;
            case DALA_OP_UPDATE: opName = @"update"; break;
            case DALA_OP_PATCH_NODE: opName = @"patch_node"; break;
            case DALA_OP_REGISTER_STRING: opName = @"register_string"; break;
            case DALA_OP_SET_TEXT: opName = @"set_text"; break;
            case DALA_OP_SET_STYLE: opName = @"set_style"; break;
            case DALA_OP_UPDATE_EVENTS: opName = @"update_events"; break;
            case DALA_OP_EVENT: opName = @"event"; break;
            case DALA_OP_REPLACE_NODE: opName = @"replace_node"; break;
            default:
                fail(error, [NSString stringWithFormat:@"unknown opcode 0x%02x", opcode]);
                return nil;
        }

        NSMutableDictionary *summary = [@{@"op": opName} mutableCopy];

        switch (opcode) {
            case DALA_OP_CREATE_NODE: {
                uint64_t parentId; uint32_t index;
                if (!read_u64(bytes, length, &i, &parentId) ||
                    !read_u32(bytes, length, &i, &index)) {
                    fail(error, @"truncated CREATE_NODE"); return nil;
                }
                NSMutableSet<NSNumber *> *ids = [NSMutableSet set];
                NSMutableDictionary *node = decode_node(bytes, length, &i, 0, strings, ids, error);
                if (!node) return nil;
                summary[@"parent"] = @(parentId);
                summary[@"index"] = @(index);
                break;
            }
            case DALA_OP_REMOVE: {
                uint64_t targetId;
                if (!read_u64(bytes, length, &i, &targetId)) {
                    fail(error, @"truncated REMOVE"); return nil;
                }
                summary[@"id"] = @(targetId);
                break;
            }
            case DALA_OP_UPDATE: {
                uint64_t targetId;
                if (!read_u64(bytes, length, &i, &targetId)) {
                    fail(error, @"truncated UPDATE"); return nil;
                }
                NSMutableDictionary *props = nil;
                if (!decode_props(bytes, length, &i, strings, &props, NULL, error)) return nil;
                summary[@"id"] = @(targetId);
                summary[@"props"] = props;
                break;
            }
            case DALA_OP_PATCH_NODE: {
                uint64_t targetId, mask;
                if (!read_u64(bytes, length, &i, &targetId) ||
                    !read_u64(bytes, length, &i, &mask)) {
                    fail(error, @"truncated PATCH_NODE"); return nil;
                }
                NSMutableDictionary *props = nil;
                NSMutableArray<NSNumber *> *tags = nil;
                if (!decode_props(bytes, length, &i, strings, &props, &tags, error)) return nil;
                if (!mask_matches(tags, mask, error)) return nil;
                summary[@"id"] = @(targetId);
                summary[@"mask"] = @(mask);
                summary[@"props"] = props;
                break;
            }
            case DALA_OP_REGISTER_STRING: {
                uint16_t stringId, len;
                if (!read_u16(bytes, length, &i, &stringId) ||
                    !read_u16(bytes, length, &i, &len)) {
                    fail(error, @"truncated REGISTER_STRING"); return nil;
                }
                NSString *text = read_utf8(bytes, length, &i, len);
                if (!text) { fail(error, @"invalid UTF-8"); return nil; }
                strings[@(stringId)] = text;
                summary[@"id"] = @(stringId);
                summary[@"text"] = text;
                break;
            }
            case DALA_OP_SET_TEXT: {
                uint64_t targetId; uint16_t len;
                if (!read_u64(bytes, length, &i, &targetId) ||
                    !read_u16(bytes, length, &i, &len)) {
                    fail(error, @"truncated SET_TEXT"); return nil;
                }
                NSString *text = read_utf8(bytes, length, &i, len);
                if (!text) { fail(error, @"invalid UTF-8"); return nil; }
                summary[@"id"] = @(targetId);
                summary[@"text"] = text;
                break;
            }
            case DALA_OP_SET_STYLE: {
                uint64_t targetId;
                if (!read_u64(bytes, length, &i, &targetId)) {
                    fail(error, @"truncated SET_STYLE"); return nil;
                }
                NSMutableDictionary *props = nil;
                NSMutableArray<NSNumber *> *tags = nil;
                if (!decode_props(bytes, length, &i, strings, &props, &tags, error)) return nil;
                summary[@"id"] = @(targetId);
                summary[@"props"] = props;
                break;
            }
            case DALA_OP_UPDATE_EVENTS: {
                uint64_t targetId;
                if (!read_u64(bytes, length, &i, &targetId)) {
                    fail(error, @"truncated UPDATE_EVENTS"); return nil;
                }
                NSMutableArray *events = nil;
                if (!decode_event_bindings(bytes, length, &i, &events, error)) return nil;
                summary[@"id"] = @(targetId);
                summary[@"events"] = events;
                break;
            }
            case DALA_OP_EVENT: {
                uint64_t targetId, timestamp; uint8_t eventType; uint16_t payloadLen;
                if (!read_u64(bytes, length, &i, &targetId) ||
                    !read_u8(bytes, length, &i, &eventType) ||
                    !read_u64(bytes, length, &i, &timestamp) ||
                    !read_u16(bytes, length, &i, &payloadLen) ||
                    !take_bytes(bytes, length, &i, payloadLen, NULL)) {
                    fail(error, @"truncated EVENT"); return nil;
                }
                summary[@"target_id"] = @(targetId);
                summary[@"event_type"] = @(eventType);
                summary[@"timestamp"] = @(timestamp);
                break;
            }
            case DALA_OP_REPLACE_NODE: {
                uint64_t oldId;
                if (!read_u64(bytes, length, &i, &oldId)) {
                    fail(error, @"truncated REPLACE_NODE"); return nil;
                }
                NSMutableSet<NSNumber *> *ids = [NSMutableSet set];
                NSMutableDictionary *node = decode_node(bytes, length, &i, 0, strings, ids, error);
                if (!node) return nil;
                summary[@"id"] = @(oldId);
                break;
            }
            default: break;
        }
        [ops addObject:summary];
    }

    if (i != length) {
        fail(error, @"trailing bytes after message");
        return nil;
    }
    return ops;
}

@end
