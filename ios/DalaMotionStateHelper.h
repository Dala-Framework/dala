#import <Foundation/Foundation.h>
@interface DalaMotionStateHelper : NSObject
+ (int64_t)unixMsNow;
+ (NSDictionary *)sampleWithAx:(double)ax ay:(double)ay az:(double)az gx:(double)gx gy:(double)gy gz:(double)gz timestampMs:(int64_t)timestampMs wantAccel:(BOOL)wantAccel wantGyro:(BOOL)wantGyro;
@end
