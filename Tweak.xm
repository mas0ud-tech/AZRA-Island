
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <CoreFoundation/CoreFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <math.h>
#import <notify.h>

#import "AZRAHotspotCollector.h"

#pragma mark - UI

static UIWindow *azraWindow;
static UIView *azraCapsule;
static UILabel *azraTitle;
static UIImageView *azraMusicIcon;
static UILabel *azraChargingLabel;
static UILabel *azraBatteryPercent;
static UIView *azraBatteryRing;
static CAShapeLayer *azraBatteryTrack;
static CAShapeLayer *azraBatteryProgress;
static UILabel *azraHotspotLabel;
static NSMutableArray<UIView *> *azraBars;

#pragma mark - State

static BOOL azraExpanded = NO;
static BOOL azraIsCharging = NO;
static BOOL azraIsPlaying = NO;
static BOOL azraEqualizerRunning = NO;
static BOOL azraBatteryInitialized = NO;
static BOOL azraPreviousCharging = NO;
static BOOL azraChargingNoticeActive = NO;
static BOOL azraShowOnLockScreen = YES;
static BOOL azraIsLocked = NO;
static BOOL azraLaunchInProgress = NO;

/* Hotspot state */
static BOOL azraHotspotConnected = NO;
static BOOL azraHotspotPreludeActive = NO;
static BOOL azraHotspotPreludeConsumed = NO;
static NSUInteger azraHotspotTimerGeneration = 0;
static NSTimeInterval azraHotspotLastSeenTime = 0;
static NSUInteger azraHotspotClientCount = 0;

static int azraLockNotifyToken = NOTIFY_TOKEN_INVALID;

static NSInteger azraBatteryLevel = -1;
static NSUInteger azraBatteryTimerGeneration = 0;
static NSUInteger azraContentGeneration = 0;

static NSString *azraTrackTitle;
static NSString *azraArtist;
static NSString *azraNowPlayingBundleID;

static CGFloat azraWidth = 180;
static CGFloat azraHeight = 38;
static CGFloat azraHorizontal = 0;
static CGFloat azraVertical = 12;
static CGFloat azraRadius = 19;

static Class azraWorkspaceClass;
static id azraWorkspaceInstance;
static SEL azraLaunchSelector;

static void AZRARefreshUI(void);
static void AZRAUpdateMedia(void);
static void AZRAUpdateLayout(BOOL animated);
static void AZRALoadPreferences(void);
static void AZRAUpdateLockVisibility(void);
static void AZRAUpdateHotspot(void);
static void AZRAScheduleHotspotRefresh(void);

#pragma mark - MediaRemote

typedef void (^AZRAMediaInfoBlock)(CFDictionaryRef);
typedef void (^AZRAMediaPlayingBlock)(Boolean);
typedef void (^AZRAMediaPIDBlock)(int);
typedef void (^AZRAMediaDisplayIDBlock)(NSString *);

typedef void (*AZRAGetInfoFunction)(dispatch_queue_t, AZRAMediaInfoBlock);
typedef void (*AZRAGetPlayingFunction)(dispatch_queue_t, AZRAMediaPlayingBlock);
typedef void (*AZRAGetPIDFunction)(dispatch_queue_t, AZRAMediaPIDBlock);
typedef void (*AZRAGetDisplayIDFunction)(dispatch_queue_t, AZRAMediaDisplayIDBlock);

static AZRAGetInfoFunction AZRAGetInfo;
static AZRAGetPlayingFunction AZRAGetPlaying;
static AZRAGetPIDFunction AZRAGetPID;
static AZRAGetDisplayIDFunction AZRAGetDisplayID;

#pragma mark - Window

@interface AZRAIslandWindow : UIWindow
@end

@implementation AZRAIslandWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!azraCapsule ||
        azraCapsule.hidden ||
        !azraCapsule.userInteractionEnabled) {
        return nil;
    }

    CGPoint converted = [azraCapsule convertPoint:point fromView:self];

    if (![azraCapsule pointInside:converted withEvent:event]) {
        return nil;
    }

    return [super hitTest:point withEvent:event];
}

@end

#pragma mark - Preferences

static void AZRALoadPreferences(void) {
    NSUserDefaults *defaults =
        [[NSUserDefaults alloc] initWithSuiteName:@"com.azra.island"];

    azraWidth = [defaults objectForKey:@"width"]
        ? [defaults doubleForKey:@"width"] : 180;

    azraHeight = [defaults objectForKey:@"height"]
        ? [defaults doubleForKey:@"height"] : 38;

    azraHorizontal = [defaults objectForKey:@"horizontal"]
        ? [defaults doubleForKey:@"horizontal"] : 0;

    azraVertical = [defaults objectForKey:@"vertical"]
        ? [defaults doubleForKey:@"vertical"] : 12;

    azraRadius = [defaults objectForKey:@"radius"]
        ? [defaults doubleForKey:@"radius"] : azraHeight / 2.0;

    azraShowOnLockScreen =
        [defaults objectForKey:@"showOnLockScreen"]
        ? [defaults boolForKey:@"showOnLockScreen"] : YES;

    azraWidth = MAX(100, MIN(azraWidth, 400));
    azraHeight = MAX(25, MIN(azraHeight, 100));
    azraRadius = MAX(0, MIN(azraRadius, azraHeight / 2.0));
}

#pragma mark - Lock Screen detection

static BOOL AZRADetectLockState(void) {
    Class managerClass = NSClassFromString(@"SBLockScreenManager");
    if (!managerClass) return azraIsLocked;

    SEL sharedSelector = NSSelectorFromString(@"sharedInstance");
    if (![managerClass respondsToSelector:sharedSelector]) {
        return azraIsLocked;
    }

    id manager =
        ((id (*)(id, SEL))objc_msgSend)(managerClass, sharedSelector);

    if (!manager) return azraIsLocked;

    NSArray *selectors = @[
        @"isUILocked",
        @"isLockScreenVisible",
        @"lockScreenIsVisible"
    ];

    for (NSString *name in selectors) {
        SEL selector = NSSelectorFromString(name);

        if ([manager respondsToSelector:selector]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(manager, selector);
        }
    }

    return azraIsLocked;
}

static void AZRAUpdateLockVisibility(void) {
    azraIsLocked = AZRADetectLockState();

    BOOL shouldHide = azraIsLocked && !azraShowOnLockScreen;

    if (azraWindow) {
        azraWindow.hidden = shouldHide;
    }
}

static void AZRARegisterLockNotifications(void) {
    if (azraLockNotifyToken != NOTIFY_TOKEN_INVALID) return;

    int result = notify_register_dispatch(
        "com.apple.springboard.lockstate",
        &azraLockNotifyToken,
        dispatch_get_main_queue(),
        ^(int token) {
            uint64_t state = 0;

            if (notify_get_state(token, &state) == NOTIFY_STATUS_OK) {
                azraIsLocked = (state != 0);
            } else {
                azraIsLocked = AZRADetectLockState();
            }

            AZRAUpdateLockVisibility();
            AZRARefreshUI();
        }
    );

    if (result != NOTIFY_STATUS_OK) {
        azraLockNotifyToken = NOTIFY_TOKEN_INVALID;
    }
}

static void AZRAScheduleLockStateRefresh(void) {
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{
            if (!azraWindow) return;

            AZRAUpdateLockVisibility();
            AZRAScheduleLockStateRefresh();
        }
    );
}

#pragma mark - Music icons

static UIImage *AZRAMakeSpotifyIcon(void) {
    CGFloat size = 72;

    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0);

    CGContextRef context = UIGraphicsGetCurrentContext();

    if (!context) {
        UIGraphicsEndImageContext();
        return nil;
    }

    [UIColor.whiteColor setFill];
    CGContextFillEllipseInRect(context, CGRectMake(2, 2, size - 4, size - 4));

    [UIColor.blackColor setStroke];

    UIBezierPath *wave1 = [UIBezierPath bezierPath];
    wave1.lineWidth = 7;
    wave1.lineCapStyle = kCGLineCapRound;
    [wave1 moveToPoint:CGPointMake(17, 25)];
    [wave1 addCurveToPoint:CGPointMake(56, 35)
             controlPoint1:CGPointMake(32, 18)
             controlPoint2:CGPointMake(47, 27)];
    [wave1 stroke];

    UIBezierPath *wave2 = [UIBezierPath bezierPath];
    wave2.lineWidth = 6;
    wave2.lineCapStyle = kCGLineCapRound;
    [wave2 moveToPoint:CGPointMake(19, 38)];
    [wave2 addCurveToPoint:CGPointMake(51, 46)
             controlPoint1:CGPointMake(33, 32)
             controlPoint2:CGPointMake(43, 39)];
    [wave2 stroke];

    UIBezierPath *wave3 = [UIBezierPath bezierPath];
    wave3.lineWidth = 5;
    wave3.lineCapStyle = kCGLineCapRound;
    [wave3 moveToPoint:CGPointMake(22, 51)];
    [wave3 addCurveToPoint:CGPointMake(46, 57)
             controlPoint1:CGPointMake(33, 47)
             controlPoint2:CGPointMake(40, 52)];
    [wave3 stroke];

    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();

    return image;
}

static UIImage *AZRAMakeGenericPlayerIcon(void) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(48, 48), NO, 0);

    UIBezierPath *triangle = [UIBezierPath bezierPath];
    [triangle moveToPoint:CGPointMake(14, 7)];
    [triangle addLineToPoint:CGPointMake(40, 24)];
    [triangle addLineToPoint:CGPointMake(14, 41)];
    [triangle closePath];

    [UIColor.whiteColor setFill];
    [triangle fill];

    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();

    return image;
}

static BOOL AZRAIsSpotifyBundleID(NSString *bundleID) {
    if (!bundleID.length) return NO;

    NSString *lower = bundleID.lowercaseString;

    return [lower isEqualToString:@"com.spotify.client"] ||
           [lower hasPrefix:@"com.spotify.client."];
}

static UIImage *AZRAGetMusicIcon(void) {
    return AZRAIsSpotifyBundleID(azraNowPlayingBundleID)
        ? AZRAMakeSpotifyIcon()
        : AZRAMakeGenericPlayerIcon();
}

#pragma mark - Player identification

static void AZRASetNowPlayingBundleID(NSString *bundleID) {
    if (![bundleID isKindOfClass:NSString.class] || !bundleID.length) {
        return;
    }

    if ([azraNowPlayingBundleID isEqualToString:bundleID]) return;

    azraNowPlayingBundleID = [bundleID copy];

    dispatch_async(dispatch_get_main_queue(), ^{
        if (azraMusicIcon && azraIsPlaying) {
            azraMusicIcon.image = AZRAGetMusicIcon();
        }
    });
}

static void AZRAUpdateApplicationIcon(int pid) {
    if (pid <= 0) return;

    Class controllerClass = NSClassFromString(@"SBApplicationController");
    if (!controllerClass) return;

    SEL sharedSelector = NSSelectorFromString(@"sharedInstance");
    if (![controllerClass respondsToSelector:sharedSelector]) return;

    id controller =
        ((id (*)(id, SEL))objc_msgSend)(controllerClass, sharedSelector);

    if (!controller) return;

    SEL appSelector = NSSelectorFromString(@"applicationWithPID:");
    if (![controller respondsToSelector:appSelector]) return;

    id app =
        ((id (*)(id, SEL, int))objc_msgSend)(controller, appSelector, pid);

    if (!app) return;

    SEL bundleSelector = NSSelectorFromString(@"bundleIdentifier");
    if (![app respondsToSelector:bundleSelector]) return;

    NSString *bundleID =
        ((id (*)(id, SEL))objc_msgSend)(app, bundleSelector);

    AZRASetNowPlayingBundleID(bundleID);
}

#pragma mark - Fast player launch

static void AZRAPreparePlayerLauncher(void) {
    Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");

    if (workspaceClass) {
        SEL defaultSelector = NSSelectorFromString(@"defaultWorkspace");

        if ([workspaceClass respondsToSelector:defaultSelector]) {
            id workspace =
                ((id (*)(id, SEL))objc_msgSend)(
                    workspaceClass,
                    defaultSelector
                );

            SEL openSelector =
                NSSelectorFromString(@"openApplicationWithBundleID:");

            if (workspace && [workspace respondsToSelector:openSelector]) {
                azraWorkspaceClass = workspaceClass;
                azraWorkspaceInstance = workspace;
                azraLaunchSelector = openSelector;
                return;
            }
        }
    }

    azraWorkspaceClass = NSClassFromString(@"SBMainWorkspace");
    if (!azraWorkspaceClass) return;

    SEL sharedSelector = NSSelectorFromString(@"sharedInstance");

    if ([azraWorkspaceClass respondsToSelector:sharedSelector]) {
        azraWorkspaceInstance =
            ((id (*)(id, SEL))objc_msgSend)(
                azraWorkspaceClass,
                sharedSelector
            );
    }

    azraLaunchSelector =
        NSSelectorFromString(@"launchApplicationWithBundleIdentifier:");
}

static void AZRAOpenCurrentPlayer(void) {
    NSString *bundleID = azraNowPlayingBundleID;

    if (!bundleID.length || azraLaunchInProgress) return;

    if (!azraWorkspaceInstance || !azraLaunchSelector ||
        ![azraWorkspaceInstance respondsToSelector:azraLaunchSelector]) {
        AZRAPreparePlayerLauncher();
    }

    if (!azraWorkspaceInstance || !azraLaunchSelector ||
        ![azraWorkspaceInstance respondsToSelector:azraLaunchSelector]) {
        return;
    }

    azraLaunchInProgress = YES;

    ((BOOL (*)(id, SEL, id))objc_msgSend)(
        azraWorkspaceInstance,
        azraLaunchSelector,
        bundleID
    );

    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{
            azraLaunchInProgress = NO;
        }
    );
}

#pragma mark - Hotspot

static void AZRAUpdateHotspot(void) {
    NSArray<NSDictionary *> *clients = AZRACopyHotspotClients();

    azraHotspotClientCount = clients.count;

    NSTimeInterval now = NSDate.date.timeIntervalSince1970;

    if (azraHotspotClientCount > 0) {
        azraHotspotLastSeenTime = now;
        azraHotspotConnected = YES;
    } else {
        /*
         * Conservative grace period.
         * ARP entries can remain stale, so this is not proof of
         * a live connection or an exact disconnect timestamp.
         */
        azraHotspotConnected =
            azraHotspotLastSeenTime > 0 &&
            (now - azraHotspotLastSeenTime) <= 240.0;
    }

    if (azraHotspotLabel) {
        if (azraHotspotClientCount > 1) {
            azraHotspotLabel.text =
                [NSString stringWithFormat:@"HOTSPOT  %lu",
                 (unsigned long)azraHotspotClientCount];
        } else {
            azraHotspotLabel.text = @"HOTSPOT";
        }
    }
}

static void AZRAScheduleHotspotRefresh(void) {
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{
            if (!azraWindow) return;

            AZRAUpdateHotspot();
            AZRARefreshUI();
            AZRAScheduleHotspotRefresh();
        }
    );
}

static void AZRAStartHotspotPrelude(void) {
    if (azraHotspotPreludeConsumed ||
        azraHotspotPreludeActive ||
        !azraHotspotConnected) {
        return;
    }

    azraHotspotPreludeActive = YES;

    NSUInteger generation = ++azraHotspotTimerGeneration;

    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{
            if (generation != azraHotspotTimerGeneration) return;
            if (!azraHotspotPreludeActive) return;

            azraHotspotPreludeActive = NO;
            azraHotspotPreludeConsumed = YES;

            AZRARefreshUI();
        }
    );
}

static void AZRAResetHotspotPrelude(void) {
    azraHotspotTimerGeneration++;
    azraHotspotPreludeActive = NO;
    azraHotspotPreludeConsumed = NO;
}

#pragma mark - Battery

static BOOL AZRAIsDeviceCharging(void) {
    UIDeviceBatteryState state = UIDevice.currentDevice.batteryState;

    return state == UIDeviceBatteryStateCharging ||
           state == UIDeviceBatteryStateFull;
}

static void AZRAScheduleBatteryNotice(void) {
    NSUInteger generation = ++azraBatteryTimerGeneration;
    azraChargingNoticeActive = YES;

    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{
            if (generation != azraBatteryTimerGeneration) return;

            azraChargingNoticeActive = NO;
            AZRARefreshUI();
        }
    );
}

static void AZRAUpdateBatteryRingGeometry(void) {
    if (!azraBatteryRing || !azraBatteryTrack || !azraBatteryProgress) {
        return;
    }

    CGRect bounds = azraBatteryRing.bounds;
    if (CGRectIsEmpty(bounds)) return;

    CGFloat lineWidth = 2.5;
    CGFloat radius = (MIN(bounds.size.width, bounds.size.height) - lineWidth) / 2.0;

    CGPoint center = CGPointMake(
        CGRectGetMidX(bounds),
        CGRectGetMidY(bounds)
    );

    UIBezierPath *circle = [UIBezierPath bezierPath];

    [circle addArcWithCenter:center
                      radius:radius
                  startAngle:(CGFloat)-M_PI_2
                    endAngle:(CGFloat)(3.0 * M_PI_2)
                   clockwise:YES];

    azraBatteryTrack.frame = bounds;
    azraBatteryProgress.frame = bounds;

    azraBatteryTrack.path = circle.CGPath;
    azraBatteryProgress.path = circle.CGPath;

    azraBatteryTrack.lineWidth = lineWidth;
    azraBatteryProgress.lineWidth = lineWidth;

    azraBatteryTrack.lineCap = kCALineCapRound;
    azraBatteryProgress.lineCap = kCALineCapRound;
}

static void AZRAUpdateBatteryRing(void) {
    if (!azraBatteryProgress || !azraBatteryTrack) return;

    CGFloat progress = azraBatteryLevel >= 0
        ? azraBatteryLevel / 100.0 : 0;

    progress = MIN(1.0, MAX(0.0, progress));

    azraBatteryPercent.text = azraBatteryLevel >= 0
        ? [NSString stringWithFormat:@"%ld%%", (long)azraBatteryLevel]
        : @"--%";

    AZRAUpdateBatteryRingGeometry();

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    azraBatteryProgress.strokeEnd = progress;
    azraBatteryProgress.strokeStart = 0;
    azraBatteryProgress.strokeColor = UIColor.systemGreenColor.CGColor;

    [CATransaction commit];
}

static BOOL AZRAUpdateBattery(void) {
    UIDevice *device = UIDevice.currentDevice;

    CGFloat level = device.batteryLevel;

    azraBatteryLevel = level < 0
        ? -1 : (NSInteger)round(level * 100);

    BOOL charging = AZRAIsDeviceCharging();

    if (!azraBatteryInitialized) {
        azraBatteryInitialized = YES;
        azraPreviousCharging = charging;

        if (charging) AZRAScheduleBatteryNotice();
    }
    else if (charging && !azraPreviousCharging) {
        AZRAScheduleBatteryNotice();
    }
    else if (!charging && azraPreviousCharging) {
        azraBatteryTimerGeneration++;
        azraChargingNoticeActive = NO;
    }

    azraPreviousCharging = charging;
    azraIsCharging = charging;

    AZRAUpdateBatteryRing();

    BOOL showBattery = charging && azraChargingNoticeActive;

    if (showBattery) {
        azraChargingLabel.text =
            device.batteryState == UIDeviceBatteryStateFull
            ? @"FULL" : @"CHARGING";
    }

    return showBattery;
}

#pragma mark - Equalizer

static void AZRAStopEqualizer(void) {
    azraEqualizerRunning = NO;

    for (UIView *bar in azraBars) {
        [bar.layer removeAnimationForKey:@"azra.equalizer"];
        bar.transform = CGAffineTransformIdentity;
        bar.hidden = YES;
    }
}

static void AZRAStartEqualizer(void) {
    if (azraEqualizerRunning || !azraBars.count) return;

    azraEqualizerRunning = YES;

    NSArray *patterns = @[
        @[@0.25, @0.42, @0.70, @0.92, @0.75, @0.48, @0.30, @0.55],
        @[@0.55, @0.78, @0.45, @0.28, @0.50, @0.88, @0.72, @0.40],
        @[@0.35, @0.62, @0.90, @0.65, @0.38, @0.25, @0.58, @0.82],
        @[@0.75, @0.48, @0.30, @0.58, @0.88, @0.68, @0.42, @0.25]
    ];

    NSArray *keyTimes = @[
        @0.0, @0.14, @0.29, @0.43,
        @0.57, @0.71, @0.86, @1.0
    ];

    for (NSInteger i = 0; i < azraBars.count; i++) {
        UIView *bar = azraBars[i];

        [bar.layer removeAnimationForKey:@"azra.equalizer"];

        bar.hidden = NO;
        bar.transform = CGAffineTransformIdentity;

        CAKeyframeAnimation *animation =
            [CAKeyframeAnimation animationWithKeyPath:@"transform.scale.y"];

        animation.values = patterns[i % patterns.count];
        animation.keyTimes = keyTimes;
        animation.duration = 1.8 + (arc4random_uniform(80) / 100.0);
        animation.autoreverses = YES;
        animation.repeatCount = HUGE_VALF;
        animation.calculationMode = kCAAnimationCubic;
        animation.timingFunction =
            [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];

        [bar.layer addAnimation:animation forKey:@"azra.equalizer"];
    }
}

#pragma mark - Media metadata

static NSString *AZRAStringFromDictionary(
    NSDictionary *dictionary,
    NSArray<NSString *> *keys
) {
    for (NSString *key in keys) {
        id value = dictionary[key];

        if ([value isKindOfClass:NSString.class] && [value length] > 0) {
            return value;
        }
    }

    return nil;
}

static NSString *AZRAFindBundleIDInInfo(NSDictionary *info) {
    if (![info isKindOfClass:NSDictionary.class]) return nil;

    NSArray *keys = @[
        @"kMRMediaRemoteNowPlayingInfoClientBundleIdentifier",
        @"kMRMediaRemoteNowPlayingInfoBundleIdentifier",
        @"clientBundleIdentifier",
        @"bundleIdentifier",
        @"applicationBundleIdentifier",
        @"appBundleIdentifier"
    ];

    for (NSString *key in keys) {
        id value = info[key];

        if ([value isKindOfClass:NSString.class] && [value length] > 0) {
            return value;
        }
    }

    return nil;
}

static void AZRAUpdateMedia(void) {
    if (!AZRAGetInfo || !AZRAGetPlaying) return;

    if (AZRAGetDisplayID) {
        AZRAGetDisplayID(dispatch_get_main_queue(), ^(NSString *displayID) {
            if (displayID.length) AZRASetNowPlayingBundleID(displayID);
        });
    }

    if (AZRAGetPID) {
        AZRAGetPID(dispatch_get_main_queue(), ^(int pid) {
            AZRAUpdateApplicationIcon(pid);
        });
    }

    AZRAGetPlaying(dispatch_get_main_queue(), ^(Boolean playing) {
        AZRAGetInfo(dispatch_get_main_queue(), ^(CFDictionaryRef rawInfo) {
            NSDictionary *info = rawInfo
                ? (__bridge NSDictionary *)rawInfo : nil;

            NSString *title = nil;
            NSString *artist = nil;

            if (info) {
                title = AZRAStringFromDictionary(info, @[
                    @"kMRMediaRemoteNowPlayingInfoTitle", @"title", @"Title"
                ]);

                artist = AZRAStringFromDictionary(info, @[
                    @"kMRMediaRemoteNowPlayingInfoArtist", @"artist", @"Artist"
                ]);

                NSString *bundleID = AZRAFindBundleIDInInfo(info);
                if (bundleID.length) AZRASetNowPlayingBundleID(bundleID);
            }

            dispatch_async(dispatch_get_main_queue(), ^{
                BOOL wasPlaying = azraIsPlaying;
                BOOL isPlayingNow = (BOOL)playing;

                /*
                 * Start of a new playback period:
                 * show hotspot for three seconds if a client is present.
                 */
                if (!wasPlaying && isPlayingNow) {
                    if (azraHotspotConnected) {
                        AZRAStartHotspotPrelude();
                    } else {
                        AZRAResetHotspotPrelude();
                    }
                }

                /*
                 * Music stopped:
                 * if hotspot remains connected, show it again.
                 */
                if (wasPlaying && !isPlayingNow) {
                    AZRAResetHotspotPrelude();
                }

                azraIsPlaying = isPlayingNow;
                azraTrackTitle = [title copy];
                azraArtist = [artist copy];

                AZRARefreshUI();
            });
        });
    });
}

static void AZRAInitializeMediaRemote(void) {
    void *handle = dlopen(
        "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
        RTLD_NOW
    );

    if (!handle) return;

    AZRAGetInfo = (AZRAGetInfoFunction)dlsym(handle, "MRMediaRemoteGetNowPlayingInfo");
    AZRAGetPlaying = (AZRAGetPlayingFunction)dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    AZRAGetPID = (AZRAGetPIDFunction)dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationPID");
    AZRAGetDisplayID = (AZRAGetDisplayIDFunction)dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationDisplayID");

    AZRAUpdateMedia();
}

static void AZRAScheduleMediaRefresh(void) {
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{
            AZRAUpdateMedia();
            AZRAScheduleMediaRefresh();
        }
    );
}

#pragma mark - Battery UI creation

static void AZRACreateBatteryRing(void) {
    azraBatteryRing = [[UIView alloc] initWithFrame:CGRectZero];
    azraBatteryRing.backgroundColor = UIColor.clearColor;
    azraBatteryRing.clipsToBounds = NO;

    azraBatteryTrack = [CAShapeLayer layer];
    azraBatteryProgress = [CAShapeLayer layer];

    azraBatteryTrack.fillColor = UIColor.clearColor.CGColor;
    azraBatteryTrack.strokeColor =
        [UIColor colorWithWhite:0.35 alpha:1].CGColor;
    azraBatteryTrack.lineWidth = 2.5;
    azraBatteryTrack.lineCap = kCALineCapRound;

    azraBatteryProgress.fillColor = UIColor.clearColor.CGColor;
    azraBatteryProgress.strokeColor = UIColor.systemGreenColor.CGColor;
    azraBatteryProgress.lineWidth = 2.5;
    azraBatteryProgress.lineCap = kCALineCapRound;
    azraBatteryProgress.strokeStart = 0;
    azraBatteryProgress.strokeEnd = 0;

    [azraBatteryRing.layer addSublayer:azraBatteryTrack];
    [azraBatteryRing.layer addSublayer:azraBatteryProgress];

    azraBatteryPercent = [[UILabel alloc] initWithFrame:CGRectZero];
    azraBatteryPercent.textColor = UIColor.whiteColor;
    azraBatteryPercent.font = [UIFont boldSystemFontOfSize:11];
    azraBatteryPercent.textAlignment = NSTextAlignmentLeft;

    azraChargingLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    azraChargingLabel.textColor = UIColor.systemGreenColor;
    azraChargingLabel.font = [UIFont boldSystemFontOfSize:10];
    azraChargingLabel.text = @"CHARGING";

    [azraCapsule addSubview:azraChargingLabel];
    [azraCapsule addSubview:azraBatteryRing];
    [azraCapsule addSubview:azraBatteryPercent];
}

#pragma mark - Layout

static void AZRAUpdateLayout(BOOL animated) {
    if (!azraWindow || !azraCapsule) return;

    CGRect screen = azraWindow.bounds;

    CGFloat width = azraWidth;

    if (azraExpanded) {
        width = MIN(azraWidth + 100, screen.size.width - 20);
    }

    CGFloat height = azraHeight;

    CGFloat x = (screen.size.width - width) / 2.0 + azraHorizontal;
    CGFloat y = azraVertical;

    x = MAX(10, MIN(x, screen.size.width - width - 10));
    y = MAX(0, MIN(y, screen.size.height - height));

    CGRect frame = CGRectMake(x, y, width, height);

    void (^updates)(void) = ^{
        azraCapsule.frame = frame;
        azraCapsule.layer.cornerRadius = MIN(azraRadius, height / 2.0);

        CGFloat centerY = height / 2.0;

        azraMusicIcon.frame = CGRectMake(12, centerY - 10, 20, 20);
        azraTitle.frame = CGRectMake(40, 0, width - 100, height);
        azraChargingLabel.frame = CGRectMake(12, 0, width - 90, height);

        azraBatteryRing.frame =
            CGRectMake(width - 72, centerY - 12, 24, 24);

        azraBatteryPercent.frame =
            CGRectMake(width - 43, 0, 36, height);

        if (azraHotspotLabel) {
            azraHotspotLabel.frame =
                CGRectMake(12, 0, width - 24, height);
        }

        AZRAUpdateBatteryRingGeometry();

        CGFloat barWidth = 2.5;
        CGFloat barGap = 4.0;

        CGFloat totalBarsWidth =
            (barWidth * azraBars.count) +
            (barGap * (azraBars.count - 1));

        CGFloat startX = width - totalBarsWidth - 12;

        for (NSInteger i = 0; i < azraBars.count; i++) {
            UIView *bar = azraBars[i];

            bar.frame = CGRectMake(
                startX + i * (barWidth + barGap),
                centerY - 8,
                barWidth,
                16
            );

            bar.layer.cornerRadius = barWidth / 2.0;
            bar.layer.masksToBounds = YES;
        }
    };

    if (animated) {
        [UIView animateWithDuration:0.3
                              delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState |
                                    UIViewAnimationOptionCurveEaseInOut
                         animations:updates
                         completion:nil];
    } else {
        updates();
    }
}

#pragma mark - Smooth content transitions

static void AZRASetContentVisibility(
    BOOL showMusic,
    BOOL showBattery,
    BOOL showHotspot
) {
    if (!azraCapsule) return;

    NSUInteger generation = ++azraContentGeneration;

    NSMutableArray<UIView *> *musicViews = [NSMutableArray array];

    if (azraMusicIcon) [musicViews addObject:azraMusicIcon];
    if (azraTitle) [musicViews addObject:azraTitle];

    NSMutableArray<UIView *> *batteryViews = [NSMutableArray array];

    if (azraChargingLabel) [batteryViews addObject:azraChargingLabel];
    if (azraBatteryRing) [batteryViews addObject:azraBatteryRing];
    if (azraBatteryPercent) [batteryViews addObject:azraBatteryPercent];

    if (azraHotspotLabel) {
        azraHotspotLabel.hidden = NO;
    }

    for (UIView *view in musicViews) view.hidden = NO;
    for (UIView *view in batteryViews) view.hidden = NO;

    [UIView animateWithDuration:0.4
                          delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState |
                                UIViewAnimationOptionCurveEaseInOut
                     animations:^{

        for (UIView *view in musicViews) {
            view.alpha = showMusic ? 1.0 : 0.0;
        }

        for (UIView *view in batteryViews) {
            view.alpha = showBattery ? 1.0 : 0.0;
        }

        azraHotspotLabel.alpha = showHotspot ? 1.0 : 0.0;

    } completion:^(BOOL finished) {

        if (generation != azraContentGeneration) return;

        if (!showMusic) {
            for (UIView *view in musicViews) view.hidden = YES;
        }

        if (!showBattery) {
            for (UIView *view in batteryViews) view.hidden = YES;
        }

        if (!showHotspot) {
            azraHotspotLabel.hidden = YES;
        }
    }];
}

#pragma mark - UI refresh

static void AZRARefreshUI(void) {
    if (!azraCapsule) return;

    AZRAUpdateLockVisibility();

    azraCapsule.hidden = NO;
    azraCapsule.backgroundColor = UIColor.blackColor;

    BOOL chargingMode = AZRAUpdateBattery();

    BOOL musicAvailable =
        azraIsPlaying &&
        azraTrackTitle.length > 0;

    BOOL showHotspot = NO;
    BOOL musicMode = NO;

    /*
     * Priority:
     * 1. Hotspot prelude during the first three seconds of playback.
     * 2. Music after the prelude.
     * 3. Hotspot when music is not playing.
     * 4. Charging notice when neither music nor hotspot is shown.
     */

    if (azraHotspotConnected) {
        if (azraIsPlaying) {
            if (azraHotspotPreludeActive) {
                showHotspot = YES;
            } else if (azraHotspotPreludeConsumed) {
                musicMode = musicAvailable;
            } else {
                AZRAStartHotspotPrelude();
                showHotspot = YES;
            }
        } else {
            showHotspot = YES;
        }
    } else {
        musicMode = musicAvailable;
    }

    BOOL showBattery =
        !showHotspot &&
        !musicMode &&
        chargingMode;

    if (musicMode) {
        azraMusicIcon.image = AZRAGetMusicIcon();
        azraMusicIcon.tintColor = UIColor.clearColor;

        azraTitle.text = azraExpanded && azraArtist.length
            ? [NSString stringWithFormat:@"%@ — %@",
               azraTrackTitle, azraArtist]
            : azraTrackTitle;

        AZRAStartEqualizer();
    } else {
        AZRAStopEqualizer();
    }

    AZRASetContentVisibility(
        musicMode,
        showBattery,
        showHotspot
    );

    AZRAUpdateLayout(YES);
}

#pragma mark - Controller

@interface AZRAIslandController : UIViewController
@end

@implementation AZRAIslandController

- (void)viewDidLoad {
    [super viewDidLoad];

    self.view.backgroundColor = UIColor.clearColor;

    azraCapsule = [[UIView alloc] initWithFrame:CGRectZero];
    azraCapsule.backgroundColor = UIColor.blackColor;
    azraCapsule.clipsToBounds = YES;

    [self.view addSubview:azraCapsule];

    azraMusicIcon = [[UIImageView alloc] initWithFrame:CGRectZero];
    azraMusicIcon.contentMode = UIViewContentModeScaleAspectFit;
    azraMusicIcon.clipsToBounds = YES;
    azraMusicIcon.alpha = 0;
    [azraCapsule addSubview:azraMusicIcon];

    azraTitle = [[UILabel alloc] initWithFrame:CGRectZero];
    azraTitle.textColor = UIColor.whiteColor;
    azraTitle.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    azraTitle.lineBreakMode = NSLineBreakByTruncatingTail;
    azraTitle.alpha = 0;
    [azraCapsule addSubview:azraTitle];

    AZRACreateBatteryRing();

    azraChargingLabel.alpha = 0;
    azraBatteryRing.alpha = 0;
    azraBatteryPercent.alpha = 0;

    azraHotspotLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    azraHotspotLabel.textColor = UIColor.whiteColor;
    azraHotspotLabel.font = [UIFont boldSystemFontOfSize:10];
    azraHotspotLabel.text = @"HOTSPOT";
    azraHotspotLabel.textAlignment = NSTextAlignmentCenter;
    azraHotspotLabel.alpha = 0;
    azraHotspotLabel.hidden = YES;
    [azraCapsule addSubview:azraHotspotLabel];

    azraBars = [NSMutableArray array];

    for (NSInteger i = 0; i < 4; i++) {
        UIView *bar = [[UIView alloc] initWithFrame:CGRectZero];
        bar.backgroundColor = UIColor.systemGreenColor;
        bar.hidden = YES;
        bar.layer.cornerRadius = 1.25;
        bar.layer.masksToBounds = YES;

        [azraCapsule addSubview:bar];
        [azraBars addObject:bar];
    }

    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc]
            initWithTarget:self
            action:@selector(toggleIsland)];

    UILongPressGestureRecognizer *longPress =
        [[UILongPressGestureRecognizer alloc]
            initWithTarget:self
            action:@selector(handleLongPress:)];

    longPress.minimumPressDuration = 0.25;
    longPress.cancelsTouchesInView = YES;
    longPress.allowableMovement = 18;

    [tap requireGestureRecognizerToFail:longPress];

    [azraCapsule addGestureRecognizer:tap];
    [azraCapsule addGestureRecognizer:longPress];

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;

    [center addObserver:self
               selector:@selector(batteryChanged:)
                   name:UIDeviceBatteryLevelDidChangeNotification
                 object:nil];

    [center addObserver:self
               selector:@selector(batteryChanged:)
                   name:UIDeviceBatteryStateDidChangeNotification
                 object:nil];

    [center addObserver:self
               selector:@selector(lockStateChanged:)
                   name:NSNotificationName(@"SBLockStateChangedNotification")
                 object:nil];

    AZRAUpdateLayout(NO);
    AZRARefreshUI();
}

- (void)batteryChanged:(NSNotification *)notification {
    AZRARefreshUI();
}

- (void)lockStateChanged:(NSNotification *)notification {
    AZRAUpdateLockVisibility();
    AZRARefreshUI();
}

- (void)toggleIsland {
    azraExpanded = !azraExpanded;

    AZRAUpdateLayout(YES);
    AZRARefreshUI();
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;

    if (!azraIsPlaying || !azraNowPlayingBundleID.length) return;

    AZRAOpenCurrentPlayer();
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

@end

#pragma mark - Preferences observer

static void AZRAPreferencesChanged(
    CFNotificationCenterRef center,
    void *observer,
    CFStringRef name,
    const void *object,
    CFDictionaryRef userInfo
) {
    dispatch_async(dispatch_get_main_queue(), ^{
        AZRALoadPreferences();
        AZRAUpdateLockVisibility();
        AZRAUpdateLayout(YES);
        AZRARefreshUI();
    });
}

#pragma mark - Initialize

%ctor {
    if (![NSBundle.mainBundle.bundleIdentifier
          isEqualToString:@"com.apple.springboard"]) {
        return;
    }

    UIDevice.currentDevice.batteryMonitoringEnabled = YES;

    AZRARegisterLockNotifications();

    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{

        AZRALoadPreferences();

        azraWindow = [[AZRAIslandWindow alloc]
            initWithFrame:UIScreen.mainScreen.bounds];

        azraWindow.windowLevel = UIWindowLevelStatusBar + 1;
        azraWindow.backgroundColor = UIColor.clearColor;
        azraWindow.rootViewController = [AZRAIslandController new];

        AZRAPreparePlayerLauncher();

        AZRAUpdateLockVisibility();

        azraWindow.hidden = azraIsLocked && !azraShowOnLockScreen;

        AZRAInitializeMediaRemote();

        AZRAUpdateHotspot();
        AZRARefreshUI();

        AZRAScheduleMediaRefresh();
        AZRAScheduleLockStateRefresh();
        AZRAScheduleHotspotRefresh();

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            NULL,
            AZRAPreferencesChanged,
            CFSTR("com.azra.island/preferences.changed"),
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );
    });
}
