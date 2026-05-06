//
//  BridgeRouter.mm
//  Cocos Creator 3.8.8
//
//  IMPORTANT: This file MUST be named BridgeRouter.mm (not .m) because it includes
//  the C++ ScriptEngine header for evalString.
//

#import "BridgeRouter.h"
#import "AdMobManager.h"
#import "UnityAdsManager.h"
#import "FirebaseManager.h"

// Cocos C++ ScriptEngine — for evalString to push events back to JS.
// The header path may differ slightly between Cocos versions; if this fails,
// search for "ScriptEngine.h" in your engine source.
#import "cocos/bindings/jswrapper/SeApi.h"

@implementation BridgeRouter

#pragma mark - Reflection Entrypoint (JS → Native)

+ (NSString *)handle:(NSString *)action payload:(NSString *)payloadJSON {
    if (action.length == 0) return @"";

    NSDictionary *payload = [self dictFromJSONString:payloadJSON];

    // Dispatch on main thread — ad SDKs require UI-thread calls.
    // We dispatch async because reflection callers don't typically wait on the result.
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

    // Reflection requires a return value (NSString). Empty string = success-no-data.
    return @"";
}

#pragma mark - Send Events to JS

+ (void)sendToJSEvent:(NSString *)action payload:(NSString *)payload {
    if (action.length == 0) return;

    // Build the JS expression to evaluate. We call a global dispatcher that the
    // facade installs — `__nativeBridge.dispatch(action, payload)`.
    //
    // Both action and payload need to be JS-string-escaped to prevent injection
    // and to handle quotes/backslashes/newlines in payload JSON.
    NSString *escapedAction  = [self jsStringEscape:action];
    NSString *escapedPayload = [self jsStringEscape:(payload ?: @"")];

    NSString *script = [NSString stringWithFormat:
        @"if (typeof __nativeBridge !== 'undefined' && __nativeBridge.dispatch) {"
         "  __nativeBridge.dispatch(\"%@\", \"%@\");"
         "} else {"
         "  console.warn('[NativeBridge] Dispatcher not installed, dropped event:', \"%@\");"
         "}",
        escapedAction, escapedPayload, escapedAction];

    // ScriptEngine eval must run on the script thread. The ScriptEngine API
    // already handles thread routing internally for evalString.
    se::ScriptEngine *engine = se::ScriptEngine::getInstance();
    if (!engine) {
        NSLog(@"[BridgeRouter] ScriptEngine not available — dropping event '%@'", action);
        return;
    }
    engine->evalString([script UTF8String]);
}

#pragma mark - JSON Helpers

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

+ (NSDictionary *)dictFromJSONString:(NSString *)json {
    if (!json.length) return @{};
    NSError *err = nil;
    NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if (err || ![dict isKindOfClass:[NSDictionary class]]) {
        NSLog(@"[BridgeRouter] JSON parse error: %@ (input: %@)", err, json);
        return @{};
    }
    return dict;
}

#pragma mark - JS String Escaping

/// Escape a string for safe inclusion inside a JS double-quoted string literal.
/// Handles: backslash, double-quote, newline, carriage return, tab, and U+2028/U+2029
/// (which break JS even inside string literals if unescaped).
+ (NSString *)jsStringEscape:(NSString *)input {
    if (!input) return @"";
    NSMutableString *out = [NSMutableString stringWithCapacity:input.length];
    NSUInteger len = input.length;
    for (NSUInteger i = 0; i < len; i++) {
        unichar c = [input characterAtIndex:i];
        switch (c) {
            case '\\': [out appendString:@"\\\\"]; break;
            case '"':  [out appendString:@"\\\""]; break;
            case '\n': [out appendString:@"\\n"];  break;
            case '\r': [out appendString:@"\\r"];  break;
            case '\t': [out appendString:@"\\t"];  break;
            case 0x2028: [out appendString:@"\\u2028"]; break;
            case 0x2029: [out appendString:@"\\u2029"]; break;
            default:
                if (c < 0x20) {
                    [out appendFormat:@"\\u%04x", (unsigned int)c];
                } else {
                    [out appendFormat:@"%C", c];
                }
                break;
        }
    }
    return out;
}

@end
