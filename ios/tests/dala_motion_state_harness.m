#import <Foundation/Foundation.h>
#import "../DalaMotionStateHelper.h"
static void check(BOOL c, NSString *m){ if(!c){NSLog(@"FAIL: %@",m); exit(1);} }
int main(void){@autoreleasepool{
    NSDictionary *s = [DalaMotionStateHelper sampleWithAx:1 ay:2 az:3 gx:4 gy:5 gz:6 timestampMs:123 wantAccel:YES wantGyro:NO];
    check([s[@"accel"][@"x"] doubleValue]==1, @"ax");
    check([s[@"gyro"][@"x"] doubleValue]==0, @"gyro zeroed");
    check([s[@"timestamp"] longLongValue]==123, @"ts");
    NSDictionary *s2 = [DalaMotionStateHelper sampleWithAx:1 ay:2 az:3 gx:4 gy:5 gz:6 timestampMs:456 wantAccel:NO wantGyro:YES];
    check([s2[@"accel"][@"x"] doubleValue]==0, @"accel zeroed");
    check([s2[@"gyro"][@"z"] doubleValue]==6, @"gz");
    check([DalaMotionStateHelper unixMsNow] > 0, @"unix ms");
    printf("ios motion state harness: passed\n");
    return 0;
}}
