//
//  FirebaseManager.h
//  Wraps Firebase Analytics + Crashlytics + Messaging.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface FirebaseManager : NSObject

+ (instancetype)shared;

/// Call once from AppController didFinishLaunchingWithOptions.
/// This handles FIRApp.configure, Crashlytics, and Push setup.
- (void)bootstrapWithApplication:(UIApplication *)application;

- (void)handle:(NSString *)action payload:(nullable NSDictionary *)payload;

@end

NS_ASSUME_NONNULL_END
