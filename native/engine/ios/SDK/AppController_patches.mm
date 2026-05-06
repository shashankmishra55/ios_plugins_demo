//
//  AppController.mm — patches
//  Cocos generates this file. After your first build, add the snippets below
//  to the relevant methods.
//

// ===== ADD THESE IMPORTS AT THE TOP =====

#import "BridgeRouter.h"
#import "FirebaseManager.h"
@import FirebaseMessaging;


// ===== INSIDE didFinishLaunchingWithOptions =====
// AFTER the Cocos engine is initialized (look for `_application->start()` or
// similar; place these calls AFTER that line):

[[FirebaseManager shared] bootstrapWithApplication:application];
[[BridgeRouter shared] setup];


// ===== ADD THESE METHODS TO THE @implementation AppController BLOCK =====

- (void)application:(UIApplication *)application
    didRegisterForRemoteNotificationsWithDeviceToken:(NSData *)deviceToken {
    // Forward APNs token to Firebase Messaging.
    [FIRMessaging messaging].APNSToken = deviceToken;
}

- (void)application:(UIApplication *)application
    didFailToRegisterForRemoteNotificationsWithError:(NSError *)error {
    NSLog(@"[Firebase] Failed to register for remote notifications: %@", error);
}
