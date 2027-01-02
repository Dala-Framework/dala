#import <Foundation/Foundation.h>
@interface DalaNfcPayloadHelper : NSObject
+ (NSString *)stringFromPayloadData:(NSData *)data;
+ (BOOL)isUserCancellationErrorDomain:(NSString *)domain code:(NSInteger)code;
@end
