
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <CoreFoundation/CoreFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <math.h>

// =====================================
// UI
// =====================================

static UIWindow *azraWindow;
static UIView *azraCapsule;

static UILabel *azraTitle;
static UIImageView *azraMusicIcon;

static UILabel *azraChargingLabel;
static UILabel *azraBatteryPercent;
static UIView *azraBatteryRing;

static CAShapeLayer *azraBatteryTrack;
static CAShapeLayer *azraBatteryProgress;

static NSMutableArray<UIView *> *azraBars;

// =====================================
// State
// =====================================

static BOOL azraExpanded = NO;
static BOOL azraIsCharging = NO;
static BOOL azraIsPlaying = NO;
static BOOL azraEqualizerRunning = NO;

static BOOL azraBatteryInitialized = NO;
static BOOL azraPreviousCharging = NO;
static BOOL azraChargingNoticeActive = NO;

static NSInteger azraBatteryLevel = -1;
static NSUInteger azraBatteryTimerGeneration = 0;

static NSString *azraTrackTitle = nil;
static NSString *azraArtist = nil;
static NSString *azraNowPlayingBundleID = nil;

static CGFloat azraWidth = 180;
static CGFloat azraHeight = 38;
static CGFloat azraHorizontal = 0;
static CGFloat azraVertical = 12;
static CGFloat azraRadius = 19;

// =====================================
// MediaRemote
// =====================================

typedef void (^AZRAMediaInfoBlock)(CFDictionaryRef);
typedef void (^AZRAMediaPlayingBlock)(Boolean);
typedef void (^AZRAMediaPIDBlock)(int);
typedef void (^AZRAMediaDisplayIDBlock)(NSString *);

typedef void (*AZRAGetInfoFunction)(
    dispatch_queue_t, AZRAMediaInfoBlock
);

typedef void (*AZRAGetPlayingFunction)(
    dispatch_queue_t, AZRAMediaPlayingBlock
);

typedef void (*AZRAGetPIDFunction)(
    dispatch_queue_t, AZRAMediaPIDBlock
);

typedef void (*AZRAGetDisplayIDFunction)(
    dispatch_queue_t, AZRAMediaDisplayIDBlock
);

static AZRAGetInfoFunction AZRAGetInfo = NULL;
static AZRAGetPlayingFunction AZRAGetPlaying = NULL;
static AZRAGetPIDFunction AZRAGetPID = NULL;
static AZRAGetDisplayIDFunction AZRAGetDisplayID = NULL;

static void AZRARefreshUI(void);
static void AZRAUpdateMedia(void);
static void AZRAScheduleMediaRefresh(void);

// =====================================
// Window
// =====================================

@interface AZRAIslandWindow : UIWindow
@end

@implementation AZRAIslandWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!azraCapsule || azraCapsule.hidden) {
        return nil;
    }

    CGPoint converted = [azraCapsule convertPoint:point fromView:self];

    if (![azraCapsule pointInside:converted withEvent:event]) {
        return nil;
    }

    return [super hitTest:point withEvent:event];
}

@end

// =====================================
// Preferences
// =====================================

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

    azraWidth = MAX(100, azraWidth);
    azraHeight = MAX(25, azraHeight);
    azraRadius = MAX(0, azraRadius);
}

// =====================================
// Music icons
// =====================================

static UIImage *AZRAMakeSpotifyIcon(void) {
    CGFloat size = 72;

    UIGraphicsBeginImageContextWithOptions(
        CGSizeMake(size, size), NO, 0
    );

    CGContextRef context = UIGraphicsGetCurrentContext();

    if (!context) {
        UIGraphicsEndImageContext();
        return nil;
    }

    [UIColor.whiteColor setFill];

    CGContextFillEllipseInRect(
        context, CGRectMake(2, 2, size - 4, size - 4)
    );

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
    CGFloat size = 48;

    UIGraphicsBeginImageContextWithOptions(
        CGSizeMake(size, size), NO, 0
    );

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
    if (AZRAIsSpotifyBundleID(azraNowPlayingBundleID)) {
        return AZRAMakeSpotifyIcon();
    }

    return AZRAMakeGenericPlayerIcon();
}

// =====================================
// Player identification
// =====================================

static void AZRASetNowPlayingBundleID(NSString *bundleID) {
    if (![bundleID isKindOfClass:NSString.class] ||
        !bundleID.length) {
        return;
    }

    if ([azraNowPlayingBundleID isEqualToString:bundleID]) {
        return;
    }

    azraNowPlayingBundleID = [bundleID copy];

    dispatch_async(dispatch_get_main_queue(), ^{
        if (azraMusicIcon && azraIsPlaying) {
            azraMusicIcon.image = AZRAGetMusicIcon();
        }
    });
}

static void AZRAUpdateApplicationIcon(int pid) {
    if (pid <= 0) return;

    Class controllerClass =
        NSClassFromString(@"SBApplicationController");

    if (!controllerClass) return;

    id controller =
        ((id (*)(id, SEL))objc_msgSend)(
            controllerClass,
            NSSelectorFromString(@"sharedInstance")
        );

    if (!controller) return;

    SEL selector = NSSelectorFromString(@"applicationWithPID:");

    if (![controller respondsToSelector:selector]) return;

    id app =
        ((id (*)(id, SEL, int))objc_msgSend)(
            controller, selector, pid
        );

    if (!app) return;

    SEL bundleSelector = NSSelectorFromString(@"bundleIdentifier");

    if (![app respondsToSelector:bundleSelector]) return;

    NSString *bundleID =
        ((id (*)(id, SEL))objc_msgSend)(app, bundleSelector);

    AZRASetNowPlayingBundleID(bundleID);
}

// =====================================
// Open active music player
// =====================================

static BOOL AZRAOpenPlayerUsingClass(
    NSString *className,
    NSString *sharedSelector,
    NSString *launchSelector,
    BOOL hasBooleanArgument
) {
    if (!azraNowPlayingBundleID.length) return NO;

    Class cls = NSClassFromString(className);
    if (!cls) return NO;

    SEL sharedSEL = NSSelectorFromString(sharedSelector);
    if (![cls respondsToSelector:sharedSEL]) return NO;

    id instance =
        ((id (*)(id, SEL))objc_msgSend)(cls, sharedSEL);

    if (!instance) return NO;

    SEL launchSEL = NSSelectorFromString(launchSelector);
    if (![instance respondsToSelector:launchSEL]) return NO;

    if (hasBooleanArgument) {
        ((BOOL (*)(id, SEL, id, BOOL))objc_msgSend)(
            instance,
            launchSEL,
            azraNowPlayingBundleID,
            NO
        );
    } else {
        ((BOOL (*)(id, SEL, id))objc_msgSend)(
            instance,
            launchSEL,
            azraNowPlayingBundleID
        );
    }

    return YES;
}

static void AZRAOpenCurrentPlayer(void) {
    if (!azraNowPlayingBundleID.length) {
        AZRAUpdateMedia();
        return;
    }

    // Preferred: SpringBoard workspace
    if (AZRAOpenPlayerUsingClass(
        @"SBMainWorkspace",
        @"sharedInstance",
        @"launchApplicationWithBundleIdentifier:",
        NO
    )) {
        return;
    }

    // Alternative SpringBoard launcher
    if (AZRAOpenPlayerUsingClass(
        @"SBUIController",
        @"sharedInstance",
        @"launchApplicationWithIdentifier:suspended:",
        YES
    )) {
        return;
    }

    // Last fallback: Launch Services
    AZRAOpenPlayerUsingClass(
        @"LSApplicationWorkspace",
        @"defaultWorkspace",
        @"openApplicationWithBundleID:",
        NO
    );
}

// =====================================
// Battery timer
// =====================================

static BOOL AZRAIsDeviceCharging(void) {
    UIDeviceBatteryState state = UIDevice.currentDevice.batteryState;

    return state == UIDeviceBatteryStateCharging ||
           state == UIDeviceBatteryStateFull;
}

static void AZRAScheduleBatteryNotice(void) {
    NSUInteger generation = ++azraBatteryTimerGeneration;

    azraChargingNoticeActive = YES;

    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW,
                      (int64_t)(3 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{

        if (generation != azraBatteryTimerGeneration) {
            return;
        }

        azraChargingNoticeActive = NO;
        AZRARefreshUI();
    });
}

// =====================================
// Battery ring geometry
// =====================================

static void AZRAUpdateBatteryRingGeometry(void) {
    if (!azraBatteryRing ||
        !azraBatteryTrack ||
        !azraBatteryProgress) {
        return;
    }

    CGRect bounds = azraBatteryRing.bounds;

    if (CGRectIsEmpty(bounds)) return;

    CGFloat lineWidth = 2.5;
    CGFloat radius = (MIN(bounds.size.width, bounds.size.height)
                      - lineWidth) / 2.0;

    CGPoint center = CGPointMake(
        CGRectGetMidX(bounds),
        CGRectGetMidY(bounds)
    );

    // Both layers use exactly the same circular path.
    // The path starts at 12 o'clock and proceeds clockwise.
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
        ? azraBatteryLevel / 100.0
        : 0;

    progress = MIN(1.0, MAX(0.0, progress));

    azraBatteryPercent.text = azraBatteryLevel >= 0
        ? [NSString stringWithFormat:@"%ld%%",
           (long)azraBatteryLevel]
        : @"--%";

    // Update the geometry before changing the progress.
    AZRAUpdateBatteryRingGeometry();

    azraBatteryProgress.strokeEnd = progress;
    azraBatteryProgress.strokeStart = 0;
    azraBatteryProgress.strokeColor =
        UIColor.systemGreenColor.CGColor;
}

// =====================================
// Battery state
// =====================================

static BOOL AZRAUpdateBattery(void) {
    UIDevice *device = UIDevice.currentDevice;

    CGFloat level = device.batteryLevel;

    azraBatteryLevel = level < 0
        ? -1 : (NSInteger)round(level * 100);

    BOOL charging = AZRAIsDeviceCharging();

    if (!azraBatteryInitialized) {
        azraBatteryInitialized = YES;
        azraPreviousCharging = charging;

        if (charging) {
            AZRAScheduleBatteryNotice();
        }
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

    azraBatteryRing.hidden = !showBattery;
    azraBatteryPercent.hidden = !showBattery;
    azraChargingLabel.hidden = !showBattery;

    if (showBattery) {
        azraChargingLabel.text =
            device.batteryState == UIDeviceBatteryStateFull
            ? @"FULL"
            : @"CHARGING";
    }

    return showBattery;
}

// =====================================
// Equalizer
// =====================================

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
            [CAKeyframeAnimation animationWithKeyPath:
                @"transform.scale.y"];

        animation.values = patterns[i % patterns.count];
        animation.keyTimes = keyTimes;

        animation.duration =
            1.8 + (arc4random_uniform(80) / 100.0);

        animation.autoreverses = YES;
        animation.repeatCount = HUGE_VALF;
        animation.calculationMode = kCAAnimationCubic;

        animation.timingFunction =
            [CAMediaTimingFunction functionWithName:
                kCAMediaTimingFunctionEaseInEaseOut];

        [bar.layer addAnimation:animation
                         forKey:@"azra.equalizer"];
    }
}

// =====================================
// Media metadata
// =====================================

static NSString *AZRAStringFromDictionary(
    NSDictionary *dictionary,
    NSArray<NSString *> *keys
) {
    for (NSString *key in keys) {
        id value = dictionary[key];

        if ([value isKindOfClass:NSString.class] &&
            [value length] > 0) {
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

        if ([value isKindOfClass:NSString.class] &&
            [value length] > 0) {
            return value;
        }
    }

    return nil;
}

static void AZRAUpdateMedia(void) {
    if (!AZRAGetInfo || !AZRAGetPlaying) return;

    if (AZRAGetDisplayID) {
        AZRAGetDisplayID(
            dispatch_get_main_queue(),
            ^(NSString *displayID) {
                if (displayID.length) {
                    AZRASetNowPlayingBundleID(displayID);
                }
            }
        );
    }

    if (AZRAGetPID) {
        AZRAGetPID(
            dispatch_get_main_queue(),
            ^(int pid) {
                AZRAUpdateApplicationIcon(pid);
            }
        );
    }

    AZRAGetPlaying(
        dispatch_get_main_queue(),
        ^(Boolean playing) {

        AZRAGetInfo(
            dispatch_get_main_queue(),
            ^(CFDictionaryRef rawInfo) {

            NSDictionary *info = rawInfo
                ? (__bridge NSDictionary *)rawInfo
                : nil;

            NSString *title = nil;
            NSString *artist = nil;

            if (info) {
                title = AZRAStringFromDictionary(
                    info,
                    @[
                        @"kMRMediaRemoteNowPlayingInfoTitle",
                        @"title",
                        @"Title"
                    ]
                );

                artist = AZRAStringFromDictionary(
                    info,
                    @[
                        @"kMRMediaRemoteNowPlayingInfoArtist",
                        @"artist",
                        @"Artist"
                    ]
                );

                NSString *bundleID =
                    AZRAFindBundleIDInInfo(info);

                if (bundleID.length) {
                    AZRASetNowPlayingBundleID(bundleID);
                }
            }

            dispatch_async(dispatch_get_main_queue(), ^{
                azraIsPlaying = playing;
                azraTrackTitle = [title copy];
                azraArtist = [artist copy];

                AZRARefreshUI();
            });
        });
    });
}

// =====================================
// Initialize MediaRemote
// =====================================

static void AZRAInitializeMediaRemote(void) {
    void *handle = dlopen(
        "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
        RTLD_NOW
    );

    if (!handle) return;

    AZRAGetInfo = (AZRAGetInfoFunction)dlsym(
        handle, "MRMediaRemoteGetNowPlayingInfo"
    );

    AZRAGetPlaying = (AZRAGetPlayingFunction)dlsym(
        handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying"
    );

    AZRAGetPID = (AZRAGetPIDFunction)dlsym(
        handle, "MRMediaRemoteGetNowPlayingApplicationPID"
    );

    AZRAGetDisplayID = (AZRAGetDisplayIDFunction)dlsym(
        handle, "MRMediaRemoteGetNowPlayingApplicationDisplayID"
    );

    AZRAUpdateMedia();
}

// =====================================
// Periodic media refresh
// =====================================

static void AZRAScheduleMediaRefresh(void) {
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW,
                      (int64_t)(2 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{

        AZRAUpdateMedia();
        AZRAScheduleMediaRefresh();
    });
}

// =====================================
// Battery ring creation
// =====================================

static void AZRACreateBatteryRing(void) {
    azraBatteryRing =
        [[UIView alloc] initWithFrame:CGRectZero];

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
    azraBatteryProgress.strokeColor =
        UIColor.systemGreenColor.CGColor;
    azraBatteryProgress.lineWidth = 2.5;
    azraBatteryProgress.lineCap = kCALineCapRound;
    azraBatteryProgress.strokeStart = 0;
    azraBatteryProgress.strokeEnd = 0;

    [azraBatteryRing.layer addSublayer:azraBatteryTrack];
    [azraBatteryRing.layer addSublayer:azraBatteryProgress];

    azraBatteryPercent =
        [[UILabel alloc] initWithFrame:CGRectZero];

    azraBatteryPercent.textColor = UIColor.whiteColor;
    azraBatteryPercent.font =
        [UIFont boldSystemFontOfSize:11];
    azraBatteryPercent.textAlignment = NSTextAlignmentLeft;

    azraChargingLabel =
        [[UILabel alloc] initWithFrame:CGRectZero];

    azraChargingLabel.textColor = UIColor.systemGreenColor;
    azraChargingLabel.font =
        [UIFont boldSystemFontOfSize:10];
    azraChargingLabel.text = @"CHARGING";

    [azraCapsule addSubview:azraChargingLabel];
    [azraCapsule addSubview:azraBatteryRing];
    [azraCapsule addSubview:azraBatteryPercent];
}

// =====================================
// Layout
// =====================================

static void AZRAUpdateLayout(BOOL animated) {
    if (!azraWindow || !azraCapsule) return;

    CGRect screen = azraWindow.bounds;

    CGFloat width = azraWidth;

    if (azraExpanded) {
        width = MIN(azraWidth + 100, screen.size.width - 20);
    }

    CGFloat height = azraHeight;

    CGFloat x =
        (screen.size.width - width) / 2.0 + azraHorizontal;

    CGFloat y = azraVertical;

    x = MAX(10, MIN(x, screen.size.width - width - 10));
    y = MAX(0, MIN(y, screen.size.height - height));

    CGRect frame = CGRectMake(x, y, width, height);

    void (^updates)(void) = ^{
        azraCapsule.frame = frame;

        azraCapsule.layer.cornerRadius =
            MIN(azraRadius, height / 2.0);

        CGFloat centerY = height / 2.0;

        azraMusicIcon.frame =
            CGRectMake(12, centerY - 10, 20, 20);

        azraTitle.frame =
            CGRectMake(40, 0, width - 100, height);

        azraChargingLabel.frame =
            CGRectMake(12, 0, width - 90, height);

        // Battery ring container
        azraBatteryRing.frame =
            CGRectMake(width - 72, centerY - 12, 24, 24);

        // Percentage to the right of the ring
        azraBatteryPercent.frame =
            CGRectMake(width - 43, 0, 36, height);

        // Recalculate both circular paths using the new bounds.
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
                            options:UIViewAnimationOptionCurveEaseInOut
                         animations:updates
                         completion:nil];
    } else {
        updates();
    }
}

// =====================================
// UI state
// =====================================

static void AZRARefreshUI(void) {
    if (!azraCapsule) return;

    azraCapsule.hidden = NO;
    azraCapsule.backgroundColor = UIColor.blackColor;

    // Charging has priority for the first 3 seconds.
    BOOL chargingMode = AZRAUpdateBattery();

    BOOL musicMode =
        !chargingMode &&
        azraIsPlaying &&
        azraTrackTitle.length > 0;

    if (chargingMode) {
        AZRAStopEqualizer();

        azraChargingLabel.hidden = NO;
        azraBatteryRing.hidden = NO;
        azraBatteryPercent.hidden = NO;

        azraMusicIcon.hidden = YES;
        azraTitle.hidden = YES;
    }
    else if (musicMode) {
        azraChargingLabel.hidden = YES;
        azraBatteryRing.hidden = YES;
        azraBatteryPercent.hidden = YES;

        azraMusicIcon.hidden = NO;
        azraTitle.hidden = NO;

        azraMusicIcon.image = AZRAGetMusicIcon();
        azraMusicIcon.tintColor = UIColor.clearColor;

        azraTitle.text = azraExpanded && azraArtist.length
            ? [NSString stringWithFormat:@"%@ — %@",
               azraTrackTitle, azraArtist]
            : azraTrackTitle;

        AZRAStartEqualizer();
    }
    else {
        azraChargingLabel.hidden = YES;
        azraBatteryRing.hidden = YES;
        azraBatteryPercent.hidden = YES;

        azraMusicIcon.hidden = YES;
        azraTitle.hidden = YES;

        AZRAStopEqualizer();
    }

    AZRAUpdateLayout(YES);
}

// =====================================
// Controller
// =====================================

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

    azraMusicIcon =
        [[UIImageView alloc] initWithFrame:CGRectZero];

    azraMusicIcon.contentMode =
        UIViewContentModeScaleAspectFit;

    azraMusicIcon.clipsToBounds = YES;

    [azraCapsule addSubview:azraMusicIcon];

    azraTitle =
        [[UILabel alloc] initWithFrame:CGRectZero];

    azraTitle.textColor = UIColor.whiteColor;
    azraTitle.font =
        [UIFont systemFontOfSize:11
                          weight:UIFontWeightSemibold];

    azraTitle.lineBreakMode =
        NSLineBreakByTruncatingTail;

    [azraCapsule addSubview:azraTitle];

    AZRACreateBatteryRing();

    // Equalizer bars
    azraBars = [NSMutableArray array];

    for (NSInteger i = 0; i < 4; i++) {
        UIView *bar =
            [[UIView alloc] initWithFrame:CGRectZero];

        bar.backgroundColor = UIColor.systemGreenColor;
        bar.hidden = YES;
        bar.layer.cornerRadius = 1.25;
        bar.layer.masksToBounds = YES;

        [azraCapsule addSubview:bar];
        [azraBars addObject:bar];
    }

    // Short tap: expand / collapse
    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc]
            initWithTarget:self
            action:@selector(toggleIsland)];

    // Long press: open the active music player
    UILongPressGestureRecognizer *longPress =
        [[UILongPressGestureRecognizer alloc]
            initWithTarget:self
            action:@selector(handleLongPress:)];

    longPress.minimumPressDuration = 0.55;
    longPress.cancelsTouchesInView = YES;

    // Prevent a long press from also triggering the short tap.
    [tap requireGestureRecognizerToFail:longPress];

    [azraCapsule addGestureRecognizer:tap];
    [azraCapsule addGestureRecognizer:longPress];

    NSNotificationCenter *center =
        NSNotificationCenter.defaultCenter;

    [center addObserver:self
               selector:@selector(batteryChanged:)
                   name:UIDeviceBatteryLevelDidChangeNotification
                 object:nil];

    [center addObserver:self
               selector:@selector(batteryChanged:)
                   name:UIDeviceBatteryStateDidChangeNotification
                 object:nil];

    AZRAUpdateLayout(NO);
    AZRARefreshUI();
}

- (void)batteryChanged:(NSNotification *)notification {
    AZRARefreshUI();
}

- (void)toggleIsland {
    azraExpanded = !azraExpanded;

    AZRAUpdateLayout(YES);
    AZRARefreshUI();
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        // Only launch a player when media is active.
        if (azraIsPlaying && azraNowPlayingBundleID.length) {
            AZRAOpenCurrentPlayer();
        }
    }
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

@end

// =====================================
// Preferences observer
// =====================================

static void AZRAPreferencesChanged(
    CFNotificationCenterRef center,
    void *observer,
    CFStringRef name,
    const void *object,
    CFDictionaryRef userInfo
) {
    dispatch_async(dispatch_get_main_queue(), ^{
        AZRALoadPreferences();
        AZRAUpdateLayout(YES);
        AZRARefreshUI();
    });
}

// =====================================
// Initialize
// =====================================

%ctor {
    if (![NSBundle.mainBundle.bundleIdentifier
          isEqualToString:@"com.apple.springboard"]) {
        return;
    }

    UIDevice.currentDevice.batteryMonitoringEnabled = YES;

    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW,
                      (int64_t)(2 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{

        AZRALoadPreferences();

        azraWindow =
            [[AZRAIslandWindow alloc]
                initWithFrame:UIScreen.mainScreen.bounds];

        azraWindow.windowLevel = UIWindowLevelStatusBar + 1;
        azraWindow.backgroundColor = UIColor.clearColor;

        azraWindow.rootViewController =
            [AZRAIslandController new];

        azraWindow.hidden = NO;

        AZRAInitializeMediaRemote();
        AZRARefreshUI();

        AZRAScheduleMediaRefresh();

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
