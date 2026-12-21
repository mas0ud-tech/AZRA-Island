
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

static UIWindow *azraWindow;
static UIView *azraCapsule;
static UILabel *azraLabel;

static BOOL azraExpanded = NO;
static BOOL azraIsCharging = NO;
static NSInteger azraBatteryPercent = -1;

static CGFloat azraWidth = 180.0;
static CGFloat azraHeight = 38.0;
static CGFloat azraHorizontal = 0.0;
static CGFloat azraVertical = 12.0;
static CGFloat azraRadius = 19.0;

static NSString * const kAZRASuite =
    @"com.azra.island";

static CFStringRef const kAZRAPreferencesChanged =
    CFSTR("com.azra.island/preferences.changed");

// =====================================
// Window - Touch Passthrough
// =====================================

@interface AZRAIslandWindow : UIWindow
@end

@implementation AZRAIslandWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {

    if (self.hidden ||
        self.alpha <= 0.01 ||
        !self.userInteractionEnabled ||
        !azraCapsule ||
        azraCapsule.hidden ||
        azraCapsule.alpha <= 0.01) {
        return nil;
    }

    CGPoint capsulePoint =
        [azraCapsule convertPoint:point fromView:self];

    if (![azraCapsule pointInside:capsulePoint
                        withEvent:event]) {
        return nil;
    }

    return [super hitTest:point withEvent:event];
}

@end

// =====================================
// Preferences
// =====================================

static CGFloat AZRAReadNumber(
    NSUserDefaults *defaults,
    NSString *key,
    CGFloat fallback
) {

    id value = [defaults objectForKey:key];

    if (![value respondsToSelector:@selector(doubleValue)]) {
        return fallback;
    }

    CGFloat result = [value doubleValue];

    return isfinite(result) ? result : fallback;
}

static void AZRALoadPreferences(void) {

    NSUserDefaults *defaults =
        [[NSUserDefaults alloc] initWithSuiteName:kAZRASuite];

    if (!defaults) return;

    azraWidth = AZRAReadNumber(defaults, @"width", 180.0);
    azraHeight = AZRAReadNumber(defaults, @"height", 38.0);

    azraHorizontal =
        AZRAReadNumber(defaults, @"horizontal", 0.0);

    azraVertical =
        AZRAReadNumber(defaults, @"vertical", 12.0);

    azraRadius =
        AZRAReadNumber(defaults, @"radius", azraHeight / 2.0);

    CGRect bounds = UIScreen.mainScreen.bounds;

    azraWidth = MAX(110.0,
                    MIN(280.0, azraWidth));

    azraHeight = MAX(28.0,
                     MIN(65.0, azraHeight));

    azraHorizontal = MAX(-100.0,
                         MIN(100.0, azraHorizontal));

    azraVertical = MAX(0.0,
                       MIN(100.0, azraVertical));

    azraRadius = MAX(0.0,
                     MIN(azraHeight / 2.0, azraRadius));

    if (bounds.size.width > 0) {
        azraWidth = MIN(azraWidth,
                        MAX(1.0, bounds.size.width - 20.0));
    }
}

// =====================================
// Battery
// =====================================

static void AZRAUpdateBattery(void) {

    UIDevice *device = UIDevice.currentDevice;

    CGFloat level = device.batteryLevel;

    if (level < 0.0) {
        azraBatteryPercent = -1;
    } else {
        azraBatteryPercent =
            (NSInteger)round(level * 100.0);
    }

    UIDeviceBatteryState state = device.batteryState;

    azraIsCharging =
        (state == UIDeviceBatteryStateCharging ||
         state == UIDeviceBatteryStateFull);

    if (!azraLabel) return;

    NSString *batteryText =
        azraBatteryPercent >= 0
        ? [NSString stringWithFormat:@"%ld%%",
           (long)azraBatteryPercent]
        : @"Battery";

    if (azraExpanded) {

        if (state == UIDeviceBatteryStateFull) {
            azraLabel.text =
                [NSString stringWithFormat:@"FULL  •  %@",
                 batteryText];
        }
        else if (azraIsCharging) {
            azraLabel.text =
                [NSString stringWithFormat:@"⚡ CHARGING  •  %@",
                 batteryText];
        }
        else {
            azraLabel.text =
                [NSString stringWithFormat:@"BATTERY  •  %@",
                 batteryText];
        }

    } else {

        azraLabel.text =
            azraIsCharging
            ? [NSString stringWithFormat:@"⚡ %@", batteryText]
            : batteryText;
    }
}

// =====================================
// Layout
// =====================================

static void AZRAUpdateLayout(BOOL animated) {

    if (!azraWindow || !azraCapsule || !azraLabel) {
        return;
    }

    CGRect screen = azraWindow.bounds;

    CGFloat availableWidth =
        MAX(1.0, screen.size.width - 20.0);

    CGFloat width = azraWidth;

    if (azraExpanded) {
        width = MIN(azraWidth + 100.0,
                    availableWidth);
    }

    width = MIN(width, availableWidth);

    CGFloat height = azraHeight;

    CGFloat x =
        (screen.size.width - width) / 2.0
        + azraHorizontal;

    CGFloat y = azraVertical;

    x = MAX(10.0,
            MIN(x, screen.size.width - width - 10.0));

    y = MAX(0.0,
            MIN(y, screen.size.height - height));

    CGRect frame =
        CGRectMake(x, y, width, height);

    void (^updates)(void) = ^{

        azraCapsule.frame = frame;

        azraCapsule.layer.cornerRadius =
            MIN(azraRadius, height / 2.0);

        azraLabel.frame = azraCapsule.bounds;

        azraLabel.font =
            [UIFont boldSystemFontOfSize:12.0];
    };

    if (animated) {

        [UIView animateWithDuration:0.25
                              delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState |
                                    UIViewAnimationOptionCurveEaseInOut
                         animations:updates
                         completion:nil];

    } else {

        updates();
    }

    AZRAUpdateBattery();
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
    self.view.opaque = NO;

    azraCapsule =
        [[UIView alloc] initWithFrame:CGRectZero];

    azraCapsule.backgroundColor = UIColor.blackColor;
    azraCapsule.clipsToBounds = YES;
    azraCapsule.userInteractionEnabled = YES;

    azraLabel =
        [[UILabel alloc] initWithFrame:CGRectZero];

    azraLabel.textColor = UIColor.whiteColor;
    azraLabel.textAlignment = NSTextAlignmentCenter;
    azraLabel.font = [UIFont boldSystemFontOfSize:12.0];
    azraLabel.adjustsFontSizeToFitWidth = YES;
    azraLabel.minimumScaleFactor = 0.75;

    [azraCapsule addSubview:azraLabel];
    [self.view addSubview:azraCapsule];

    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc]
            initWithTarget:self
            action:@selector(toggleIsland)];

    tap.numberOfTapsRequired = 1;

    [azraCapsule addGestureRecognizer:tap];

    AZRAUpdateLayout(NO);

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

    [center addObserver:self
               selector:@selector(screenChanged:)
                   name:UIDeviceOrientationDidChangeNotification
                 object:nil];

    [center addObserver:self
               selector:@selector(screenChanged:)
                   name:UIApplicationDidBecomeActiveNotification
                 object:nil];
}

- (void)batteryChanged:(NSNotification *)notification {

    AZRAUpdateBattery();
}

- (void)screenChanged:(NSNotification *)notification {

    dispatch_async(dispatch_get_main_queue(), ^{

        AZRALoadPreferences();
        AZRAUpdateLayout(NO);

    });
}

- (void)toggleIsland {

    azraExpanded = !azraExpanded;

    AZRAUpdateLayout(YES);
}

- (void)dealloc {

    [NSNotificationCenter.defaultCenter
        removeObserver:self];
}

@end

// =====================================
// Preference Change Observer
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

        if (azraWindow) return;

        AZRALoadPreferences();
        AZRAUpdateBattery();

        CGRect screen = UIScreen.mainScreen.bounds;

        AZRAIslandWindow *window =
            [[AZRAIslandWindow alloc] initWithFrame:screen];

        window.opaque = NO;
        window.backgroundColor = UIColor.clearColor;
        window.userInteractionEnabled = YES;

        window.windowLevel = UIWindowLevelStatusBar + 1;

        window.rootViewController =
            [AZRAIslandController new];

        azraWindow = window;

        [window setHidden:NO];

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            NULL,
            AZRAPreferencesChanged,
            kAZRAPreferencesChanged,
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );

    });
}
