//
//  AdMobManager.h
//  Wraps Google Mobile Ads SDK + AppLovin / InMobi / Meta / DT Exchange / Unity mediations.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface AdMobManager : NSObject

+ (instancetype)shared;
- (void)handle:(NSString *)action payload:(nullable NSDictionary *)payload;

@end

NS_ASSUME_NONNULL_END
