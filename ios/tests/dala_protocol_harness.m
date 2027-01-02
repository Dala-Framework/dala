// Host-runnable Objective-C golden-vector harness for DalaBinaryProtocol.
// Build/run: see scripts in ios/tests/run_protocol_harness.sh

#import <Foundation/Foundation.h>
#include <stdlib.h>
#import "../DalaBinaryProtocol.h"
#import "../DalaProtocol.h"

static BOOL isBoolNumber(NSNumber *number) {
    return CFGetTypeID((__bridge CFTypeRef)number) == CFBooleanGetTypeID();
}

static id scalarJSONValue(DalaScalar *scalar) {
    switch (scalar.kind) {
        case DalaScalarKindString:
            return [scalar asString] ?: @"";
        case DalaScalarKindBool:
            return @([scalar asBoolWithDefault:NO]);
        case DalaScalarKindInt64:
            return @([scalar asInt64WithDefault:0]);
        case DalaScalarKindFloat64:
            return @([scalar asDoubleWithDefault:0.0]);
    }
    return nil;
}

static NSString *protocolErrorKind(NSError *error) {
    id kind = error.userInfo[DalaBinaryProtocolErrorKindKey];
    return [kind isKindOfClass:[NSString class]] ? kind : nil;
}

static BOOL isStructuredScalarErrorKind(NSString *kind) {
    return [kind isEqualToString:@"invalid_scalar_marker"] ||
        [kind isEqualToString:@"invalid_scalar_width"] ||
        [kind isEqualToString:@"invalid_scalar_bool"] ||
        [kind isEqualToString:@"invalid_utf8"] ||
        [kind isEqualToString:@"non_finite_float"];
}

static void collectScalarSignature(NSDictionary *node, NSMutableArray<NSString *> *out) {
    id value = node[@"props"][@(DALA_FIELD_VALUE)];
    if (value) {
        if ([value isKindOfClass:[DalaScalar class]]) {
            DalaScalar *scalar = (DalaScalar *)value;
            [out addObject:[NSString stringWithFormat:@"%@:%@:%@",
                            node[@"id"], scalar.kindName, scalar]];
        } else {
            [out addObject:[NSString stringWithFormat:@"%@:untyped", node[@"id"]]];
        }
    }
    for (NSDictionary *child in node[@"children"]) {
        collectScalarSignature(child, out);
    }
}

static NSArray<NSString *> *scalarSignature(NSDictionary *tree) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    if (tree.count > 0) collectScalarSignature(tree, out);
    return out;
}

static void collectScalars(NSDictionary *node, NSMutableArray<DalaScalar *> *out) {
    id value = node[@"props"][@(DALA_FIELD_VALUE)];
    if ([value isKindOfClass:[DalaScalar class]]) {
        [out addObject:value];
    }
    for (NSDictionary *child in node[@"children"]) {
        collectScalars(child, out);
    }
}

static NSDictionary *findNodeWithScalar(NSDictionary *node, DalaScalar *expected) {
    id value = node[@"props"][@(DALA_FIELD_VALUE)];
    if ([value isKindOfClass:[DalaScalar class]] && [value isEqual:expected]) {
        return node;
    }
    for (NSDictionary *child in node[@"children"]) {
        NSDictionary *found = findNodeWithScalar(child, expected);
        if (found) return found;
    }
    return nil;
}

static void requireCondition(BOOL condition, NSString *message) {
    if (!condition) {
        NSLog(@"objc harness assertion failed: %@", message);
        exit(1);
    }
}

static BOOL jsonEqual(id left, id right) {
    if (left == right) return YES;
    if (!left || !right) return NO;
    if ([left isKindOfClass:[NSNumber class]] && [right isKindOfClass:[NSNumber class]]) {
        NSNumber *a = left;
        NSNumber *b = right;
        if (isBoolNumber(a) || isBoolNumber(b)) {
            return [a boolValue] == [b boolValue];
        }
        return fabs([a doubleValue] - [b doubleValue]) < 1e-5;
    }
    if ([left isKindOfClass:[NSString class]] && [right isKindOfClass:[NSString class]]) {
        return [left isEqualToString:right];
    }
    if ([left isKindOfClass:[NSArray class]] && [right isKindOfClass:[NSArray class]]) {
        if ([left count] != [right count]) return NO;
        for (NSUInteger i = 0; i < [left count]; i++) {
            if (!jsonEqual(left[i], right[i])) return NO;
        }
        return YES;
    }
    if ([left isKindOfClass:[NSDictionary class]] && [right isKindOfClass:[NSDictionary class]]) {
        if ([left count] != [right count]) return NO;
        for (id key in left) {
            if (!right[key] || !jsonEqual(left[key], right[key])) return NO;
        }
        return YES;
    }
    return NO;
}

static id normalizedPropValue(NSNumber *tagNumber, id value) {
    if (![value isKindOfClass:[NSNumber class]]) return value;
    uint8_t tag = tagNumber.unsignedCharValue;
    uint8_t byte = [value unsignedCharValue];
    if (tag == DALA_FIELD_FLEX_DIRECTION) {
        return byte == 1 ? @"row" : @"column";
    }
    if (tag == DALA_FIELD_JUSTIFY_CONTENT) {
        static NSString *names[] = {@"start", @"center", @"end", @"space_between"};
        return byte < 4 ? names[byte] : @"start";
    }
    if (tag == DALA_FIELD_ALIGN_ITEMS) {
        static NSString *names[] = {@"start", @"center", @"end", @"stretch"};
        return byte < 4 ? names[byte] : @"start";
    }
    return value;
}

static void flattenNode(NSDictionary *node, NSNumber *parent,
                        NSMutableDictionary<NSNumber *, NSDictionary *> *byId,
                        NSMutableDictionary<NSNumber *, id> *parents) {
    NSNumber *nodeID = node[@"id"];
    byId[nodeID] = node;
    parents[nodeID] = parent ?: [NSNull null];
    for (NSDictionary *child in node[@"children"]) {
        flattenNode(child, nodeID, byId, parents);
    }
}

static BOOL compareTree(NSDictionary *tree, NSDictionary *expected, NSString *name) {
    NSNumber *expectedRoot = expected[@"root_id"];
    if (![tree[@"id"] isEqual:expectedRoot]) {
        NSLog(@"[%@] root id mismatch: %@ vs %@", name, tree[@"id"], expectedRoot);
        return NO;
    }
    if (expected[@"generation"] && ![tree[@"generation"] isEqual:expected[@"generation"]]) {
        NSLog(@"[%@] generation mismatch: %@ vs %@", name, tree[@"generation"], expected[@"generation"]);
        return NO;
    }

    NSMutableDictionary<NSNumber *, NSDictionary *> *byId = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, id> *parents = [NSMutableDictionary dictionary];
    flattenNode(tree, nil, byId, parents);

    NSArray *expectedNodes = expected[@"nodes"];
    if ([byId count] != [expectedNodes count]) {
        NSLog(@"[%@] node count mismatch: %lu vs %lu", name,
              (unsigned long)[byId count], (unsigned long)[expectedNodes count]);
        return NO;
    }

    for (NSDictionary *expectedNode in expectedNodes) {
        NSNumber *nodeID = expectedNode[@"id"];
        NSDictionary *actualNode = byId[nodeID];
        if (!actualNode) {
            NSLog(@"[%@] missing node %@", name, nodeID);
            return NO;
        }

        uint8_t kind = [actualNode[@"kind"] unsignedCharValue];
        NSString *actualKind = [NSString stringWithUTF8String:DalaNodeKindName(kind)];
        if (![actualKind isEqualToString:expectedNode[@"kind"]]) {
            NSLog(@"[%@] node %@ kind mismatch: %@ vs %@", name, nodeID,
                  actualKind, expectedNode[@"kind"]);
            return NO;
        }

        if (![actualNode[@"layout_hash"] isEqual:expectedNode[@"layout_hash"]]) {
            NSLog(@"[%@] node %@ layout_hash mismatch: %@ vs %@", name, nodeID,
                  actualNode[@"layout_hash"], expectedNode[@"layout_hash"]);
            return NO;
        }

        id expectedParent = expectedNode[@"parent"];
        id actualParent = parents[nodeID];
        if (![actualParent isEqual:expectedParent]) {
            NSLog(@"[%@] node %@ parent mismatch: %@ vs %@", name, nodeID,
                  actualParent, expectedParent);
            return NO;
        }

        NSMutableArray<NSNumber *> *actualChildren = [NSMutableArray array];
        for (NSDictionary *child in actualNode[@"children"]) {
            [actualChildren addObject:child[@"id"]];
        }
        if (!jsonEqual(actualChildren, expectedNode[@"children"])) {
            NSLog(@"[%@] node %@ children mismatch: %@ vs %@", name, nodeID,
                  actualChildren, expectedNode[@"children"]);
            return NO;
        }

        NSMutableArray *actualEvents = [NSMutableArray array];
        for (NSDictionary *event in actualNode[@"events"]) {
            [actualEvents addObject:@{
                @"kind": [NSString stringWithUTF8String:DalaEventKindName([event[@"kind"] unsignedCharValue])],
                @"reg_id": event[@"reg_id"],
            }];
        }
        NSArray *expectedEvents = expectedNode[@"events"] ?: @[];
        if (!jsonEqual(actualEvents, expectedEvents)) {
            NSLog(@"[%@] node %@ events mismatch: %@ vs %@", name, nodeID, actualEvents, expectedEvents);
            return NO;
        }

        NSDictionary<NSNumber *, id> *actualProps = actualNode[@"props"];
        NSDictionary *expectedProps = expectedNode[@"props"];
        NSDictionary *expectedScalarKinds = expectedNode[@"scalar_kinds"] ?: @{};
        if ([actualProps count] != [expectedProps count]) {
            NSLog(@"[%@] node %@ prop count mismatch: %@ vs %@", name, nodeID,
                  actualProps, expectedProps);
            return NO;
        }
        if (expectedScalarKinds[@"value"] && !actualProps[@(DALA_FIELD_VALUE)]) {
            NSLog(@"[%@] node %@ missing typed scalar prop", name, nodeID);
            return NO;
        }
        for (NSNumber *tagNumber in actualProps) {
            const char *fieldName = DalaFieldName(tagNumber.unsignedCharValue);
            NSString *key = [NSString stringWithUTF8String:fieldName];
            id expectedValue = expectedProps[key];
            id rawValue = actualProps[tagNumber];
            if (tagNumber.unsignedCharValue == DALA_FIELD_VALUE) {
                if (![rawValue isKindOfClass:[DalaScalar class]]) {
                    NSLog(@"[%@] node %@ tag 25 is not a DalaScalar: %@", name, nodeID, rawValue);
                    return NO;
                }
                DalaScalar *scalar = (DalaScalar *)rawValue;
                NSString *expectedKind = expectedScalarKinds[@"value"];
                if (!expectedKind || ![scalar.kindName isEqualToString:expectedKind]) {
                    NSLog(@"[%@] node %@ scalar kind mismatch: %@ vs %@", name, nodeID,
                          scalar.kindName, expectedKind);
                    return NO;
                }
                id actualValue = scalarJSONValue(scalar);
                if (!expectedValue || !jsonEqual(actualValue, expectedValue)) {
                    NSLog(@"[%@] node %@ prop %@ mismatch: %@ vs %@", name, nodeID,
                          key, actualValue, expectedValue);
                    return NO;
                }
                continue;
            }
            id actualValue = normalizedPropValue(tagNumber, rawValue);
            if (!expectedValue || !jsonEqual(actualValue, expectedValue)) {
                NSLog(@"[%@] node %@ prop %@ mismatch: %@ vs %@", name, nodeID,
                      key, actualValue, expectedValue);
                return NO;
            }
        }
    }
    return YES;
}

static void runScalarDecoderTests(NSString *dir) {
    NSError *err = nil;
    NSData *fullData = [NSData dataWithContentsOfFile:
        [dir stringByAppendingPathComponent:@"full_tree_scalar_values_v5.bin"]];
    NSDictionary *fullTree = [DalaBinaryProtocol decodeFullTree:fullData error:&err];
    requireCondition(fullTree != nil, @"decode scalar full tree");

    NSMutableArray<DalaScalar *> *scalars = [NSMutableArray array];
    collectScalars(fullTree, scalars);
    requireCondition([scalars containsObject:[DalaScalar scalarWithString:@""]],
                     @"empty string scalar");
    requireCondition([scalars containsObject:[DalaScalar scalarWithString:@"héllo ✓"]],
                     @"UTF-8 string scalar");
    requireCondition([scalars containsObject:[DalaScalar scalarWithBool:YES]],
                     @"true bool scalar");
    requireCondition([scalars containsObject:[DalaScalar scalarWithBool:NO]],
                     @"false bool scalar");
    requireCondition([scalars containsObject:[DalaScalar scalarWithInt64:-42]],
                     @"negative int64 scalar");
    requireCondition([scalars containsObject:[DalaScalar scalarWithInt64:5000000000LL]],
                     @"large int64 scalar");
    requireCondition([scalars containsObject:[DalaScalar scalarWithFloat64:2.5]],
                     @"float64 scalar");

    DalaScalar *stringScalar = [DalaScalar scalarWithString:@"héllo ✓"];
    NSDictionary *stringNode = findNodeWithScalar(fullTree, stringScalar);
    requireCondition(stringNode != nil, @"find string scalar node");
    DalaScalar *decodedString = stringNode[@"props"][@(DALA_FIELD_VALUE)];
    requireCondition(decodedString.kind == DalaScalarKindString, @"string kind");
    requireCondition(decodedString.marker == DALA_SCALAR_MARKER_STRING, @"string marker");
    requireCondition([decodedString.kindName isEqualToString:@"string"], @"string kind name");
    requireCondition([decodedString asString] != nil &&
                     [[decodedString asString] isEqualToString:@"héllo ✓"], @"string accessor");
    requireCondition([decodedString asString] != nil && decodedString.isString, @"isString");
    requireCondition(!decodedString.isBool && !decodedString.isInt64 && !decodedString.isFloat64,
                     @"string kind flags");

    DalaScalar *boolScalar = [DalaScalar scalarWithBool:YES];
    NSDictionary *boolNode = findNodeWithScalar(fullTree, boolScalar);
    requireCondition(boolNode != nil, @"find bool scalar node");
    DalaScalar *decodedBool = boolNode[@"props"][@(DALA_FIELD_VALUE)];
    requireCondition(decodedBool.kind == DalaScalarKindBool, @"bool kind");
    requireCondition([decodedBool asBoolWithDefault:NO] == YES, @"bool accessor");
    requireCondition(decodedBool.isBool, @"isBool");

    DalaScalar *intScalar = [DalaScalar scalarWithInt64:-42];
    NSDictionary *intNode = findNodeWithScalar(fullTree, intScalar);
    requireCondition(intNode != nil, @"find int64 scalar node");
    DalaScalar *decodedInt = intNode[@"props"][@(DALA_FIELD_VALUE)];
    requireCondition(decodedInt.kind == DalaScalarKindInt64, @"int64 kind");
    requireCondition([decodedInt asInt64WithDefault:0] == -42, @"int64 accessor");
    requireCondition(decodedInt.isInt64, @"isInt64");

    DalaScalar *floatScalar = [DalaScalar scalarWithFloat64:2.5];
    NSDictionary *floatNode = findNodeWithScalar(fullTree, floatScalar);
    requireCondition(floatNode != nil, @"find float64 scalar node");
    DalaScalar *decodedFloat = floatNode[@"props"][@(DALA_FIELD_VALUE)];
    requireCondition(decodedFloat.kind == DalaScalarKindFloat64, @"float64 kind");
    requireCondition([decodedFloat asDoubleWithDefault:0.0] == 2.5, @"float64 accessor");
    requireCondition(decodedFloat.isFloat64, @"isFloat64");
    requireCondition([decodedFloat asDoubleWithDefault:0.0] == 2.5, @"numeric double accessor");

    // Typed accessors must not silently coerce across scalar kinds.
    requireCondition([decodedBool asString] == nil, @"asString rejects bool");
    requireCondition([decodedString asBoolWithDefault:YES] == YES,
                     @"asBoolWithDefault rejects string");
    requireCondition([decodedString asInt64WithDefault:9] == 9,
                     @"asInt64WithDefault rejects string");
    requireCondition([decodedBool asDoubleWithDefault:9.0] == 9.0,
                     @"asDoubleWithDefault rejects bool");

    NSData *baseData = [NSData dataWithContentsOfFile:
        [dir stringByAppendingPathComponent:@"patch_scalar_base_v5.bin"]];
    NSData *patchData = [NSData dataWithContentsOfFile:
        [dir stringByAppendingPathComponent:@"patch_scalar_v5.bin"]];
    NSError *baseErr = nil;
    NSDictionary *baseTree = [DalaBinaryProtocol decodeFullTree:baseData error:&baseErr];
    requireCondition(baseTree != nil, @"decode scalar patch base");
    NSArray<NSString *> *baseBefore = scalarSignature(baseTree);

    NSError *patchErr = nil;
    NSDictionary *patched = [DalaBinaryProtocol applyPatches:patchData
                                                       toTree:baseTree
                                                        error:&patchErr];
    requireCondition(patched != nil, @"apply scalar type-change patch");
    requireCondition([baseBefore isEqualToArray:scalarSignature(baseTree)],
                     @"patch apply must not mutate retained base tree");

    NSMutableArray<DalaScalar *> *patchedScalars = [NSMutableArray array];
    collectScalars(patched, patchedScalars);
    requireCondition([patchedScalars containsObject:[DalaScalar scalarWithBool:YES]],
                     @"patch string -> bool");
    requireCondition([patchedScalars containsObject:[DalaScalar scalarWithString:@"patched"]],
                     @"patch bool -> string");
    requireCondition([patchedScalars containsObject:[DalaScalar scalarWithFloat64:2.5]],
                     @"patch int64 -> float64");
    requireCondition([patchedScalars containsObject:[DalaScalar scalarWithInt64:-42]],
                     @"patch float64 -> int64");

    NSArray<NSString *> *malformedNames = @[
        @"malformed_scalar_marker_v5",
        @"malformed_scalar_width_v5",
        @"malformed_scalar_bool_v5",
        @"malformed_scalar_utf8_v5",
        @"malformed_scalar_non_finite_v5",
    ];
    NSArray<NSString *> *malformedKinds = @[
        @"invalid_scalar_marker",
        @"invalid_scalar_width",
        @"invalid_scalar_bool",
        @"invalid_utf8",
        @"non_finite_float",
    ];
    for (NSUInteger i = 0; i < malformedNames.count; i++) {
        NSData *malformedData = [NSData dataWithContentsOfFile:
            [dir stringByAppendingPathComponent:
                [malformedNames[i] stringByAppendingString:@".bin"]]];
        NSError *decodeErr = nil;
        NSDictionary *tree = [DalaBinaryProtocol decodeFullTree:malformedData
                                                          error:&decodeErr];
        requireCondition(tree == nil, malformedNames[i]);
        requireCondition([malformedKinds[i] isEqualToString:protocolErrorKind(decodeErr)],
                         [NSString stringWithFormat:@"%@ structured error kind",
                          malformedNames[i]]);
    }

    NSData *malformedPatchData = [NSData dataWithContentsOfFile:
        [dir stringByAppendingPathComponent:@"malformed_scalar_patch_v5.bin"]];
    NSArray<NSString *> *retainedBefore = scalarSignature(baseTree);
    NSError *malformedPatchErr = nil;
    NSDictionary *malformedPatchResult =
        [DalaBinaryProtocol applyPatches:malformedPatchData
                                  toTree:baseTree
                                   error:&malformedPatchErr];
    requireCondition(malformedPatchResult == nil,
                     @"malformed scalar patch must fail");
    requireCondition([@"invalid_scalar_marker" isEqualToString:
                      protocolErrorKind(malformedPatchErr)],
                     @"malformed scalar patch structured error kind");
    requireCondition([retainedBefore isEqualToArray:scalarSignature(baseTree)],
                     @"malformed scalar patch must leave retained tree unchanged");
    requireCondition([baseTree[@"generation"] isEqual:@7],
                     @"malformed scalar patch must leave retained generation unchanged");
}

static NSData *makeEmptyPatchFrame(uint64_t generation) {
    uint8_t bytes[20] = {0};
    bytes[0] = 0xDA;
    bytes[1] = 0xA1;
    bytes[2] = 5; // version u16 LE
    bytes[3] = 0;
    bytes[6] = 2; // msg_type patch_frame
    for (int k = 0; k < 8; k++) {
        bytes[8 + k] = (uint8_t)((generation >> (8 * k)) & 0xFF);
    }
    return [NSData dataWithBytes:bytes length:sizeof(bytes)];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *dir = argc > 1
            ? [NSString stringWithUTF8String:argv[1]]
            : @"priv/protocol/vectors";

        NSError *dirError = nil;
        NSArray<NSString *> *allFiles =
            [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:&dirError];
        if (!allFiles) {
            NSLog(@"objc harness: cannot list %@: %@", dir, dirError);
            return 1;
        }

        NSArray<NSString *> *binFiles = [[allFiles filteredArrayUsingPredicate:
            [NSPredicate predicateWithFormat:@"SELF ENDSWITH '.bin'"]]
            sortedArrayUsingSelector:@selector(compare:)];
        if (binFiles.count == 0) {
            NSLog(@"objc harness: no .bin vectors in %@", dir);
            return 1;
        }

        NSUInteger passed = 0;
        for (NSString *filename in binFiles) {
            NSString *binPath = [dir stringByAppendingPathComponent:filename];
            NSString *expectedName =
                [filename stringByReplacingOccurrencesOfString:@".bin"
                                                    withString:@".expected.json"];
            NSString *expectedPath = [dir stringByAppendingPathComponent:expectedName];
            NSData *data = [NSData dataWithContentsOfFile:binPath];
            NSData *expectedData = [NSData dataWithContentsOfFile:expectedPath];
            if (!data || !expectedData) {
                NSLog(@"objc harness: missing vector pair for %@", filename);
                return 1;
            }

            NSError *jsonError = nil;
            NSDictionary *expected =
                [NSJSONSerialization JSONObjectWithData:expectedData options:0 error:&jsonError];
            if (!expected) {
                NSLog(@"objc harness: bad expected json for %@: %@", filename, jsonError);
                return 1;
            }

            NSString *message = expected[@"message"];
            BOOL ok = NO;

            if ([message isEqualToString:@"full_tree"]) {
                NSError *decodeError = nil;
                NSDictionary *tree = [DalaBinaryProtocol decodeFullTree:data error:&decodeError];
                if (!tree) {
                    NSLog(@"[%@] decode failed: %@", filename, decodeError);
                    return 1;
                }
                if (!compareTree(tree, expected, filename)) return 1;
                ok = YES;
            } else if ([message isEqualToString:@"patch_frame"]) {
                NSString *baseName = expected[@"base"];
                NSData *baseData =
                    [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:baseName]];
                NSError *decodeError = nil;
                NSDictionary *base = [DalaBinaryProtocol decodeFullTree:baseData error:&decodeError];
                if (!base) {
                    NSLog(@"[%@] base decode failed: %@", filename, decodeError);
                    return 1;
                }

                NSError *patchError = nil;
                NSDictionary *result = [DalaBinaryProtocol applyPatches:data
                                                                 toTree:base
                                                                  error:&patchError];
                if (!result) {
                    NSLog(@"[%@] patch apply failed: %@", filename, patchError);
                    return 1;
                }

                NSDictionary *resultExpected = @{
                    @"root_id": expected[@"result_root_id"],
                    @"nodes": expected[@"result_nodes"],
                    @"generation": expected[@"generation"] ?: @0,
                };
                if (!compareTree(result, resultExpected, filename)) return 1;

                NSError *opsError = nil;
                NSArray<NSDictionary *> *ops =
                    [DalaBinaryProtocol decodePatchFrame:data error:&opsError];
                if (!ops) {
                    NSLog(@"[%@] patch frame decode failed: %@", filename, opsError);
                    return 1;
                }
                NSArray *expectedOps = expected[@"ops"];
                if (ops.count != expectedOps.count) {
                    NSLog(@"[%@] op count mismatch", filename);
                    return 1;
                }
                for (NSUInteger i = 0; i < ops.count; i++) {
                    if (![ops[i][@"op"] isEqualToString:expectedOps[i][@"op"]]) {
                        NSLog(@"[%@] op %lu name mismatch: %@ vs %@", filename,
                              (unsigned long)i, ops[i][@"op"], expectedOps[i][@"op"]);
                        return 1;
                    }
                }
                ok = YES;
            } else if ([message isEqualToString:@"malformed"]) {
                NSError *err = nil;
                BOOL retainedIntact = YES;
                NSString *baseName = expected[@"base"];
                if (baseName != nil) {
                    NSData *baseData =
                        [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:baseName]];
                    NSError *baseErr = nil;
                    NSDictionary *base = [DalaBinaryProtocol decodeFullTree:baseData error:&baseErr];
                    NSArray<NSString *> *before = scalarSignature(base);
                    NSDictionary *result = base
                        ? [DalaBinaryProtocol applyPatches:data toTree:base error:&err]
                        : nil;
                    ok = (base != nil && result == nil && err != nil);
                    retainedIntact = [before isEqualToArray:scalarSignature(base)];
                } else if ([filename containsString:@"unknown_opcode"] ||
                    [filename containsString:@"field_mask"]) {
                    NSDictionary *result =
                        [DalaBinaryProtocol applyPatches:data toTree:@{} error:&err];
                    ok = (result == nil && err != nil);
                } else {
                    NSDictionary *tree = [DalaBinaryProtocol decodeFullTree:data error:&err];
                    ok = (tree == nil && err != nil);
                }
                if (!ok) {
                    NSLog(@"[%@] malformed vector was accepted", filename);
                    return 1;
                }
                if (!retainedIntact) {
                    NSLog(@"[%@] failed patch mutated retained tree", filename);
                    return 1;
                }
                NSString *expectedErrorKind = expected[@"error_kind"];
                if (isStructuredScalarErrorKind(expectedErrorKind)) {
                    NSString *actualKind = protocolErrorKind(err);
                    if (![expectedErrorKind isEqualToString:actualKind]) {
                        NSLog(@"[%@] error kind mismatch: expected %@ got %@",
                              filename, expectedErrorKind, actualKind);
                        return 1;
                    }
                }
            } else {
                NSLog(@"[%@] unknown expected message %@", filename, message);
                return 1;
            }

            if (ok) passed++;
        }

        // Rapid-update convergence / generation ordering / transactional failure.
        NSData *baseData = [NSData dataWithContentsOfFile:
            [dir stringByAppendingPathComponent:@"patch_ops_base_v5.bin"]];
        NSData *patchData = [NSData dataWithContentsOfFile:
            [dir stringByAppendingPathComponent:@"patch_ops_v5.bin"]];
        NSError *seqErr = nil;
        NSDictionary *seqBase = [DalaBinaryProtocol decodeFullTree:baseData error:&seqErr];
        NSDictionary *seqPatched = [DalaBinaryProtocol applyPatches:patchData
                                                              toTree:seqBase
                                                               error:&seqErr];
        if (!seqPatched) { NSLog(@"sequence base apply failed: %@", seqErr); return 1; }
        NSDictionary *seqNext = [DalaBinaryProtocol applyPatches:makeEmptyPatchFrame(9)
                                                           toTree:seqPatched
                                                            error:&seqErr];
        if (!seqNext || ![seqNext[@"generation"] isEqual:@9]) {
            NSLog(@"sequence rapid update failed: %@", seqErr);
            return 1;
        }
        NSDictionary *seqStale = [DalaBinaryProtocol applyPatches:makeEmptyPatchFrame(8)
                                                            toTree:seqNext
                                                             error:&seqErr];
        if (seqStale || !seqErr) {
            NSLog(@"sequence stale generation was accepted");
            return 1;
        }
        NSData *truncated = [patchData subdataWithRange:NSMakeRange(0, patchData.length / 2)];
        seqErr = nil;
        NSDictionary *seqFailed = [DalaBinaryProtocol applyPatches:truncated
                                                             toTree:seqNext
                                                              error:&seqErr];
        if (seqFailed || !seqErr || ![seqNext[@"generation"] isEqual:@9]) {
            NSLog(@"sequence failed patch corrupted state");
            return 1;
        }

        runScalarDecoderTests(dir);

        printf("objc protocol harness: %lu/%lu vectors passed; sequence and scalar checks passed\n",
               (unsigned long)passed, (unsigned long)binFiles.count);
        return 0;
    }
}
