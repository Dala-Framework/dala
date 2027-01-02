#import "DalaNfcPayloadHelper.h"
@implementation DalaNfcPayloadHelper
+ (NSString *)stringFromPayloadData:(NSData *)data {
    if (data == nil || data.length == 0) return @"";
    NSString *utf8 = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (utf8) return utf8;
    const unsigned char *bytes = (const unsigned char *)data.bytes;
    NSMutableString *hex = [NSMutableString stringWithCapacity:data.length * 2];
    for (NSUInteger i = 0; i < data.length; i++) [hex appendFormat:@"%02x", bytes[i]];
    return hex;
}
+ (BOOL)isUserCancellationErrorDomain:(NSString *)domain code:(NSInteger)code {
    // NFCErrorDomain == "NFCError", user-cancel code is 200 on iOS.
    return [domain isEqualToString:@"NFCError"] && code == 200;
}
@end
