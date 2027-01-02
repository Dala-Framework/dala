// Host-runnable Objective-C tests for BLE state helper.
#import <Foundation/Foundation.h>
#import "../DalaBleStateHelper.h"

static void check(BOOL cond, NSString *msg) {
    if (!cond) { NSLog(@"FAIL: %@", msg); exit(1); }
}

int main(void) {
    @autoreleasepool {
        check([DalaBleStateHelper isValidDeviceIdentifier:@"AA:BB:CC:DD:EE:FF"], @"valid device id");
        check(![DalaBleStateHelper isValidDeviceIdentifier:@""], @"empty id");
        check(![DalaBleStateHelper isValidDeviceIdentifier:nil], @"nil id");
        check(![DalaBleStateHelper isValidDeviceIdentifier:@"a"], @"short id");

        check([DalaBleStateHelper isValidUUIDString:@"0000180D-0000-1000-8000-00805F9B34FB"], @"valid uuid");
        check(![DalaBleStateHelper isValidUUIDString:@"bad"], @"invalid uuid");
        check(![DalaBleStateHelper isValidUUIDString:nil], @"nil uuid");

        check([[DalaBleStateHelper adapterStateStringForCBState:5] isEqualToString:@"powered_on"], @"powered on");
        check([[DalaBleStateHelper adapterStateStringForCBState:4] isEqualToString:@"powered_off"], @"powered off");
        check([[DalaBleStateHelper adapterStateStringForCBState:3] isEqualToString:@"unauthorized"], @"unauthorized");
        check([[DalaBleStateHelper adapterStateStringForCBState:2] isEqualToString:@"unsupported"], @"unsupported");
        check([[DalaBleStateHelper adapterStateStringForCBState:1] isEqualToString:@"resetting"], @"resetting");
        check([[DalaBleStateHelper adapterStateStringForCBState:0] isEqualToString:@"unknown"], @"unknown");

        check([DalaBleStateHelper shouldStopScanForGeneration:2 timeoutGeneration:2], @"same generation stops");
        check(![DalaBleStateHelper shouldStopScanForGeneration:3 timeoutGeneration:2], @"old generation ignored");
        printf("ios ble state harness: passed\n");
        return 0;
    }
}
