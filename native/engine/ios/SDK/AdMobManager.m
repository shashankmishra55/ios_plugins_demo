//
//  AdMobManager.m
//

#import "AdMobManager.h"
#import "BridgeRouter.h"

@import GoogleMobileAds;
@import AppTrackingTransparency;
@import AdSupport;

// Mediation SDKs that need direct consent calls.
// These are pulled in transitively by the mediation adapter SwiftPackages.
#import <AppLovinSDK/AppLovinSDK.h>
#import <FBAudienceNetwork/FBAudienceNetwork.h>
#import <UnityAds/UnityAds.h>

@interface AdMobManager () <GADFullScreenContentDelegate, GADBannerViewDelegate>

@property (nonatomic, strong, nullable) GADInterstitialAd *interstitial;
@property (nonatomic, strong, nullable) GADRewardedAd     *rewarded;
@property (nonatomic, strong, nullable) GADBannerView     *banner;

@property (nonatomic, copy, nullable) NSString *interstitialAdUnitId;
@property (nonatomic, copy, nullable) NSString *rewardedAdUnitId;
@property (nonatomic, copy, nullable) NSString *bannerAdUnitId;

@property (nonatomic, assign) BOOL initialized;

@end

@implementation AdMobManager

+ (instancetype)shared {
    static AdMobManager *s_instance = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s_instance = [AdMobManager new]; });
    return s_instance;
}

#pragma mark - Action Dispatch

- (void)handle:(NSString *)action payload:(NSDictionary *)payload {
    if      ([action isEqualToString:@"admob.init"])             [self initWithConfig:payload];
    else if ([action isEqualToString:@"admob.requestATT"])       [self requestTrackingAuthorization];
    else if ([action isEqualToString:@"admob.loadInterstitial"]) [self loadInterstitial];
    else if ([action isEqualToString:@"admob.showInterstitial"]) [self showInterstitial];
    else if ([action isEqualToString:@"admob.loadRewarded"])     [self loadRewarded];
    else if ([action isEqualToString:@"admob.showRewarded"])     [self showRewarded];
    else if ([action isEqualToString:@"admob.showBanner"])       [self showBannerWithPosition:payload[@"position"]];
    else if ([action isEqualToString:@"admob.hideBanner"])       [self hideBanner];
    else if ([action isEqualToString:@"admob.destroyBanner"])    [self destroyBanner];
    else NSLog(@"[AdMobManager] Unknown action: %@", action);
}

#pragma mark - Initialization

- (void)initWithConfig:(NSDictionary *)cfg {
    if (self.initialized) {
        [[BridgeRouter shared] sendToJS:@"admob.onInit"
                                payload:@"{\"ok\":true,\"alreadyInitialized\":true}"];
        return;
    }

    // Test ad units fall through if config not provided
    self.interstitialAdUnitId = cfg[@"interstitialId"] ?: @"ca-app-pub-3940256099942544/4411468910";
    self.rewardedAdUnitId     = cfg[@"rewardedId"]     ?: @"ca-app-pub-3940256099942544/1712485313";
    self.bannerAdUnitId       = cfg[@"bannerId"]       ?: @"ca-app-pub-3940256099942544/2934735716";

    BOOL hasUserConsent = [cfg[@"hasUserConsent"] boolValue];
    BOOL doNotSell      = [cfg[@"doNotSell"] boolValue];
    BOOL childDirected  = [cfg[@"childDirected"] boolValue];

    // ===== Mediation network consent flags (BEFORE GADMobileAds.start) =====

    // AppLovin — required for GDPR/CCPA compliance
    [ALPrivacySettings setHasUserConsent:hasUserConsent];
    [ALPrivacySettings setDoNotSell:doNotSell];

    // Meta Audience Network — disable advertiser ID collection until ATT is answered
    [FBAdSettings setAdvertiserTrackingEnabled:NO];

    // Unity Ads (mediation) — set GDPR consent
    UADSMetaData *gdprMeta = [[UADSMetaData alloc] init];
    [gdprMeta set:@"gdpr.consent" value:@(hasUserConsent)];
    [gdprMeta commit];

    // Unity Ads — set CCPA
    UADSMetaData *ccpaMeta = [[UADSMetaData alloc] init];
    [ccpaMeta set:@"privacy.consent" value:@(!doNotSell)];
    [ccpaMeta commit];

    // Test devices (optional). Pass an array of test device IDs from the JS side
    // for development on physical hardware.
    if (cfg[@"testDeviceIds"]) {
        [GADMobileAds sharedInstance].requestConfiguration.testDeviceIdentifiers = cfg[@"testDeviceIds"];
    }

    // Child-directed treatment
    if (childDirected) {
        [GADMobileAds sharedInstance].requestConfiguration.tagForChildDirectedTreatment = @YES;
    }

    // ===== Initialize Google Mobile Ads SDK =====
    [[GADMobileAds sharedInstance] startWithCompletionHandler:^(GADInitializationStatus * _Nonnull status) {
        NSDictionary<NSString *, GADAdapterStatus *> *adapterStatuses = [status adapterStatusesByClassName];
        NSMutableDictionary *adapterReport = [NSMutableDictionary new];

        for (NSString *className in adapterStatuses) {
            GADAdapterStatus *as = adapterStatuses[className];
            adapterReport[className] = @{
                @"state": @(as.state),
                @"description": as.description ?: @"",
                @"latency": @(as.latency)
            };
            NSLog(@"[AdMob] Adapter %@: state=%ld desc=%@",
                  className, (long)as.state, as.description);
        }

        self.initialized = YES;
        NSString *json = [BridgeRouter jsonStringFromDict:@{
            @"ok": @YES,
            @"adapters": adapterReport
        }];
        [[BridgeRouter shared] sendToJS:@"admob.onInit" payload:json];
    }];
}

- (void)requestTrackingAuthorization {
    if (@available(iOS 14, *)) {
        [ATTrackingManager requestTrackingAuthorizationWithCompletionHandler:^(ATTrackingManagerAuthorizationStatus status) {
            BOOL authorized = (status == ATTrackingManagerAuthorizationStatusAuthorized);
            // Now that the user has answered, propagate to Meta
            [FBAdSettings setAdvertiserTrackingEnabled:authorized];

            NSString *json = [BridgeRouter jsonStringFromDict:@{
                @"status": @(status),
                @"authorized": @(authorized)
            }];
            [[BridgeRouter shared] sendToJS:@"admob.onATTResult" payload:json];
        }];
    } else {
        [[BridgeRouter shared] sendToJS:@"admob.onATTResult"
                                payload:@"{\"status\":3,\"authorized\":true,\"reason\":\"iOS<14\"}"];
    }
}

#pragma mark - Interstitial

- (void)loadInterstitial {
    GADRequest *req = [GADRequest request];
    [GADInterstitialAd loadWithAdUnitID:self.interstitialAdUnitId
                                request:req
                      completionHandler:^(GADInterstitialAd * _Nullable ad, NSError * _Nullable error) {
        if (error) {
            NSString *json = [BridgeRouter jsonStringFromDict:@{
                @"error": error.localizedDescription ?: @"unknown",
                @"code": @(error.code)
            }];
            [[BridgeRouter shared] sendToJS:@"admob.onInterstitialFailedToLoad" payload:json];
            return;
        }
        self.interstitial = ad;
        self.interstitial.fullScreenContentDelegate = self;
        [[BridgeRouter shared] sendToJS:@"admob.onInterstitialLoaded" payload:@"{}"];
    }];
}

- (void)showInterstitial {
    UIViewController *rvc = [self rootViewController];
    if (self.interstitial && rvc) {
        [self.interstitial presentFromRootViewController:rvc];
    } else {
        [[BridgeRouter shared] sendToJS:@"admob.onInterstitialFailedToShow"
                                payload:@"{\"error\":\"not_loaded\"}"];
    }
}

#pragma mark - Rewarded

- (void)loadRewarded {
    GADRequest *req = [GADRequest request];
    [GADRewardedAd loadWithAdUnitID:self.rewardedAdUnitId
                            request:req
                  completionHandler:^(GADRewardedAd * _Nullable ad, NSError * _Nullable error) {
        if (error) {
            NSString *json = [BridgeRouter jsonStringFromDict:@{
                @"error": error.localizedDescription ?: @"unknown",
                @"code": @(error.code)
            }];
            [[BridgeRouter shared] sendToJS:@"admob.onRewardedFailedToLoad" payload:json];
            return;
        }
        self.rewarded = ad;
        self.rewarded.fullScreenContentDelegate = self;
        [[BridgeRouter shared] sendToJS:@"admob.onRewardedLoaded" payload:@"{}"];
    }];
}

- (void)showRewarded {
    UIViewController *rvc = [self rootViewController];
    if (self.rewarded && rvc) {
        __weak typeof(self) weakSelf = self;
        [self.rewarded presentFromRootViewController:rvc
                            userDidEarnRewardHandler:^{
            __strong typeof(weakSelf) self = weakSelf;
            GADAdReward *reward = self.rewarded.adReward;
            NSString *json = [BridgeRouter jsonStringFromDict:@{
                @"type":   reward.type ?: @"",
                @"amount": reward.amount ?: @0
            }];
            [[BridgeRouter shared] sendToJS:@"admob.onUserEarnedReward" payload:json];
        }];
    } else {
        [[BridgeRouter shared] sendToJS:@"admob.onRewardedFailedToShow"
                                payload:@"{\"error\":\"not_loaded\"}"];
    }
}

#pragma mark - Banner

- (void)showBannerWithPosition:(NSString *)position {
    UIViewController *rvc = [self rootViewController];
    if (!rvc) return;

    if (!self.banner) {
        self.banner = [[GADBannerView alloc] initWithAdSize:GADAdSizeBanner];
        self.banner.adUnitID = self.bannerAdUnitId;
        self.banner.rootViewController = rvc;
        self.banner.delegate = self;
        self.banner.translatesAutoresizingMaskIntoConstraints = NO;
        [rvc.view addSubview:self.banner];

        BOOL atTop = [position isEqualToString:@"top"];
        NSLayoutAnchor *yAnchor = atTop
            ? rvc.view.safeAreaLayoutGuide.topAnchor
            : rvc.view.safeAreaLayoutGuide.bottomAnchor;
        NSLayoutAnchor *bannerYAnchor = atTop ? self.banner.topAnchor : self.banner.bottomAnchor;

        [NSLayoutConstraint activateConstraints:@[
            [bannerYAnchor constraintEqualToAnchor:yAnchor],
            [self.banner.centerXAnchor constraintEqualToAnchor:rvc.view.centerXAnchor]
        ]];
    }
    self.banner.hidden = NO;
    [self.banner loadRequest:[GADRequest request]];
}

- (void)hideBanner {
    self.banner.hidden = YES;
}

- (void)destroyBanner {
    [self.banner removeFromSuperview];
    self.banner = nil;
}

#pragma mark - GADBannerViewDelegate

- (void)bannerViewDidReceiveAd:(GADBannerView *)bannerView {
    [[BridgeRouter shared] sendToJS:@"admob.onBannerLoaded" payload:@"{}"];
}

- (void)bannerView:(GADBannerView *)bannerView didFailToReceiveAdWithError:(NSError *)error {
    NSString *json = [BridgeRouter jsonStringFromDict:@{
        @"error": error.localizedDescription ?: @"unknown",
        @"code": @(error.code)
    }];
    [[BridgeRouter shared] sendToJS:@"admob.onBannerFailedToLoad" payload:json];
}

#pragma mark - GADFullScreenContentDelegate

- (void)adWillPresentFullScreenContent:(id<GADFullScreenPresentingAd>)ad {
    if ([ad isKindOfClass:[GADInterstitialAd class]]) {
        [[BridgeRouter shared] sendToJS:@"admob.onInterstitialOpened" payload:@"{}"];
    } else if ([ad isKindOfClass:[GADRewardedAd class]]) {
        [[BridgeRouter shared] sendToJS:@"admob.onRewardedOpened" payload:@"{}"];
    }
}

- (void)adDidDismissFullScreenContent:(id<GADFullScreenPresentingAd>)ad {
    if ([ad isKindOfClass:[GADInterstitialAd class]]) {
        self.interstitial = nil;
        [[BridgeRouter shared] sendToJS:@"admob.onInterstitialClosed" payload:@"{}"];
    } else if ([ad isKindOfClass:[GADRewardedAd class]]) {
        self.rewarded = nil;
        [[BridgeRouter shared] sendToJS:@"admob.onRewardedClosed" payload:@"{}"];
    }
}

- (void)ad:(id<GADFullScreenPresentingAd>)ad didFailToPresentFullScreenContentWithError:(NSError *)error {
    NSString *json = [BridgeRouter jsonStringFromDict:@{
        @"error": error.localizedDescription ?: @"unknown",
        @"code": @(error.code)
    }];
    if ([ad isKindOfClass:[GADInterstitialAd class]]) {
        [[BridgeRouter shared] sendToJS:@"admob.onInterstitialFailedToShow" payload:json];
    } else if ([ad isKindOfClass:[GADRewardedAd class]]) {
        [[BridgeRouter shared] sendToJS:@"admob.onRewardedFailedToShow" payload:json];
    }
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
