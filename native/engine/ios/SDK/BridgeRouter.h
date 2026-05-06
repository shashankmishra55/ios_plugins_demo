//
//  BridgeRouter.h
//  Routes JsbBridge messages from TypeScript to the appropriate native manager.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface BridgeRouter : NSObject

+ (instancetype)shared;

/// Call once from AppController didFinishLaunchingWithOptions, after engine init.
- (void)setup;

/// Send a message back to the TS layer. Payload should be a JSON string or nil.
- (void)sendToJS:(NSString *)action payload:(nullable NSString *)payload;

/// Helper: build a JSON string from a dictionary.
+ (NSString *)jsonStringFromDict:(NSDictionary *)dict;

@end

NS_ASSUME_NONNULL_END
