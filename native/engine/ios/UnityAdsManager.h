//
//  UnityAdsManager.h
//  Wraps the standalone UnityAds SDK (separate from AdMob mediation).
//

#import <Foundation/Foundation.h>
#import <UnityAds/UnityAds.h>
NS_ASSUME_NONNULL_BEGIN

@interface UnityAdsManager : NSObject

+ (instancetype)shared;
- (void)handle:(NSString *)action payload:(nullable NSDictionary *)payload;

@end

NS_ASSUME_NONNULL_END
