//
//  FirebaseManager.m
//

#import "FirebaseManager.h"
#import "BridgeRouter.h"

#import <FirebaseCore/FirebaseCore.h>
#import <FirebaseAnalytics/FirebaseAnalytics.h>
#import <FirebaseCrashlytics/FirebaseCrashlytics.h>
#import <FirebaseMessaging/FirebaseMessaging.h>
#import <UserNotifications/UserNotifications.h>
@interface FirebaseManager () <UNUserNotificationCenterDelegate, FIRMessagingDelegate>
@property (nonatomic, assign) BOOL bootstrapped;
@end

@implementation FirebaseManager

+ (instancetype)shared {
    static FirebaseManager *s_instance = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s_instance = [FirebaseManager new]; });
    return s_instance;
}

#pragma mark - Bootstrap (called from AppController)

- (void)bootstrapWithApplication:(UIApplication *)application {
    if (self.bootstrapped) return;
    self.bootstrapped = YES;

    // Configure Firebase. Reads GoogleService-Info.plist from main bundle.
    [FIRApp configure];

    // Crashlytics: enable collection (defaults to YES, but explicit is safer).
    [[FIRCrashlytics crashlytics] setCrashlyticsCollectionEnabled:YES];

    // Analytics: enable.
    [FIRAnalytics setAnalyticsCollectionEnabled:YES];

    // ===== Push Notifications setup =====
    [UNUserNotificationCenter currentNotificationCenter].delegate = self;
    [FIRMessaging messaging].delegate = self;

    UNAuthorizationOptions options =
        UNAuthorizationOptionAlert |
        UNAuthorizationOptionSound |
        UNAuthorizationOptionBadge;

    [[UNUserNotificationCenter currentNotificationCenter]
        requestAuthorizationWithOptions:options
                      completionHandler:^(BOOL granted, NSError * _Nullable error) {
        NSLog(@"[Firebase] Push authorization granted=%d error=%@", granted, error);
        dispatch_async(dispatch_get_main_queue(), ^{
            [application registerForRemoteNotifications];
        });
    }];
}

#pragma mark - Action Dispatch

- (void)handle:(NSString *)action payload:(NSDictionary *)payload {
    if      ([action isEqualToString:@"firebase.logEvent"])         [self logEvent:payload];
    else if ([action isEqualToString:@"firebase.setUserProperty"])  [self setUserProperty:payload];
    else if ([action isEqualToString:@"firebase.setUserId"])        [self setUserId:payload];
    else if ([action isEqualToString:@"firebase.recordError"])      [self recordError:payload];
    else if ([action isEqualToString:@"firebase.crashlyticsLog"])   [self crashlyticsLog:payload];
    else if ([action isEqualToString:@"firebase.setCustomKey"])     [self setCustomKey:payload];
    else if ([action isEqualToString:@"firebase.testCrash"])        [self forceCrash];
    else if ([action isEqualToString:@"firebase.subscribeTopic"])   [self subscribeTopic:payload];
    else if ([action isEqualToString:@"firebase.unsubscribeTopic"]) [self unsubscribeTopic:payload];
    else if ([action isEqualToString:@"firebase.getFCMToken"])      [self getFCMToken];
    else NSLog(@"[FirebaseManager] Unknown action: %@", action);
}

#pragma mark - Analytics

- (void)logEvent:(NSDictionary *)payload {
    NSString *name = payload[@"name"];
    NSDictionary *params = payload[@"params"] ?: @{};
    if (!name.length) return;
    [FIRAnalytics logEventWithName:name parameters:params];
}

- (void)setUserProperty:(NSDictionary *)payload {
    NSString *name  = payload[@"name"];
    NSString *value = payload[@"value"];
    if (!name.length) return;
    [FIRAnalytics setUserPropertyString:value forName:name];
}

- (void)setUserId:(NSDictionary *)payload {
    NSString *userId = payload[@"userId"];
    [FIRAnalytics setUserID:userId];
    [[FIRCrashlytics crashlytics] setUserID:userId ?: @""];
}

#pragma mark - Crashlytics

- (void)recordError:(NSDictionary *)payload {
    NSString *domain  = payload[@"domain"]  ?: @"AppError";
    NSInteger code    = [payload[@"code"] integerValue];
    NSString *message = payload[@"message"] ?: @"Unknown error";
    NSDictionary *userInfo = payload[@"userInfo"] ?: @{};

    NSMutableDictionary *info = [userInfo mutableCopy];
    info[NSLocalizedDescriptionKey] = message;

    NSError *err = [NSError errorWithDomain:domain code:code userInfo:info];
    [[FIRCrashlytics crashlytics] recordError:err];
}

- (void)crashlyticsLog:(NSDictionary *)payload {
    NSString *message = payload[@"message"];
    if (message.length) {
        [[FIRCrashlytics crashlytics] log:message];
    }
}

- (void)setCustomKey:(NSDictionary *)payload {
    NSString *key = payload[@"key"];
    id value = payload[@"value"];
    if (!key.length || !value) return;

    if ([value isKindOfClass:[NSNumber class]]) {
        [[FIRCrashlytics crashlytics] setCustomValue:value forKey:key];
    } else {
        [[FIRCrashlytics crashlytics] setCustomValue:[NSString stringWithFormat:@"%@", value] forKey:key];
    }
}

- (void)forceCrash {
    // Used during integration testing to verify Crashlytics is reporting.
    @[][1];
}

#pragma mark - Messaging (FCM)

- (void)subscribeTopic:(NSDictionary *)payload {
    NSString *topic = payload[@"topic"];
    if (topic.length) {
        [[FIRMessaging messaging] subscribeToTopic:topic completion:^(NSError * _Nullable error) {
            NSString *json = [BridgeRouter jsonStringFromDict:@{
                @"topic":   topic,
                @"success": @(error == nil),
                @"error":   error.localizedDescription ?: @""
            }];
            [BridgeRouter sendToJSEvent:@"firebase.onTopicSubscribed" payload:json];
        }];
    }
}

- (void)unsubscribeTopic:(NSDictionary *)payload {
    NSString *topic = payload[@"topic"];
    if (topic.length) {
        [[FIRMessaging messaging] unsubscribeFromTopic:topic completion:^(NSError * _Nullable error) {
            NSString *json = [BridgeRouter jsonStringFromDict:@{
                @"topic":   topic,
                @"success": @(error == nil),
                @"error":   error.localizedDescription ?: @""
            }];
            [BridgeRouter sendToJSEvent:@"firebase.onTopicUnsubscribed" payload:json];
        }];
    }
}

- (void)getFCMToken {
    [[FIRMessaging messaging] tokenWithCompletion:^(NSString * _Nullable token, NSError * _Nullable error) {
        NSString *json = [BridgeRouter jsonStringFromDict:@{
            @"token": token ?: @"",
            @"error": error.localizedDescription ?: @""
        }];
        [BridgeRouter sendToJSEvent:@"firebase.onFCMToken" payload:json];
    }];
}

#pragma mark - FIRMessagingDelegate

- (void)messaging:(FIRMessaging *)messaging didReceiveRegistrationToken:(NSString *)fcmToken {
    NSString *json = [BridgeRouter jsonStringFromDict:@{ @"token": fcmToken ?: @"" }];
    [BridgeRouter sendToJSEvent:@"firebase.onFCMTokenRefresh" payload:json];
}

#pragma mark - UNUserNotificationCenterDelegate

// Notification arrived while app is in foreground
- (void)userNotificationCenter:(UNUserNotificationCenter *)center
       willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler {

    NSDictionary *userInfo = notification.request.content.userInfo;
    [self forwardNotification:userInfo action:@"firebase.onNotificationReceived"];

    // Show banner + sound while in foreground
    if (@available(iOS 14.0, *)) {
        completionHandler(UNNotificationPresentationOptionBanner |
                          UNNotificationPresentationOptionSound |
                          UNNotificationPresentationOptionBadge);
    } else {
        completionHandler(UNNotificationPresentationOptionAlert |
                          UNNotificationPresentationOptionSound |
                          UNNotificationPresentationOptionBadge);
    }
}

// User tapped on a notification
- (void)userNotificationCenter:(UNUserNotificationCenter *)center
didReceiveNotificationResponse:(UNNotificationResponse *)response
         withCompletionHandler:(void (^)(void))completionHandler {

    NSDictionary *userInfo = response.notification.request.content.userInfo;
    [self forwardNotification:userInfo action:@"firebase.onNotificationOpened"];
    completionHandler();
}

- (void)forwardNotification:(NSDictionary *)userInfo action:(NSString *)action {
    NSError *err = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:userInfo options:0 error:&err];
    NSString *json = data
        ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
        : @"{}";
    [BridgeRouter sendToJSEvent:action payload:json];
}

@end
