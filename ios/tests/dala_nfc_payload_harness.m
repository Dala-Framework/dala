#import <Foundation/Foundation.h>
#import "../DalaNfcPayloadHelper.h"
static void check(BOOL c, NSString *m){ if(!c){NSLog(@"FAIL: %@",m); exit(1);} }
int main(void){@autoreleasepool{
    check([[DalaNfcPayloadHelper stringFromPayloadData:[@"hello" dataUsingEncoding:NSUTF8StringEncoding]] isEqualToString:@"hello"], @"utf8");
    check([[DalaNfcPayloadHelper stringFromPayloadData:[NSData data]] isEqualToString:@""], @"empty");
    check([[DalaNfcPayloadHelper stringFromPayloadData:nil] isEqualToString:@""], @"nil");
    unsigned char bad[] = {0xff, 0xfe};
    NSString *hex = [DalaNfcPayloadHelper stringFromPayloadData:[NSData dataWithBytes:bad length:2]];
    check(hex.length > 0, @"hex fallback");
    check([DalaNfcPayloadHelper isUserCancellationErrorDomain:@"NFCError" code:200], @"cancel");
    check(![DalaNfcPayloadHelper isUserCancellationErrorDomain:@"NFCError" code:201], @"not cancel");
    printf("ios nfc payload harness: passed\n");
    return 0;
}}
