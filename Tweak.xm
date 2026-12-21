
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

static UIWindow *azraWindow;
static UIView *azraCapsule;
static UILabel *azraLabel;
static UILabel *azraIdleFace;
static UIView *azraClockView;

static BOOL azraExpanded = NO;
static BOOL azraIsCharging = NO;
static BOOL azraIsPlaying = NO;
static NSInteger azraBatteryPercent = -1;

static NSTimer *azraMusicTimer;
static NSTimer *azraClockTimer;

static CGFloat azraWidth = 180.0;
static CGFloat azraHeight = 38.0;
static CGFloat azraHorizontal = 0.0;
static CGFloat azraVertical = 12.0;
static CGFloat azraRadius = 19.0;

static NSString * const kAZRASuite = @"com.azra.island";

static CFStringRef const kAZRAPreferencesChanged =
    CFSTR("com.azra.island/preferences.changed");

static void AZRAUpdateBattery(void);
static void AZRAUpdateMusic(void);
static void AZRAUpdateLayout(BOOL animated);

// =====================================
// Analog Clock
// =====================================

@interface AZRAClockView : UIView
@end

@implementation AZRAClockView

- (void)drawRect:(CGRect)rect {

    CGContextRef context = UIGraphicsGetCurrentContext();

    if (!context) return;

    CGFloat size = MIN(rect.size.width, rect.size.height);
    CGPoint center = CGPointMake(rect.size.width / 2.0,
                                 rect.size.height / 2.0);

    CGFloat radius = size * 0.43;

    CGContextSetStrokeColorWithColor(
        context,
        [UIColor colorWithWhite:1.0 alpha:0.85].CGColor
    );

    CGContextSetLineWidth(context, 1.2);

    CGContextStrokeEllipseInRect(
        context,
        CGRectMake(center.x - radius,
                   center.y - radius,
                   radius * 2.0,
                   radius * 2.0)
    );

    NSDateComponents *components =
        [[NSCalendar currentCalendar]
            components:NSCalendarUnitHour |
                       NSCalendarUnitMinute |
                       NSCalendarUnitSecond
            fromDate:[NSDate date]];

    CGFloat hour =
        (components.hour % 12) +
        components.minute / 60.0;

    CGFloat minute =
        components.minute +
        components.second / 60.0;

    CGFloat second = components.second;

    CGFloat hourAngle =
        hour * (CGFloat)M_PI / 6.0 - (CGFloat)M_PI_2;

    CGFloat minuteAngle =
        minute * (CGFloat)M_PI / 30.0 - (CGFloat)M_PI_2;

    CGFloat secondAngle =
        second * (CGFloat)M_PI / 30.0 - (CGFloat)M_PI_2;

    CGContextSetLineCap(context, kCGLineCapRound);

    // Hour hand
    CGContextSetLineWidth(context, 2.0);

    CGContextMoveToPoint(context, center.x, center.y);
    CGContextAddLineToPoint(
        context,
        center.x + cos(hourAngle) * radius * 0.48,
        center.y + sin(hourAngle) * radius * 0.48
    );
    CGContextStrokePath(context);

    // Minute hand
    CGContextSetLineWidth(context, 1.4);

    CGContextMoveToPoint(context, center.x, center.y);
    CGContextAddLineToPoint(
        context,
        center.x + cos(minuteAngle) * radius * 0.72,
        center.y + sin(minuteAngle) * radius * 0.72
    );
    CGContextStrokePath(context);

    // Second hand
    CGContextSetStrokeColorWithColor(
        context,
        [UIColor colorWithWhite:1.0 alpha:0.55].CGColor
    );

    CGContextSetLineWidth(context, 0.8);

    CGContextMoveToPoint(context, center.x, center.y);
    CGContextAddLineToPoint(
        context,
        center.x + cos(secondAngle) * radius * 0.82,
        center.y + sin(secondAngle) * radius * 0.82
    );
    CGContextStrokePath(context);

    // Center point
    CGContextSetFillColorWithColor(
        context,
        UIColor.whiteColor.CGColor
    );

    CGContextFillEllipseInRect(
        context,
        CGRectMake(center.x - 1.5,
                   center.y - 1.5,
                   3.0,
                   3.0)
    );
}

@end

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

    azraWidth = MAX(110.0, MIN(280.0, azraWidth));
    azraHeight = MAX(28.0, MIN(65.0, azraHeight));

    azraHorizontal = MAX(-100.0, MIN(100.0, azraHorizontal));
    azraVertical = MAX(0.0, MIN(100.0, azraVertical));

    azraRadius = MAX(0.0, MIN(azraHeight / 2.0, azraRadius));

    if (bounds.size.width > 0) {
        azraWidth = MIN(
            azraWidth,
            MAX(1.0, bounds.size.width - 20.0)
        );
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
        azraBatteryPercent = (NSInteger)round(level * 100.0);
    }

    UIDeviceBatteryState state = device.batteryState;

    azraIsCharging =
        (state == UIDeviceBatteryStateCharging ||
         state == UIDeviceBatteryStateFull);

    if (!azraLabel || azraIsPlaying) return;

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

    azraLabel.numberOfLines = 1;
}

// =====================================
// Music
// =====================================

static void AZRAUpdateMusic(void) {

    if (!azraLabel) return;

    MPNowPlayingInfoCenter *center =
        [MPNowPlayingInfoCenter defaultCenter];

    NSDictionary *info = center.nowPlayingInfo;

    MPNowPlayingPlaybackState state = center.playbackState;

    id rateValue =
        info[MPNowPlayingInfoPropertyPlaybackRate];

    CGFloat playbackRate = 0.0;

    if ([rateValue respondsToSelector:@selector(doubleValue)]) {
        playbackRate = [rateValue doubleValue];
    }

    BOOL playing =
        (state == MPNowPlayingPlaybackStatePlaying);

    if (state == MPNowPlayingPlaybackStateUnknown) {
        playing = playbackRate > 0.0;
    }

    azraIsPlaying = playing;

    if (playing) {

        NSString *title = info[MPMediaItemPropertyTitle];
        NSString *artist = info[MPMediaItemPropertyArtist];

        BOOL hasTitle =
            [title isKindOfClass:[NSString class]] &&
            title.length > 0;

        BOOL hasArtist =
            [artist isKindOfClass:[NSString class]] &&
            artist.length > 0;

        if (hasTitle && hasArtist) {
            azraLabel.text =
                [NSString stringWithFormat:@"%@\n%@",
                 title, artist];
        }
        else if (hasTitle) {
            azraLabel.text = title;
        }
        else if (hasArtist) {
            azraLabel.text = artist;
        }
        else {
            azraLabel.text = @"♫ Now Playing";
        }

        azraLabel.numberOfLines = 2;
        azraLabel.font = [UIFont systemFontOfSize:10.0
                                            weight:UIFontWeightSemibold];

    } else {

        AZRAUpdateBattery();

        azraLabel.font = [UIFont systemFontOfSize:11.0
                                            weight:UIFontWeightSemibold];
    }
}

// =====================================
// Layout
// =====================================

static void AZRAUpdateLayout(BOOL animated) {

    if (!azraWindow ||
        !azraCapsule ||
        !azraLabel ||
        !azraIdleFace ||
        !azraClockView) {
        return;
    }

    CGRect screen = azraWindow.bounds;

    CGFloat availableWidth =
        MAX(1.0, screen.size.width - 20.0);

    CGFloat width = azraWidth;

    if (azraExpanded) {
        width = MIN(azraWidth + 100.0, availableWidth);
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

    CGRect frame = CGRectMake(x, y, width, height);

    void (^updates)(void) = ^{

        azraCapsule.frame = frame;

        azraCapsule.layer.cornerRadius =
            MIN(azraRadius, height / 2.0);

        CGFloat sideSize = MIN(22.0, height - 8.0);

        azraClockView.frame = CGRectMake(
            8.0,
            (height - sideSize) / 2.0,
            sideSize,
            sideSize
        );

        azraIdleFace.frame = CGRectMake(
            width - sideSize - 8.0,
            (height - sideSize) / 2.0,
            sideSize,
            sideSize
        );

        azraLabel.frame = CGRectMake(
            sideSize + 15.0,
            3.0,
            MAX(30.0, width - (sideSize * 2.0) - 30.0),
            height - 6.0
        );

        azraLabel.font =
            [UIFont systemFontOfSize:11.0
                              weight:UIFontWeightSemibold];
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
    AZRAUpdateMusic();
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

    // Center label
    azraLabel =
        [[UILabel alloc] initWithFrame:CGRectZero];

    azraLabel.textColor = UIColor.whiteColor;
    azraLabel.textAlignment = NSTextAlignmentCenter;
    azraLabel.font =
        [UIFont systemFontOfSize:11.0
                          weight:UIFontWeightSemibold];

    azraLabel.adjustsFontSizeToFitWidth = YES;
    azraLabel.minimumScaleFactor = 0.65;
    azraLabel.numberOfLines = 2;
    azraLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    // Left analog clock
    azraClockView =
        [[AZRAClockView alloc] initWithFrame:CGRectZero];

    azraClockView.backgroundColor = UIColor.clearColor;
    azraClockView.userInteractionEnabled = NO;

    // Right animated face
    azraIdleFace =
        [[UILabel alloc] initWithFrame:CGRectZero];

    azraIdleFace.text = @"☺";
    azraIdleFace.textColor = UIColor.whiteColor;
    azraIdleFace.textAlignment = NSTextAlignmentCenter;
    azraIdleFace.font = [UIFont systemFontOfSize:19.0
                                          weight:UIFontWeightRegular];

    azraIdleFace.userInteractionEnabled = NO;

    [azraCapsule addSubview:azraLabel];
    [azraCapsule addSubview:azraClockView];
    [azraCapsule addSubview:azraIdleFace];

    [self.view addSubview:azraCapsule];

    // Gentle face animation
    CABasicAnimation *faceAnimation =
        [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];

    faceAnimation.fromValue = @(-1.5);
    faceAnimation.toValue = @(1.5);
    faceAnimation.duration = 0.85;
    faceAnimation.autoreverses = YES;
    faceAnimation.repeatCount = HUGE_VALF;

    [azraIdleFace.layer addAnimation:faceAnimation
                              forKey:@"azra.face.motion"];

    // Tap gesture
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

    // Music status refresh
    azraMusicTimer =
        [NSTimer scheduledTimerWithTimeInterval:1.0
                                         target:self
                                       selector:@selector(refreshMusic:)
                                       userInfo:nil
                                        repeats:YES];

    // Analog clock refresh
    azraClockTimer =
        [NSTimer scheduledTimerWithTimeInterval:1.0
                                         target:self
                                       selector:@selector(refreshClock:)
                                       userInfo:nil
                                        repeats:YES];

    [[NSRunLoop mainRunLoop] addTimer:azraMusicTimer
                              forMode:NSRunLoopCommonModes];

    [[NSRunLoop mainRunLoop] addTimer:azraClockTimer
                              forMode:NSRunLoopCommonModes];

    AZRAUpdateMusic();
}

- (void)refreshMusic:(NSTimer *)timer {

    AZRAUpdateMusic();
}

- (void)refreshClock:(NSTimer *)timer {

    [azraClockView setNeedsDisplay];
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

    [azraMusicTimer invalidate];
    [azraClockTimer invalidate];

    azraMusicTimer = nil;
    azraClockTimer = nil;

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
