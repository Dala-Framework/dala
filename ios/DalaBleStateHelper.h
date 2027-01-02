// Pure helper for BLE scan state decisions (Foundation-only, host-testable).
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DalaBleStateHelper : NSObject
+ (BOOL)isValidDeviceIdentifier:(nullable NSString *)identifier;
+ (BOOL)isValidUUIDString:(nullable NSString *)uuidString;
+ (NSString *)adapterStateStringForCBState:(NSInteger)state;
+ (BOOL)shouldStopScanForGeneration:(long long)activeGeneration timeoutGeneration:(long long)timeoutGeneration;
@end

NS_ASSUME_NONNULL_END
