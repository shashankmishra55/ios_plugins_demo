//
//  BridgeRouter.h
//  Cocos Creator 3.8.8 — uses native.reflection (JS→Native) + ScriptEngine evalString (Native→JS)
//
//  This class exposes static methods that the JS layer calls via:
//      native.reflection.callStaticMethod(
//          'BridgeRouter',           // class name
//          'handle:payload:',        // selector
//          action, jsonPayloadString // arguments
//      );
//
//  Native code sends events to JS by calling [BridgeRouter sendToJSEvent:payload:],
//  which uses ScriptEngine evalString under the hood.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface BridgeRouter : NSObject

/// Reflection entrypoint — JS calls this via native.reflection.callStaticMethod.
/// Returns a JSON-string response for synchronous queries (or empty string if void).
+ (NSString *)handle:(NSString *)action payload:(NSString *)payloadJSON;

/// Send an event to JS. The JS layer must have a global dispatcher named
/// `__nativeBridge.dispatch(action, payload)` for this to work. Our facade installs it.
+ (void)sendToJSEvent:(NSString *)action payload:(nullable NSString *)payload;

/// JSON helpers — used by manager classes when building outbound payloads.
+ (NSString *)jsonStringFromDict:(NSDictionary *)dict;
+ (NSDictionary *)dictFromJSONString:(nullable NSString *)json;

@end

NS_ASSUME_NONNULL_END
