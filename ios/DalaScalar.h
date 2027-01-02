// DalaScalar.h — Foundation-only typed scalar for protocol tag 25.

#import <Foundation/Foundation.h>
#import "DalaProtocol.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, DalaScalarKind) {
    DalaScalarKindString = DALA_SCALAR_MARKER_STRING,
    DalaScalarKindBool = DALA_SCALAR_MARKER_BOOL,
    DalaScalarKindInt64 = DALA_SCALAR_MARKER_INT64,
    DalaScalarKindFloat64 = DALA_SCALAR_MARKER_FLOAT64,
};

/// Immutable typed value decoded from property tag 25 (`value` / `selected_value`).
@interface DalaScalar : NSObject <NSCopying>

@property (nonatomic, readonly) DalaScalarKind kind;
@property (nonatomic, readonly) uint8_t marker;
@property (nonatomic, readonly, copy) NSString *kindName;

+ (instancetype)scalarWithString:(NSString *)value;
+ (instancetype)scalarWithBool:(BOOL)value;
+ (instancetype)scalarWithInt64:(int64_t)value;
/// Returns nil when `value` is NaN or infinite.
+ (nullable instancetype)scalarWithFloat64:(double)value;

- (BOOL)isString;
- (BOOL)isBool;
- (BOOL)isInt64;
- (BOOL)isFloat64;

/// Typed accessors. Each returns the fallback when the scalar kind does not match.
- (nullable NSString *)asString;
- (BOOL)asBoolWithDefault:(BOOL)fallback;
- (int64_t)asInt64WithDefault:(int64_t)fallback;
- (double)asDoubleWithDefault:(double)fallback;

@end

NS_ASSUME_NONNULL_END
