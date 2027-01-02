// DalaBinaryProtocol.h — pure Foundation binary protocol v5 decoder/applier.
// No UIKit/SwiftUI dependency so golden vectors can run in a host harness.

#import <Foundation/Foundation.h>
#import "DalaScalar.h"

NS_ASSUME_NONNULL_BEGIN

extern NSErrorDomain const DalaBinaryProtocolErrorDomain;
/// Structured error kind string stored in NSError.userInfo for protocol validation failures.
extern NSErrorUserInfoKey const DalaBinaryProtocolErrorKindKey;

@interface DalaBinaryProtocol : NSObject

/// Decode a v5 full-tree payload into a nested mutable tree dictionary:
/// @{@"id": @(uint64), @"kind": @(uint8), @"layout_hash": @(uint64),
///   @"props": @{ @(tag): value }, @"children": NSArray<node dict>}
+ (nullable NSDictionary *)decodeFullTree:(NSData *)data
                                    error:(NSError * _Nullable * _Nullable)error;

/// Apply a v5 patch frame to a tree dictionary and return the new tree.
+ (nullable NSDictionary *)applyPatches:(NSData *)data
                                 toTree:(NSDictionary *)tree
                                  error:(NSError * _Nullable * _Nullable)error;

/// Parse a patch frame into an array of operation summary dictionaries.
+ (nullable NSArray<NSDictionary *> *)decodePatchFrame:(NSData *)data
                                                error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
