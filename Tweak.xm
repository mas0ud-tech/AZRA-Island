
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <CoreFoundation/CoreFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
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
static NSInteger azraBatteryLevel = -1;

static NSString *azraTrackTitle = nil;
static NSString *azraArtist = nil;

static CGFloat azraWidth = 180;
static CGFloat azraHeight = 38;
static CGFloat azraHorizontal = 0;
static CGFloat azraVertical = 12;
static CGFloat azraRadius = 19;

typedef void (^AZRAMediaInfoBlock)(CFDictionaryRef);
typedef void (^AZRAMediaPlayingBlock)(Boolean);

typedef void (*AZRAGetInfoFunction)(
    dispatch_queue_t,
    AZRAMediaInfoBlock
);

typedef void (*AZRAGetPlayingFunction)(
    dispatch_queue_t,
    AZRAMediaPlayingBlock
);

static AZRAGetInfoFunction AZRAGetInfo = NULL;
static AZRAGetPlayingFunction AZRAGetPlaying = NULL;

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

    CGPoint converted =
        [azraCapsule convertPoint:point fromView:self];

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
}

// =====================================
// Battery
// =====================================

static void AZRAUpdateBattery(void) {

    UIDevice *device = UIDevice.currentDevice;

    CGFloat level = device.batteryLevel;

    azraBatteryLevel = level < 0
        ? -1
        : (NSInteger)round(level * 100);

    UIDeviceBatteryState state = device.batteryState;

    azraIsCharging =
        state == UIDeviceBatteryStateCharging ||
        state == UIDeviceBatteryStateFull;

    if (!azraBatteryView) return;

    NSString *percent = azraBatteryLevel >= 0
        ? [NSString stringWithFormat:@"%ld%%",
           (long)azraBatteryLevel]
        : @"--%";

    azraBatteryPercent.text = percent;

    CGFloat progress = azraBatteryLevel >= 0
        ? azraBatteryLevel / 100.0
        : 0;

    CGRect fillFrame = azraBatteryFill.frame;
    fillFrame.size.width =
        MAX(0, (azraBatteryView.bounds.size.width - 4) * progress);

    azraBatteryFill.frame = fillFrame;

    BOOL showBattery = azraIsCharging && !azraIsPlaying;

    azraBatteryView.hidden = !showBattery;
    azraBatteryPercent.hidden = !showBattery;
    azraChargingLabel.hidden = !showBattery;

    if (showBattery) {
        azraBatteryFill.backgroundColor =
            state == UIDeviceBatteryStateFull
            ? UIColor.systemGreenColor
            : UIColor.systemGreenColor;

        azraChargingLabel.text =
            state == UIDeviceBatteryStateFull
            ? @"FULL"
            : @"CHARGING";
    }
}

// =====================================
// Equalizer
// =====================================

static void AZRAStartEqualizer(void) {

    for (UIView *bar in azraBars) {

        [bar.layer removeAllAnimations];

        CGFloat target =
            0.35 + (arc4random_uniform(65) / 100.0);

        CABasicAnimation *animation =
            [CABasicAnimation animationWithKeyPath:@"transform.scale.y"];

        animation.fromValue = @0.25;
        animation.toValue = @(target);
        animation.duration =
            0.25 + (arc4random_uniform(30) / 100.0);

        animation.autoreverses = YES;
        animation.repeatCount = HUGE_VALF;

        [bar.layer addAnimation:animation forKey:@"azra.equalizer"];
    }
}

static void AZRAStopEqualizer(void) {

    for (UIView *bar in azraBars) {
        [bar.layer removeAllAnimations];
        bar.transform = CGAffineTransformIdentity;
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

static void AZRARefreshUI(void);

static void AZRAUpdateMedia(void) {

    if (!AZRAGetInfo || !AZRAGetPlaying) return;

    AZRAGetPlaying(dispatch_get_main_queue(),
        ^(Boolean playing) {

        azraIsPlaying = playing;

        AZRAGetInfo(dispatch_get_main_queue(),
            ^(CFDictionaryRef rawInfo) {

            NSDictionary *info =
                CFBridgingRelease(
                    rawInfo ? CFRetain(rawInfo) : NULL
                );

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
        handle,
        "MRMediaRemoteGetNowPlayingInfo"
    );

    AZRAGetPlaying = (AZRAGetPlayingFunction)dlsym(
        handle,
        "MRMediaRemoteGetNowPlayingApplicationIsPlaying"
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

        CGFloat startX = width - 40;

        for (NSInteger i = 0; i < azraBars.count; i++) {

            UIView *bar = azraBars[i];

            bar.frame = CGRectMake(
                startX + i * 6,
                centerY - 8,
                3,
                16
            );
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

    // Always keep the black capsule visible.
    azraCapsule.hidden = NO;
    azraCapsule.backgroundColor = UIColor.blackColor;

    BOOL musicMode =
        azraIsPlaying &&
        azraTrackTitle.length > 0;

    BOOL batteryMode =
        !musicMode && azraIsCharging;

    azraMusicIcon.hidden = !musicMode;
    azraTitle.hidden = !musicMode;

    azraChargingLabel.hidden = !batteryMode;
    azraBatteryView.hidden = !batteryMode;
    azraBatteryPercent.hidden = !batteryMode;

    if (musicMode) {

        azraMusicIcon.image =
            [UIImage systemImageNamed:@"music.note"];

        azraMusicIcon.tintColor = UIColor.whiteColor;

        azraTitle.text = azraExpanded && azraArtist.length
            ? [NSString stringWithFormat:@"%@ — %@",
               azraTrackTitle, azraArtist]
            : azraTrackTitle;

        AZRAStartEqualizer();

    } else {

        AZRAStopEqualizer();
        azraTitle.text = nil;
    }

    AZRAUpdateBattery();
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

    azraCapsule =
        [[UIView alloc] initWithFrame:CGRectZero];

    azraCapsule.backgroundColor = UIColor.blackColor;
    azraCapsule.clipsToBounds = YES;

    [self.view addSubview:azraCapsule];

    azraMusicIcon =
        [[UIImageView alloc] initWithFrame:CGRectZero];

    azraMusicIcon.contentMode = UIViewContentModeScaleAspectFit;

    [azraCapsule addSubview:azraMusicIcon];

    azraTitle =
        [[UILabel alloc] initWithFrame:CGRectZero];

    azraTitle.textColor = UIColor.whiteColor;
    azraTitle.font = [UIFont systemFontOfSize:11
                                      weight:UIFontWeightSemibold];

    azraTitle.lineBreakMode = NSLineBreakByTruncatingTail;

    [azraCapsule addSubview:azraTitle];

    azraChargingLabel =
        [[UILabel alloc] initWithFrame:CGRectZero];

    azraChargingLabel.textColor = UIColor.systemGreenColor;
    azraChargingLabel.font =
        [UIFont boldSystemFontOfSize:10];

    [azraCapsule addSubview:azraChargingLabel];

    azraBatteryPercent =
        [[UILabel alloc] initWithFrame:CGRectZero];

    azraBatteryPercent.textColor = UIColor.whiteColor;
    azraBatteryPercent.font =
        [UIFont boldSystemFontOfSize:10];

    azraBatteryPercent.textAlignment =
        NSTextAlignmentRight;

    [azraCapsule addSubview:azraBatteryPercent];

    azraBatteryView =
        [[UIView alloc] initWithFrame:CGRectZero];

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

        UIView *bar =
            [[UIView alloc] initWithFrame:CGRectZero];

        bar.backgroundColor = UIColor.systemGreenColor;
        bar.layer.anchorPoint = CGPointMake(0.5, 0.5);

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
        });

    });
}
