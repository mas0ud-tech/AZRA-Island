
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <CoreFoundation/CoreFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <math.h>

static UIWindow *azraWindow;
static UIView *azraCapsule;
static UILabel *azraTitle;
static UIImageView *azraMusicIcon;
static UIView *azraBatteryView;
static UIView *azraBatteryFill;
static UILabel *azraBatteryPercent;
static UILabel *azraChargingLabel;
static NSMutableArray<UIView *> *azraBars;

static BOOL azraExpanded = NO;
static BOOL azraIsCharging = NO;
static BOOL azraIsPlaying = NO;
static BOOL azraEqualizerRunning = NO;
static BOOL azraBatteryInitialized = NO;
static BOOL azraPreviousCharging = NO;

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

typedef void (^AZRAMediaInfoBlock)(CFDictionaryRef);
typedef void (^AZRAMediaPlayingBlock)(Boolean);
typedef void (^AZRAMediaPIDBlock)(int);

typedef void (*AZRAGetInfoFunction)(
    dispatch_queue_t, AZRAMediaInfoBlock
);
typedef void (*AZRAGetPlayingFunction)(
    dispatch_queue_t, AZRAMediaPlayingBlock
);
typedef void (*AZRAGetPIDFunction)(
    dispatch_queue_t, AZRAMediaPIDBlock
);

static AZRAGetInfoFunction AZRAGetInfo = NULL;
static AZRAGetPlayingFunction AZRAGetPlaying = NULL;
static AZRAGetPIDFunction AZRAGetPID = NULL;

static void AZRARefreshUI(void);

// =====================================
// Window
// =====================================

@interface AZRAIslandWindow : UIWindow
@end

@implementation AZRAIslandWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!azraCapsule || azraCapsule.hidden) return nil;

    CGPoint converted =
        [azraCapsule convertPoint:point fromView:self];

    if (![azraCapsule pointInside:converted withEvent:event])
        return nil;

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
}

// =====================================
// Application Icon
// =====================================

static UIImage *AZRAGetApplicationIcon(NSString *bundleID) {
    if (!bundleID.length) return nil;

    Class controllerClass =
        NSClassFromString(@"SBApplicationController");

    if (!controllerClass) return nil;

    id controller =
        ((id (*)(id, SEL))objc_msgSend)(
            controllerClass,
            NSSelectorFromString(@"sharedInstance")
        );

    if (!controller) return nil;

    SEL appSelector =
        NSSelectorFromString(@"applicationWithBundleIdentifier:");

    if (![controller respondsToSelector:appSelector]) return nil;

    id app =
        ((id (*)(id, SEL, id))objc_msgSend)(
            controller, appSelector, bundleID
        );

    if (!app) return nil;

    SEL iconSelector = NSSelectorFromString(@"icon");

    if (![app respondsToSelector:iconSelector]) return nil;

    id icon =
        ((id (*)(id, SEL))objc_msgSend)(app, iconSelector);

    if ([icon isKindOfClass:UIImage.class]) return icon;
    if (!icon) return nil;

    SEL imageSelector = NSSelectorFromString(@"getIconImage:");

    if ([icon respondsToSelector:imageSelector]) {
        UIImage *image =
            ((id (*)(id, SEL, int))objc_msgSend)(
                icon, imageSelector, 2
            );

        if ([image isKindOfClass:UIImage.class]) return image;
    }

    SEL generateSelector =
        NSSelectorFromString(@"generateIconImage:");

    if ([icon respondsToSelector:generateSelector]) {
        UIImage *image =
            ((id (*)(id, SEL, int))objc_msgSend)(
                icon, generateSelector, 2
            );

        if ([image isKindOfClass:UIImage.class]) return image;
    }

    return nil;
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

    SEL pidSelector = NSSelectorFromString(@"applicationWithPID:");

    if (![controller respondsToSelector:pidSelector]) return;

    id app =
        ((id (*)(id, SEL, int))objc_msgSend)(
            controller, pidSelector, pid
        );

    if (!app) return;

    SEL bundleSelector =
        NSSelectorFromString(@"bundleIdentifier");

    if (![app respondsToSelector:bundleSelector]) return;

    NSString *bundleID =
        ((id (*)(id, SEL))objc_msgSend)(
            app, bundleSelector
        );

    if (![bundleID isKindOfClass:NSString.class] ||
        !bundleID.length) return;

    azraNowPlayingBundleID = [bundleID copy];

    UIImage *icon = AZRAGetApplicationIcon(bundleID);

    if (icon && azraMusicIcon) {
        azraMusicIcon.image = icon;
        azraMusicIcon.tintColor = UIColor.clearColor;
    }
}

// =====================================
// Battery
// =====================================

static void AZRAUpdateBattery(void) {
    UIDevice *device = UIDevice.currentDevice;

    CGFloat level = device.batteryLevel;

    azraBatteryLevel = level < 0
        ? -1 : (NSInteger)round(level * 100);

    UIDeviceBatteryState state = device.batteryState;

    BOOL charging =
        state == UIDeviceBatteryStateCharging ||
        state == UIDeviceBatteryStateFull;

    NSTimeInterval now =
        [NSDate timeIntervalSinceReferenceDate];

    // Detect initial state or a new charging session.
    if (!azraBatteryInitialized) {
        azraBatteryInitialized = YES;

        if (charging) {
            azraBatteryTimerGeneration++;
        }
    } else if (charging && !azraPreviousCharging) {
        azraBatteryTimerGeneration++;
    }

    azraPreviousCharging = charging;
    azraIsCharging = charging;

    if (!azraBatteryView) return;

    azraBatteryPercent.text = azraBatteryLevel >= 0
        ? [NSString stringWithFormat:@"%ld%%",
           (long)azraBatteryLevel]
        : @"--%";

    CGFloat progress = azraBatteryLevel >= 0
        ? azraBatteryLevel / 100.0 : 0;

    CGRect fillFrame = azraBatteryFill.frame;
    fillFrame.size.width =
        MAX(0, (azraBatteryView.bounds.size.width - 4) * progress);

    azraBatteryFill.frame = fillFrame;

    BOOL showBattery =
        charging &&
        !azraIsPlaying &&
        azraBatteryTimerGeneration > 0;

    // The timer is scheduled only on a charging transition.
    // A generation token prevents an old timer hiding a new session.
    static NSUInteger scheduledGeneration = 0;

    if (charging &&
        scheduledGeneration != azraBatteryTimerGeneration) {

        scheduledGeneration = azraBatteryTimerGeneration;

        NSUInteger thisGeneration = scheduledGeneration;

        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW,
                          (int64_t)(3 * NSEC_PER_SEC)),
            dispatch_get_main_queue(), ^{

            if (thisGeneration != azraBatteryTimerGeneration)
                return;

            AZRARefreshUI();
        });
    }

    // Use the charging transition timestamp.
    static NSTimeInterval chargingStartedAt = 0;

    if (charging && chargingStartedAt == 0) {
        chargingStartedAt = now;
    }

    if (!charging) {
        chargingStartedAt = 0;
    }

    showBattery =
        charging &&
        !azraIsPlaying &&
        chargingStartedAt > 0 &&
        (now - chargingStartedAt) < 3.0;

    azraBatteryView.hidden = !showBattery;
    azraBatteryPercent.hidden = !showBattery;
    azraChargingLabel.hidden = !showBattery;

    if (showBattery) {
        azraBatteryFill.backgroundColor = UIColor.systemGreenColor;
        azraChargingLabel.text =
            state == UIDeviceBatteryStateFull ? @"FULL" : @"CHARGING";
    }
}

// =====================================
// Equalizer
// =====================================

static void AZRAStartEqualizer(void) {
    if (azraEqualizerRunning || !azraBars.count) return;

    azraEqualizerRunning = YES;

    for (UIView *bar in azraBars) {
        [bar.layer removeAnimationForKey:@"azra.equalizer"];

        bar.hidden = NO;
        bar.transform = CGAffineTransformIdentity;

        CAKeyframeAnimation *animation =
            [CAKeyframeAnimation animationWithKeyPath:@"transform.scale.y"];

        // Each bar has its own changing height pattern.
        animation.values = @[
            @0.20, @0.85, @0.38, @1.00,
            @0.48, @0.72, @0.25, @0.90
        ];

        animation.keyTimes = @[
            @0.0, @0.14, @0.29, @0.43,
            @0.57, @0.71, @0.86, @1.0
        ];

        animation.duration =
            0.55 + (arc4random_uniform(65) / 100.0);

        animation.autoreverses = YES;
        animation.repeatCount = HUGE_VALF;
        animation.calculationMode = kCAAnimationCubic;
        animation.timingFunction =
            [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];

        [bar.layer addAnimation:animation
                         forKey:@"azra.equalizer"];
    }
}

static void AZRAStopEqualizer(void) {
    azraEqualizerRunning = NO;

    for (UIView *bar in azraBars) {
        [bar.layer removeAnimationForKey:@"azra.equalizer"];
        bar.transform = CGAffineTransformIdentity;
        bar.hidden = YES;
    }
}

// =====================================
// MediaRemote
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

static void AZRAUpdateMedia(void) {
    if (!AZRAGetInfo || !AZRAGetPlaying) return;

    if (AZRAGetPID) {
        AZRAGetPID(dispatch_get_main_queue(), ^(int pid) {
            AZRAUpdateApplicationIcon(pid);
        });
    }

    AZRAGetPlaying(dispatch_get_main_queue(),
        ^(Boolean playing) {

        azraIsPlaying = playing;

        AZRAGetInfo(dispatch_get_main_queue(),
            ^(CFDictionaryRef rawInfo) {

            NSDictionary *info = rawInfo
                ? (__bridge NSDictionary *)rawInfo : nil;

            if (info) {
                azraTrackTitle = AZRAStringFromDictionary(
                    info,
                    @[
                        @"kMRMediaRemoteNowPlayingInfoTitle",
                        @"title",
                        @"Title"
                    ]
                );

                azraArtist = AZRAStringFromDictionary(
                    info,
                    @[
                        @"kMRMediaRemoteNowPlayingInfoArtist",
                        @"artist",
                        @"Artist"
                    ]
                );
            } else {
                azraTrackTitle = nil;
                azraArtist = nil;
            }

            dispatch_async(dispatch_get_main_queue(), ^{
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

    AZRAGetInfo = (AZRAGetInfoFunction)dlsym(
        handle, "MRMediaRemoteGetNowPlayingInfo"
    );

    AZRAGetPlaying = (AZRAGetPlayingFunction)dlsym(
        handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying"
    );

    AZRAGetPID = (AZRAGetPIDFunction)dlsym(
        handle, "MRMediaRemoteGetNowPlayingApplicationPID"
    );

    AZRAUpdateMedia();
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
            CGRectMake(12, centerY - 9, 18, 18);

        azraTitle.frame =
            CGRectMake(36, 0, width - 90, height);

        azraBatteryView.frame =
            CGRectMake(width - 43, centerY - 5, 28, 12);

        azraBatteryPercent.frame =
            CGRectMake(width - 48, 0, 40, height);

        azraChargingLabel.frame =
            CGRectMake(36, 0, width - 90, height);

        // Thin, rounded equalizer bars.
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
// UI State
// =====================================

static void AZRARefreshUI(void) {
    if (!azraCapsule) return;

    azraCapsule.hidden = NO;
    azraCapsule.backgroundColor = UIColor.blackColor;

    BOOL musicMode =
        azraIsPlaying && azraTrackTitle.length > 0;

    BOOL batteryMode =
        !musicMode && azraIsCharging;

    azraMusicIcon.hidden = !musicMode;
    azraTitle.hidden = !musicMode;

    if (musicMode) {
        UIImage *icon =
            AZRAGetApplicationIcon(azraNowPlayingBundleID);

        if (icon) {
            azraMusicIcon.image = icon;
            azraMusicIcon.tintColor = UIColor.clearColor;
        } else if (!azraMusicIcon.image) {
            azraMusicIcon.image =
                [UIImage systemImageNamed:@"music.note"];
            azraMusicIcon.tintColor = UIColor.whiteColor;
        }

        azraTitle.text = azraExpanded && azraArtist.length
            ? [NSString stringWithFormat:@"%@ — %@",
               azraTrackTitle, azraArtist]
            : azraTrackTitle;

        AZRAStartEqualizer();
    } else {
        AZRAStopEqualizer();
        azraTitle.text = nil;
    }

    // Battery visibility is controlled by its own 3-second timer.
    AZRAUpdateBattery();

    if (batteryMode) {
        // Do not force visibility here; AZRAUpdateBattery decides.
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

    azraMusicIcon = [[UIImageView alloc] initWithFrame:CGRectZero];
    azraMusicIcon.contentMode = UIViewContentModeScaleAspectFit;
    azraMusicIcon.layer.cornerRadius = 4;
    azraMusicIcon.clipsToBounds = YES;
    [azraCapsule addSubview:azraMusicIcon];

    azraTitle = [[UILabel alloc] initWithFrame:CGRectZero];
    azraTitle.textColor = UIColor.whiteColor;
    azraTitle.font =
        [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    azraTitle.lineBreakMode = NSLineBreakByTruncatingTail;
    [azraCapsule addSubview:azraTitle];

    azraChargingLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    azraChargingLabel.textColor = UIColor.systemGreenColor;
    azraChargingLabel.font = [UIFont boldSystemFontOfSize:10];
    [azraCapsule addSubview:azraChargingLabel];

    azraBatteryPercent = [[UILabel alloc] initWithFrame:CGRectZero];
    azraBatteryPercent.textColor = UIColor.whiteColor;
    azraBatteryPercent.font = [UIFont boldSystemFontOfSize:10];
    azraBatteryPercent.textAlignment = NSTextAlignmentRight;
    [azraCapsule addSubview:azraBatteryPercent];

    azraBatteryView = [[UIView alloc] initWithFrame:CGRectZero];
    azraBatteryView.layer.borderColor =
        UIColor.systemGreenColor.CGColor;
    azraBatteryView.layer.borderWidth = 1.5;
    azraBatteryView.layer.cornerRadius = 3;
    [azraCapsule addSubview:azraBatteryView];

    UIView *batteryTip =
        [[UIView alloc] initWithFrame:CGRectMake(28, 3, 3, 6)];
    batteryTip.backgroundColor = UIColor.systemGreenColor;
    [azraBatteryView addSubview:batteryTip];

    azraBatteryFill =
        [[UIView alloc] initWithFrame:CGRectMake(2, 2, 0, 8)];
    azraBatteryFill.backgroundColor = UIColor.systemGreenColor;
    [azraBatteryView addSubview:azraBatteryFill];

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

    [azraCapsule addGestureRecognizer:tap];

    [NSNotificationCenter.defaultCenter
        addObserver:self
        selector:@selector(batteryChanged:)
        name:UIDeviceBatteryLevelDidChangeNotification
        object:nil];

    [NSNotificationCenter.defaultCenter
        addObserver:self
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

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

@end

// =====================================
// Preferences Observer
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

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            NULL,
            AZRAPreferencesChanged,
            CFSTR("com.azra.island/preferences.changed"),
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );

        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW,
                          (int64_t)(2 * NSEC_PER_SEC)),
            dispatch_get_main_queue(), ^{
                AZRAUpdateMedia();
            }
        );
    });
}
