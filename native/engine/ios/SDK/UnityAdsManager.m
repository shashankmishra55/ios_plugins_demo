//
//  UnityAdsManager.m
//

#import "UnityAdsManager.h"
#import "BridgeRouter.h"
#import <UnityAds/UnityAds.h>

@interface UnityAdsManager () <UnityAdsInitializationDelegate,
                                UnityAdsLoadDelegate,
                                UnityAdsShowDelegate>
@property (nonatomic, copy, nullable) NSString *gameId;
@property (nonatomic, assign) BOOL initialized;
@end

@implementation UnityAdsManager

+ (instancetype)shared {
    static UnityAdsManager *s_instance = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s_instance = [UnityAdsManager new]; });
    return s_instance;
}

- (void)handle:(NSString *)action payload:(NSDictionary *)payload {
    if      ([action isEqualToString:@"unityads.init"]) [self initWithPayload:payload];
    else if ([action isEqualToString:@"unityads.load"]) [self loadPlacement:payload[@"placementId"]];
    else if ([action isEqualToString:@"unityads.show"]) [self showPlacement:payload[@"placementId"]];
    else NSLog(@"[UnityAdsManager] Unknown action: %@", action);
}

- (void)initWithPayload:(NSDictionary *)payload {
    if (self.initialized) {
        [[BridgeRouter shared] sendToJS:@"unityads.onInit"
                                payload:@"{\"ok\":true,\"alreadyInitialized\":true}"];
        return;
    }
    self.gameId = payload[@"gameId"];
    BOOL testMode = [payload[@"testMode"] boolValue];

    if (!self.gameId.length) {
        [[BridgeRouter shared] sendToJS:@"unityads.onInitFailed"
                                payload:@"{\"error\":\"missing_gameId\"}"];
        return;
    }

    [UnityAds initialize:self.gameId testMode:testMode initializationDelegate:self];
}

- (void)loadPlacement:(NSString *)placementId {
    if (!placementId.length) return;
    [UnityAds load:placementId loadDelegate:self];
}

- (void)showPlacement:(NSString *)placementId {
    if (!placementId.length) return;
    UIViewController *rvc = [self rootViewController];
    if (!rvc) return;
    [UnityAds show:rvc placementId:placementId showDelegate:self];
}

#pragma mark - UnityAdsInitializationDelegate

- (void)initializationComplete {
    self.initialized = YES;
    [[BridgeRouter shared] sendToJS:@"unityads.onInit" payload:@"{\"ok\":true}"];
}

- (void)initializationFailed:(UnityAdsInitializationError)error
                  withMessage:(NSString *)message {
    NSString *json = [BridgeRouter jsonStringFromDict:@{
        @"errorCode": @(error),
        @"message":   message ?: @""
    }];
    [[BridgeRouter shared] sendToJS:@"unityads.onInitFailed" payload:json];
}

#pragma mark - UnityAdsLoadDelegate

- (void)unityAdsAdLoaded:(NSString *)placementId {
    NSString *json = [BridgeRouter jsonStringFromDict:@{ @"placementId": placementId ?: @"" }];
    [[BridgeRouter shared] sendToJS:@"unityads.onLoaded" payload:json];
}

- (void)unityAdsAdFailedToLoad:(NSString *)placementId
                     withError:(UnityAdsLoadError)error
                   withMessage:(NSString *)message {
    NSString *json = [BridgeRouter jsonStringFromDict:@{
        @"placementId": placementId ?: @"",
        @"errorCode":   @(error),
        @"message":     message ?: @""
    }];
    [[BridgeRouter shared] sendToJS:@"unityads.onLoadFailed" payload:json];
}

#pragma mark - UnityAdsShowDelegate

- (void)unityAdsShowComplete:(NSString *)placementId
             withFinishState:(UnityAdsShowCompletionState)state {
    NSString *result = (state == kUnityShowCompletionStateCompleted) ? @"completed" : @"skipped";
    NSString *json = [BridgeRouter jsonStringFromDict:@{
        @"placementId": placementId ?: @"",
        @"result":      result
    }];
    [[BridgeRouter shared] sendToJS:@"unityads.onShowComplete" payload:json];
}

- (void)unityAdsShowFailed:(NSString *)placementId
                 withError:(UnityAdsShowError)error
               withMessage:(NSString *)message {
    NSString *json = [BridgeRouter jsonStringFromDict:@{
        @"placementId": placementId ?: @"",
        @"errorCode":   @(error),
        @"message":     message ?: @""
    }];
    [[BridgeRouter shared] sendToJS:@"unityads.onShowFailed" payload:json];
}

- (void)unityAdsShowStart:(NSString *)placementId {
    NSString *json = [BridgeRouter jsonStringFromDict:@{ @"placementId": placementId ?: @"" }];
    [[BridgeRouter shared] sendToJS:@"unityads.onShowStart" payload:json];
}

- (void)unityAdsShowClick:(NSString *)placementId {
    NSString *json = [BridgeRouter jsonStringFromDict:@{ @"placementId": placementId ?: @"" }];
    [[BridgeRouter shared] sendToJS:@"unityads.onShowClick" payload:json];
}

#pragma mark - Helpers

- (UIViewController *)rootViewController {
    UIWindow *window = nil;
    if (@available(iOS 13.0, *)) {
        for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive) {
                window = scene.windows.firstObject;
                break;
            }
        }
    }
    if (!window) window = [UIApplication sharedApplication].keyWindow;
    return window.rootViewController;
}

@end
