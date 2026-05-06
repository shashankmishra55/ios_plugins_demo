// =============================================================================
//  AdsExample.ts
//  Drop-in example showing how to use the NativeAds facade in a Cocos scene.
//
//  Place at: assets/scripts/AdsExample.ts
//  Attach to any node in your scene.
// =============================================================================

import { _decorator, Component, Node, Button, Label } from 'cc';
import { NativeAds } from './NativeAds';

const { ccclass, property } = _decorator;

@ccclass('AdsExample')
export class AdsExample extends Component {

    @property(Label)
    statusLabel: Label = null;

    @property(Label)
    rewardLabel: Label = null;

    private rewardCount = 0;

    // -------------------------------------------------------------------------
    //  Lifecycle
    // -------------------------------------------------------------------------

    onLoad() {
        this.setupListeners();
        this.bootstrap();
    }

    onDestroy() {
        // Clean up listeners if this component is destroyed.
        NativeAds.removeAll();
    }

    // -------------------------------------------------------------------------
    //  Bootstrap
    // -------------------------------------------------------------------------

    private async bootstrap() {
        this.setStatus('Initializing AdMob...');

        NativeAds.initAdMob({
            interstitialId: 'ca-app-pub-3940256099942544/4411468910',
    rewardedId:     'ca-app-pub-3940256099942544/1712485313',
    bannerId:       'ca-app-pub-3940256099942544/2934735716',
            hasUserConsent: true,
            doNotSell: false,
            childDirected: false,
            // testDeviceIds: ['ABC123-DEF456-...']  // your physical device ID
        });

        // Optional: Initialize standalone Unity Ads
        NativeAds.initUnityAds('YOUR_UNITY_GAME_ID', /* testMode */ true);

        // Send analytics event
        NativeAds.logEvent('app_open', { source: 'cold_start' });
    }

    // -------------------------------------------------------------------------
    //  Listeners
    // -------------------------------------------------------------------------

    private setupListeners() {
        // ---- AdMob ----
        NativeAds.on('admob.onInit', async (result) => {
            this.setStatus(`AdMob ready. ${Object.keys(result.adapters || {}).length} adapters loaded.`);

            // Now request ATT (after first showing your own explainer screen!)
            const att = await NativeAds.requestATTAsync();
            console.log('ATT result:', att);

            // Pre-load ads
            NativeAds.loadInterstitial();
            NativeAds.loadRewarded();
            NativeAds.showBanner('bottom');
        });

        NativeAds.on('admob.onInterstitialClosed', () => {
            // Pre-load the next one
            NativeAds.loadInterstitial();
        });

        NativeAds.on('admob.onRewardedClosed', () => {
            NativeAds.loadRewarded();
        });

        // ---- Firebase ----
        NativeAds.on<{ token: string }>('firebase.onFCMTokenRefresh', ({ token }) => {
            console.log('FCM token refreshed:', token);
            // Send to your server
        });

        NativeAds.on('firebase.onNotificationOpened', (payload) => {
            console.log('User tapped notification:', payload);
            // Navigate to relevant screen
        });
    }

    // -------------------------------------------------------------------------
    //  Button Handlers — wire these up in the Cocos editor
    // -------------------------------------------------------------------------

    onClickShowInterstitial() {
        NativeAds.showInterstitial();
    }

    /** Recommended pattern: load+show+await reward in one call. */
    async onClickShowRewarded() {
        this.setStatus('Loading rewarded ad...');

        const reward = await NativeAds.showRewardedWhenReady();

        if (reward) {
            this.rewardCount += reward.amount;
            if (this.rewardLabel) {
                this.rewardLabel.string = `Rewards: ${this.rewardCount}`;
            }
            NativeAds.logEvent('reward_earned', {
                type: reward.type,
                amount: reward.amount
            });
            this.setStatus(`Earned ${reward.amount} ${reward.type}`);
        } else {
            this.setStatus('No reward earned (skipped or failed)');
        }
    }

    onClickShowBanner() {
        NativeAds.showBanner('bottom');
    }

    onClickHideBanner() {
        NativeAds.hideBanner();
    }

    async onClickShowUnityAd() {
        this.setStatus('Loading Unity Ad...');
        const result = await NativeAds.showUnityWhenReady('Rewarded_iOS');
        this.setStatus(`Unity Ad: ${result}`);
    }

    onClickLogTestEvent() {
        NativeAds.logEvent('button_clicked', {
            button_name: 'test_event',
            screen: 'main_menu'
        });
        this.setStatus('Sent analytics event');
    }

    onClickRecordError() {
        NativeAds.crashlyticsLog('User clicked the test error button');
        NativeAds.recordError('TestDomain', 42, 'This is a non-fatal test error', {
            context: 'AdsExample.onClickRecordError'
        });
        this.setStatus('Recorded non-fatal error');
    }

    /** ⚠️ Only enable this button in dev builds — it crashes the app. */
    onClickTestCrash() {
        NativeAds.testCrash();
    }

    async onClickGetFCMToken() {
        const token = await NativeAds.getFCMToken();
        console.log('FCM token:', token);
        this.setStatus(`Token: ${token.substring(0, 20)}...`);
    }

    onClickSubscribeTopic() {
        NativeAds.subscribeTopic('all_users');
    }

    // -------------------------------------------------------------------------
    //  Helpers
    // -------------------------------------------------------------------------

    private setStatus(text: string) {
        if (this.statusLabel) {
            this.statusLabel.string = text;
        }
        console.log('[Ads]', text);
    }
}
