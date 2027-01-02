#import "DalaMotionStateHelper.h"
@implementation DalaMotionStateHelper
+ (int64_t)unixMsNow { return (int64_t)([[NSDate date] timeIntervalSince1970] * 1000.0); }
+ (NSDictionary *)sampleWithAx:(double)ax ay:(double)ay az:(double)az gx:(double)gx gy:(double)gy gz:(double)gz timestampMs:(int64_t)timestampMs wantAccel:(BOOL)wantAccel wantGyro:(BOOL)wantGyro {
    return @{@"accel": @{@"x": wantAccel?@(ax):@0, @"y": wantAccel?@(ay):@0, @"z": wantAccel?@(az):@0},
             @"gyro": @{@"x": wantGyro?@(gx):@0, @"y": wantGyro?@(gy):@0, @"z": wantGyro?@(gz):@0},
             @"timestamp": @(timestampMs)};
}
@end
