//
//  BridgeRouter.m
//

#import "BridgeRouter.h"
#import "AdMobManager.h"
#import "UnityAdsManager.h"
#import "FirebaseManager.h"

// Cocos JsbBridge — the import path is provided by the Cocos engine sources.
// In Cocos Creator 3.8.x the header is JsbBridge.h.
#import "JsbBridge.h"

@interface BridgeRouter () <JsbBridgeDelegate>
@end

@implementation BridgeRouter

+ (instancetype)shared {
    static BridgeRouter *s_instance = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s_instance = [BridgeRouter new]; });
    return s_instance;
}

- (void)setup {
    [[JsbBridge sharedInstance] setCallback:self];
    NSLog(@"[BridgeRouter] Ready");
}

#pragma mark - JsbBridgeDelegate

// This is the entry point for ALL messages from the TS layer.
// arg0 = action name (e.g. "admob.showRewarded")
// arg1 = JSON-encoded payload string (may be empty)
- (void)onScript:(NSString *)action arg1:(NSString *)payloadJSON {
    NSDictionary *payload = nil;
    if (payloadJSON.length > 0) {
        NSError *err = nil;
        NSData *data = [payloadJSON dataUsingEncoding:NSUTF8StringEncoding];
        payload = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
        if (err) {
            NSLog(@"[BridgeRouter] JSON parse error for action '%@': %@", action, err);
            payload = @{};
        }
    }

    // Always dispatch SDK calls on the main thread — most ad SDKs require this.
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([action hasPrefix:@"admob."]) {
            [[AdMobManager shared] handle:action payload:payload];
        } else if ([action hasPrefix:@"unityads."]) {
            [[UnityAdsManager shared] handle:action payload:payload];
        } else if ([action hasPrefix:@"firebase."]) {
            [[FirebaseManager shared] handle:action payload:payload];
        } else {
            NSLog(@"[BridgeRouter] Unhandled action: %@", action);
        }
    });
}

#pragma mark - Send to JS

- (void)sendToJS:(NSString *)action payload:(NSString *)payload {
    // JsbBridge can be invoked from any thread; the JS callback is dispatched
    // onto the script thread internally.
    [[JsbBridge sharedInstance] sendToScript:action arg1:(payload ?: @"")];
}

+ (NSString *)jsonStringFromDict:(NSDictionary *)dict {
    if (!dict) return @"{}";
    NSError *err = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:dict options:0 error:&err];
    if (err || !data) {
        NSLog(@"[BridgeRouter] JSON encode error: %@", err);
        return @"{}";
    }
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

@end
