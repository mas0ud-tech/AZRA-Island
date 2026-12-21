
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

static UIWindow *azraWindow;
static UIView *azraCapsule;

static UILabel *azraMusicLabel;
static UILabel *azraIdleFace;

static BOOL azraExpanded = NO;
static BOOL azraIsPlaying = NO;

static CGFloat azraWidth = 180.0;
static CGFloat azraHeight = 38.0;
static CGFloat azraHorizontal = 0.0;
static CGFloat azraVertical = 12.0;
static CGFloat azraRadius = 19.0;

static NSString * const kAZRASuite = @"com.azra.island";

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

    if (![azraCapsule pointInside:capsulePoint withEvent:event]) {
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
// Idle Animation
// =====================================

static void AZRAStartIdleAnimation(void) {

    if (!azraIdleFace || azraIsPlaying) return;

    [azraIdleFace.layer removeAllAnimations];

    azraIdleFace.transform = CGAffineTransformIdentity;

    [UIView animateWithDuration:0.85
                          delay:0
                        options:
        UIViewAnimationOptionRepeat |
        UIViewAnimationOptionAutoreverse |
        UIViewAnimationOptionAllowUserInteraction |
        UIViewAnimationOptionCurveEaseInOut
                     animations:^{

        azraIdleFace.transform =
            CGAffineTransformMakeTranslation(0, -2.0);

    } completion:nil];
}

static void AZRAStopIdleAnimation(void) {

    if (!azraIdleFace) return;

    [azraIdleFace.layer removeAllAnimations];

    azraIdleFace.transform = CGAffineTransformIdentity;
}

// =====================================
// Music State
// =====================================

static void AZRAUpdateMusic(void) {

    if (!azraMusicLabel || !azraIdleFace) return;

    MPNowPlayingInfoCenter *center =
        [MPNowPlayingInfoCenter defaultCenter];

    NSDictionary *info = center.nowPlayingInfo;

    MPNowPlayingPlaybackState state = center.playbackState;

    id rateValue = info[MPNowPlayingInfoPropertyPlaybackRate];

    CGFloat playbackRate = 0.0;

    if ([rateValue respondsToSelector:@selector(doubleValue)]) {
        playbackRate = [rateValue doubleValue];
    }

    BOOL playing =
        (state == MPNowPlayingPlaybackStatePlaying);

    // Fallback for players that publish playback rate
    // but do not publish their playback state.

    if (state == MPNowPlayingPlaybackStateUnknown) {
        playing = playbackRate > 0.0;
    }

    NSString *title = nil;
    NSString *artist = nil;

    if ([info isKindOfClass:[NSDictionary class]]) {

        id titleValue = info[MPMediaItemPropertyTitle];
        id artistValue = info[MPMediaItemPropertyArtist];

        if ([titleValue isKindOfClass:[NSString class]]) {
            title = [(NSString *)titleValue
                stringByTrimmingCharactersInSet:
                NSCharacterSet.whitespaceAndNewlineCharacterSet];
        }

        if ([artistValue isKindOfClass:[NSString class]]) {
            artist = [(NSString *)artistValue
                stringByTrimmingCharactersInSet:
                NSCharacterSet.whitespaceAndNewlineCharacterSet];
        }
    }

    NSString *displayText = @"";

    if (playing) {

        if (title.length > 0 && artist.length > 0) {
            displayText =
                [NSString stringWithFormat:@"%@ — %@", title, artist];
        }
        else if (title.length > 0) {
            displayText = title;
        }
        else if (artist.length > 0) {
            displayText = artist;
        }
        else {
            displayText = @"♫ Now Playing";
        }
    }

    BOOL stateChanged = (azraIsPlaying != playing);

    azraIsPlaying = playing;

    if (playing) {

        AZRAStopIdleAnimation();

        azraIdleFace.hidden = YES;
        azraMusicLabel.hidden = NO;

        if (![azraMusicLabel.text isEqualToString:displayText]) {
            azraMusicLabel.text = displayText;
        }

    } else {

        azraMusicLabel.text = @"";
        azraMusicLabel.hidden = YES;

        azraIdleFace.hidden = NO;

        AZRAStartIdleAnimation();
    }

    if (stateChanged) {
        // Keep the capsule responsive to state changes.
        azraCapsule.accessibilityLabel =
            playing ? @"Music playing" : @"AZRA Island idle";
    }
}

// =====================================
// Layout
// =====================================

static void AZRAUpdateLayout(BOOL animated) {

    if (!azraWindow ||
        !azraCapsule ||
        !azraMusicLabel ||
        !azraIdleFace) {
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
        (screen.size.width - width) / 2.0 + azraHorizontal;

    CGFloat y = azraVertical;

    x = MAX(10.0, MIN(x, screen.size.width - width - 10.0));
    y = MAX(0.0, MIN(y, screen.size.height - height));

    CGRect frame = CGRectMake(x, y, width, height);

    void (^updates)(void) = ^{

        azraCapsule.frame = frame;

        azraCapsule.layer.cornerRadius =
            MIN(azraRadius, height / 2.0);

        azraMusicLabel.frame =
            CGRectMake(10.0, 0, width - 20.0, height);

        azraIdleFace.frame =
            CGRectMake(width - 38.0, 0, 28.0, height);
    };

    if (animated) {

        [UIView animateWithDuration:0.25
                              delay:0
                            options:
            UIViewAnimationOptionBeginFromCurrentState |
            UIViewAnimationOptionCurveEaseInOut
                         animations:updates
                         completion:nil];

    } else {

        updates();
    }

    AZRAUpdateMusic();
}

// =====================================
// Controller
// =====================================

@interface AZRAIslandController : UIViewController

@property (nonatomic, strong) NSTimer *musicTimer;

@end

@implementation AZRAIslandController

- (void)viewDidLoad {

    [super viewDidLoad];

    self.view.backgroundColor = UIColor.clearColor;
    self.view.opaque = NO;

    azraCapsule = [[UIView alloc] initWithFrame:CGRectZero];

    azraCapsule.backgroundColor = UIColor.blackColor;
    azraCapsule.clipsToBounds = YES;
    azraCapsule.userInteractionEnabled = YES;

    // Music label

    azraMusicLabel =
        [[UILabel alloc] initWithFrame:CGRectZero];

    azraMusicLabel.textColor = UIColor.whiteColor;
    azraMusicLabel.textAlignment = NSTextAlignmentCenter;
    azraMusicLabel.font = [UIFont boldSystemFontOfSize:12.0];

    azraMusicLabel.adjustsFontSizeToFitWidth = YES;
    azraMusicLabel.minimumScaleFactor = 0.70;

    azraMusicLabel.lineBreakMode =
        NSLineBreakByTruncatingTail;

    // Idle face

    azraIdleFace =
        [[UILabel alloc] initWithFrame:CGRectZero];

    azraIdleFace.text = @"☺";
    azraIdleFace.textColor = UIColor.whiteColor;
    azraIdleFace.textAlignment = NSTextAlignmentCenter;
    azraIdleFace.font = [UIFont systemFontOfSize:21.0];

    azraIdleFace.hidden = NO;

    [azraCapsule addSubview:azraMusicLabel];
    [azraCapsule addSubview:azraIdleFace];

    [self.view addSubview:azraCapsule];

    // Tap interaction

    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc]
            initWithTarget:self
            action:@selector(toggleIsland)];

    tap.numberOfTapsRequired = 1;

    [azraCapsule addGestureRecognizer:tap];

    AZRAUpdateLayout(NO);

    // Music polling timer

    __weak typeof(self) weakSelf = self;

    self.musicTimer =
        [NSTimer timerWithTimeInterval:1.0
                               repeats:YES
                                 block:^(NSTimer *timer) {

        __strong typeof(weakSelf) strongSelf = weakSelf;

        if (!strongSelf) {
            [timer invalidate];
            return;
        }

        AZRAUpdateMusic();
    }];

    [[NSRunLoop mainRunLoop]
        addTimer:self.musicTimer
        forMode:NSRunLoopCommonModes];

    AZRAUpdateMusic();

    // Screen changes

    NSNotificationCenter *center =
        NSNotificationCenter.defaultCenter;

    [center addObserver:self
               selector:@selector(screenChanged:)
                   name:UIDeviceOrientationDidChangeNotification
                 object:nil];

    [center addObserver:self
               selector:@selector(screenChanged:)
                   name:UIApplicationDidBecomeActiveNotification
                 object:nil];
}

- (void)screenChanged:(NSNotification *)notification {

    dispatch_async(dispatch_get_main_queue(), ^{

        AZRALoadPreferences();
        AZRAUpdateLayout(NO);
        AZRAUpdateMusic();

    });
}

- (void)toggleIsland {

    azraExpanded = !azraExpanded;

    AZRAUpdateLayout(YES);
}

- (void)dealloc {

    [self.musicTimer invalidate];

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

    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW,
                      (int64_t)(2 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{

        if (azraWindow) return;

        AZRALoadPreferences();

        CGRect screen = UIScreen.mainScreen.bounds;

        AZRAIslandWindow *window =
            [[AZRAIslandWindow alloc] initWithFrame:screen];

        window.opaque = NO;
        window.backgroundColor = UIColor.clearColor;
        window.userInteractionEnabled = YES;

        window.windowLevel = UIWindowLevelStatusBar + 1;

        azraWindow = window;

        window.rootViewController =
            [AZRAIslandController new];

        [window setHidden:NO];

        AZRAUpdateLayout(NO);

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
