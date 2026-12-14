
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <CoreFoundation/CoreFoundation.h>

static UIWindow *azraWindow;
static UIView *azraCapsule;
static UILabel *azraLabel;

static BOOL azraExpanded = NO;
static BOOL azraIsCharging = NO;
static NSInteger azraBatteryPercent = -1;

static CGFloat azraWidth = 180;
static CGFloat azraHeight = 38;
static CGFloat azraHorizontal = 0;
static CGFloat azraVertical = 12;
static CGFloat azraRadius = 19;

// =====================================
// Window - Touch Passthrough
// =====================================

@interface AZRAIslandWindow : UIWindow
@end

@implementation AZRAIslandWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {

    if (!azraCapsule || azraCapsule.hidden) {
        return nil;
    }

    CGPoint capsulePoint =
        [azraCapsule convertPoint:point fromView:self];

    if (![azraCapsule pointInside:capsulePoint withEvent:event]) {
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

    NSInteger level = (NSInteger)round(device.batteryLevel * 100);

    if (device.batteryLevel < 0) {
        azraBatteryPercent = -1;
    } else {
        azraBatteryPercent = level;
    }

    UIDeviceBatteryState state = device.batteryState;

    azraIsCharging =
        (state == UIDeviceBatteryStateCharging ||
         state == UIDeviceBatteryStateFull);

    if (!azraLabel) return;

    NSString *batteryText =
        azraBatteryPercent >= 0
        ? [NSString stringWithFormat:@"%ld%%", (long)azraBatteryPercent]
        : @"Battery";

    NSString *chargingText = azraIsCharging ? @"⚡ " : @"";

    if (azraExpanded) {

        if (state == UIDeviceBatteryStateFull) {
            azraLabel.text =
                [NSString stringWithFormat:@"FULL  •  %@", batteryText];
        }
        else if (azraIsCharging) {
            azraLabel.text =
                [NSString stringWithFormat:@"⚡ CHARGING  •  %@", batteryText];
        }
        else {
            azraLabel.text =
                [NSString stringWithFormat:@"BATTERY  •  %@", batteryText];
        }

    } else {

        azraLabel.text =
            [NSString stringWithFormat:@"%@%@", chargingText, batteryText];
    }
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

    CGFloat x = (screen.size.width - width) / 2.0
                + azraHorizontal;

    CGFloat y = azraVertical;

    x = MAX(10, MIN(x, screen.size.width - width - 10));
    y = MAX(0, MIN(y, screen.size.height - height));

    CGRect frame = CGRectMake(x, y, width, height);

    void (^updates)(void) = ^{

        azraCapsule.frame = frame;

        azraCapsule.layer.cornerRadius =
            MIN(azraRadius, height / 2.0);

        azraLabel.frame = azraCapsule.bounds;

        azraLabel.font =
            [UIFont boldSystemFontOfSize:12];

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

    azraCapsule =
        [[UIView alloc] initWithFrame:CGRectZero];

    azraCapsule.backgroundColor = UIColor.blackColor;
    azraCapsule.clipsToBounds = YES;
    azraCapsule.userInteractionEnabled = YES;

    azraLabel =
        [[UILabel alloc] initWithFrame:CGRectZero];

    azraLabel.textColor = UIColor.whiteColor;
    azraLabel.textAlignment = NSTextAlignmentCenter;
    azraLabel.font = [UIFont boldSystemFontOfSize:12];

    [azraCapsule addSubview:azraLabel];
    [self.view addSubview:azraCapsule];

    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc]
            initWithTarget:self
            action:@selector(toggleIsland)];

    [azraCapsule addGestureRecognizer:tap];

    AZRAUpdateLayout(NO);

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
}

- (void)batteryChanged:(NSNotification *)notification {

    AZRAUpdateBattery();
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

        AZRALoadPreferences();

        AZRAUpdateBattery();

        CGRect screen = UIScreen.mainScreen.bounds;

        azraWindow =
            [[AZRAIslandWindow alloc] initWithFrame:screen];

        azraWindow.windowLevel = UIWindowLevelStatusBar + 1;
        azraWindow.backgroundColor = UIColor.clearColor;

        azraWindow.rootViewController =
            [AZRAIslandController new];

        azraWindow.hidden = NO;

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
