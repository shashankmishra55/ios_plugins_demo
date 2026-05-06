// =============================================================================
//  NativeAds.ts
//  Cocos Creator 3.8.8 — uses native.reflection for JS→Native and a global
//  __nativeBridge dispatcher for Native→JS (invoked via ScriptEngine evalString
//  from the Obj-C side).
//
//  Place at: assets/scripts/native/NativeAds.ts
// =============================================================================

import { native, sys } from 'cc';

// -----------------------------------------------------------------------------
//  Type Definitions
// -----------------------------------------------------------------------------

export interface AdMobConfig {
    interstitialId?: string;
    rewardedId?: string;
    bannerId?: string;
    hasUserConsent?: boolean;
    doNotSell?: boolean;
    childDirected?: boolean;
    testDeviceIds?: string[];
}

export type BannerPosition = 'top' | 'bottom';

export interface AdReward { type: string; amount: number; }
export interface AdError { error: string; code?: number; }

export interface AdapterStatus {
    [className: string]: { state: number; description: string; latency: number; };
}
export interface AdMobInitResult {
    ok: boolean;
    adapters?: AdapterStatus;
    alreadyInitialized?: boolean;
}

export interface ATTResult {
    /** 0=notDetermined, 1=restricted, 2=denied, 3=authorized */
    status: number;
    authorized: boolean;
    reason?: string;
}

export interface UnityAdsLoaded   { placementId: string; }
export interface UnityAdsLoadFail { placementId: string; errorCode: number; message: string; }
export interface UnityAdsShowResult {
    placementId: string;
    result: 'completed' | 'skipped';
}

export interface FCMTokenResult { token: string; error?: string; }

export type EventName =
    | 'admob.onInit'
    | 'admob.onATTResult'
    | 'admob.onInterstitialLoaded'
    | 'admob.onInterstitialFailedToLoad'
    | 'admob.onInterstitialOpened'
    | 'admob.onInterstitialClosed'
    | 'admob.onInterstitialFailedToShow'
    | 'admob.onRewardedLoaded'
    | 'admob.onRewardedFailedToLoad'
    | 'admob.onRewardedOpened'
    | 'admob.onRewardedClosed'
    | 'admob.onRewardedFailedToShow'
    | 'admob.onUserEarnedReward'
    | 'admob.onBannerLoaded'
    | 'admob.onBannerFailedToLoad'
    | 'unityads.onInit'
    | 'unityads.onInitFailed'
    | 'unityads.onLoaded'
    | 'unityads.onLoadFailed'
    | 'unityads.onShowStart'
    | 'unityads.onShowClick'
    | 'unityads.onShowComplete'
    | 'unityads.onShowFailed'
    | 'firebase.onFCMToken'
    | 'firebase.onFCMTokenRefresh'
    | 'firebase.onTopicSubscribed'
    | 'firebase.onTopicUnsubscribed'
    | 'firebase.onNotificationReceived'
    | 'firebase.onNotificationOpened';

type Listener<T = any> = (payload: T) => void;

// -----------------------------------------------------------------------------
//  Global Native→JS Dispatcher
//
//  The Obj-C side calls `__nativeBridge.dispatch(action, payloadJSON)` via
//  ScriptEngine evalString. We install this dispatcher on globalThis at module
//  load so it's available before any native event can fire.
// -----------------------------------------------------------------------------

const listeners = new Map<string, Listener[]>();

function dispatch(action: string, raw?: string | null) {
    const subs = listeners.get(action);
    if (!subs || subs.length === 0) return;

    let payload: any = null;
    if (raw && raw.length > 0) {
        try {
            payload = JSON.parse(raw);
        } catch (e) {
            console.warn(`[NativeAds] Bad JSON for ${action}:`, raw);
            payload = { _raw: raw };
        }
    }

    // Defensive copy so listeners that unsubscribe themselves don't mutate
    // the array we're iterating.
    const snapshot = subs.slice();
    for (const fn of snapshot) {
        try { fn(payload); }
        catch (e) { console.error(`[NativeAds] Listener error for ${action}:`, e); }
    }
}

// Install the global dispatcher. The Obj-C side references it as
// `__nativeBridge.dispatch(...)`.
(globalThis as any).__nativeBridge = {
    dispatch,
};

// -----------------------------------------------------------------------------
//  JS→Native via reflection
// -----------------------------------------------------------------------------

const isIOS = sys.platform === sys.Platform.IOS;

function send(action: string, payload?: object): void {
    if (!isIOS) {
        console.log(`[NativeAds] (non-iOS) skip: ${action}`, payload);
        return;
    }

    const json = payload ? JSON.stringify(payload) : '';

    try {
        // Cocos 3.8.x reflection API on iOS:
        //   native.reflection.callStaticMethod(className, methodSignature, ...args)
        //
        // - className: Obj-C class name as a string ('BridgeRouter')
        // - methodSignature: full selector with colons ('handle:payload:')
        // - args in order
        //
        // The Obj-C method must be a class method (`+`) and arguments/return must
        // be types reflection supports: NSString, int, float, bool, etc. We use
        // NSString in/out so JSON survives untouched.
        native.reflection.callStaticMethod(
            'BridgeRouter',
            'handle:payload:',
            action,
            json
        );
    } catch (e) {
        console.error(`[NativeAds] reflection call failed for ${action}:`, e);
    }
}

// -----------------------------------------------------------------------------
//  Public API
// -----------------------------------------------------------------------------

class NativeAdsAPI {

    on<T = any>(action: EventName | string, fn: Listener<T>): () => void {
        if (!listeners.has(action)) listeners.set(action, []);
        listeners.get(action)!.push(fn as Listener);
        return () => this.off(action, fn);
    }

    once<T = any>(action: EventName | string, fn: Listener<T>): () => void {
        const off = this.on<T>(action, payload => {
            off();
            fn(payload);
        });
        return off;
    }

    off(action: string, fn: Listener): void {
        const arr = listeners.get(action);
        if (!arr) return;
        const idx = arr.indexOf(fn);
        if (idx >= 0) arr.splice(idx, 1);
    }

    removeAll(action?: string): void {
        if (action) listeners.delete(action);
        else listeners.clear();
    }

    // =========================================================================
    //  AdMob
    // =========================================================================

    initAdMob(cfg: AdMobConfig): void { send('admob.init', cfg); }
    requestATT(): void                { send('admob.requestATT'); }

    requestATTAsync(): Promise<ATTResult> {
        return new Promise(resolve => {
            this.once<ATTResult>('admob.onATTResult', resolve);
            this.requestATT();
        });
    }

    loadInterstitial(): void { send('admob.loadInterstitial'); }
    showInterstitial(): void { send('admob.showInterstitial'); }

    async showInterstitialWhenReady(): Promise<boolean> {
        return new Promise(resolve => {
            const offLoaded = this.once('admob.onInterstitialLoaded', () => {
                offFail();
                this.showInterstitial();
                resolve(true);
            });
            const offFail = this.once<AdError>('admob.onInterstitialFailedToLoad', err => {
                offLoaded();
                console.warn('[NativeAds] interstitial failed:', err);
                resolve(false);
            });
            this.loadInterstitial();
        });
    }

    loadRewarded(): void { send('admob.loadRewarded'); }
    showRewarded(): void { send('admob.showRewarded'); }

    async showRewardedWhenReady(): Promise<AdReward | null> {
        return new Promise(resolve => {
            let earned: AdReward | null = null;

            const offReward = this.on<AdReward>('admob.onUserEarnedReward', r => {
                earned = r;
            });
            const offClosed = this.once('admob.onRewardedClosed', () => {
                offReward();
                offFail();
                resolve(earned);
            });
            const offFail = this.once<AdError>('admob.onRewardedFailedToLoad', err => {
                offReward();
                offClosed();
                console.warn('[NativeAds] rewarded failed:', err);
                resolve(null);
            });

            this.once('admob.onRewardedLoaded', () => this.showRewarded());
            this.loadRewarded();
        });
    }

    showBanner(position: BannerPosition = 'bottom'): void { send('admob.showBanner', { position }); }
    hideBanner(): void    { send('admob.hideBanner'); }
    destroyBanner(): void { send('admob.destroyBanner'); }

    // =========================================================================
    //  Unity Ads
    // =========================================================================

    initUnityAds(gameId: string, testMode = false): void {
        send('unityads.init', { gameId, testMode });
    }
    loadUnityPlacement(placementId: string): void { send('unityads.load', { placementId }); }
    showUnityPlacement(placementId: string): void { send('unityads.show', { placementId }); }

    async showUnityWhenReady(placementId: string): Promise<'completed' | 'skipped' | 'failed'> {
        return new Promise(resolve => {
            const offLoaded = this.once<UnityAdsLoaded>('unityads.onLoaded', evt => {
                if (evt.placementId !== placementId) return;
                offFail();
                this.showUnityPlacement(placementId);
            });
            const offFail = this.once<UnityAdsLoadFail>('unityads.onLoadFailed', evt => {
                if (evt.placementId !== placementId) return;
                offLoaded();
                offComplete();
                offShowFail();
                resolve('failed');
            });
            const offComplete = this.once<UnityAdsShowResult>('unityads.onShowComplete', evt => {
                if (evt.placementId !== placementId) return;
                offShowFail();
                resolve(evt.result);
            });
            const offShowFail = this.once('unityads.onShowFailed', () => {
                offComplete();
                resolve('failed');
            });
            this.loadUnityPlacement(placementId);
        });
    }

    // =========================================================================
    //  Firebase
    // =========================================================================

    logEvent(name: string, params: Record<string, string | number | boolean> = {}): void {
        send('firebase.logEvent', { name, params });
    }
    setUserId(userId: string): void { send('firebase.setUserId', { userId }); }
    setUserProperty(name: string, value: string): void {
        send('firebase.setUserProperty', { name, value });
    }
    recordError(domain: string, code: number, message: string,
                userInfo: Record<string, string> = {}): void {
        send('firebase.recordError', { domain, code, message, userInfo });
    }
    crashlyticsLog(message: string): void { send('firebase.crashlyticsLog', { message }); }
    setCustomKey(key: string, value: string | number | boolean): void {
        send('firebase.setCustomKey', { key, value });
    }
    /** ⚠️ Force a crash — Crashlytics integration test only. */
    testCrash(): void { send('firebase.testCrash'); }

    subscribeTopic(topic: string): void   { send('firebase.subscribeTopic', { topic }); }
    unsubscribeTopic(topic: string): void { send('firebase.unsubscribeTopic', { topic }); }

    getFCMToken(): Promise<string> {
        return new Promise(resolve => {
            this.once<FCMTokenResult>('firebase.onFCMToken', result => {
                resolve(result.token);
            });
            send('firebase.getFCMToken');
        });
    }
}

export const NativeAds = new NativeAdsAPI();
