#import "DalaBleStateHelper.h"

@implementation DalaBleStateHelper

+ (BOOL)isValidDeviceIdentifier:(nullable NSString *)identifier {
    if (![identifier isKindOfClass:[NSString class]]) return NO;
    NSString *trimmed = [identifier stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return trimmed.length >= 4 && trimmed.length <= 128;
}

+ (BOOL)isValidUUIDString:(nullable NSString *)uuidString {
    if (![uuidString isKindOfClass:[NSString class]]) return NO;
    return [[NSUUID alloc] initWithUUIDString:uuidString] != nil;
}

+ (NSString *)adapterStateStringForCBState:(NSInteger)state {
    // CBManagerState values: unknown=0, resetting=1, unsupported=2, unauthorized=3, poweredOff=4, poweredOn=5
    switch (state) {
        case 5: return @"powered_on";
        case 4: return @"powered_off";
        case 3: return @"unauthorized";
        case 2: return @"unsupported";
        case 1: return @"resetting";
        case 0:
        default: return @"unknown";
    }
}

+ (BOOL)shouldStopScanForGeneration:(long long)activeGeneration timeoutGeneration:(long long)timeoutGeneration {
    return activeGeneration == timeoutGeneration;
}

@end
