
#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <math.h>
#import <dlfcn.h>
#import <IOKit/IOKitLib.h>

// =====================================
// Global Objects
// =====================================

static UIWindow *azraWindow;
static UIView *azraCapsule;
static UILabel *azraLabel;

static UIView *azraIdleFace;
static UIView *azraClockView;
static UIView *azraPlayerIcon;
static UIView *azraEqualizer;

static BOOL azraExpanded = NO;
static BOOL azraIsPlaying = NO;
static BOOL azraLastMusicMode = NO;
static BOOL azraMusicModeInitialized = NO;
static BOOL azraIsSpotify = NO;

static NSTimer *azraMusicTimer;
static NSTimer *azraClockTimer;
static NSTimer *azraBatteryTimer;

static CGFloat azraWidth = 180.0;
static CGFloat azraHeight = 38.0;
static CGFloat azraHorizontal = 0.0;
static CGFloat azraVertical = 12.0;
static CGFloat azraRadius = 19.0;

static NSString * const kAZRASuite = @"com.azra.island";

static CFStringRef const kAZRAPreferencesChanged =
    CFSTR("com.azra.island/preferences.changed");

static NSDictionary *azraNowPlayingInfo;
static NSUInteger azraMediaRequestToken = 0;

static UIColor *azraLastBatteryColor;

// Minimal charging Spider-Man animation
static UIView *azraSpiderContainer;
static UIView *azraSpiderFigure;
static CAShapeLayer *azraSpiderWeb;
static BOOL azraSpiderAnimating = NO;
static BOOL azraWasCharging = NO;
static BOOL azraSpiderPending = NO;

static void AZRAPlaySpiderAnimation(void);

typedef void (*AZRAMediaRemoteGetInfoFunction)(
    dispatch_queue_t,
    void (^)(CFDictionaryRef)
);

static void AZRAUpdateMusic(void);
static void AZRAUpdateLayout(BOOL animated);
static void AZRARequestNowPlayingInfo(void);
static NSDictionary *AZRAGetMusicInfo(void);
static void AZRAUpdateBatteryTemperature(void);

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

    CGPoint center = CGPointMake(
        rect.size.width / 2.0,
        rect.size.height / 2.0
    );

    CGFloat radius = size * 0.43;

    CGContextSetStrokeColorWithColor(
        context,
        [UIColor colorWithWhite:1.0 alpha:0.9].CGColor
    );

    CGContextSetLineWidth(context, 1.2);

    CGContextStrokeEllipseInRect(
        context,
        CGRectMake(
            center.x - radius,
            center.y - radius,
            radius * 2.0,
            radius * 2.0
        )
    );

    NSDateComponents *components =
        [[NSCalendar currentCalendar]
            components:
                NSCalendarUnitHour |
                NSCalendarUnitMinute |
                NSCalendarUnitSecond
            fromDate:[NSDate date]];

    CGFloat hour =
        (components.hour % 12) + components.minute / 60.0;

    CGFloat minute =
        components.minute + components.second / 60.0;

    CGFloat second = components.second;

    CGFloat hourAngle =
        hour * (CGFloat)M_PI / 6.0 - (CGFloat)M_PI_2;

    CGFloat minuteAngle =
        minute * (CGFloat)M_PI / 30.0 - (CGFloat)M_PI_2;

    CGFloat secondAngle =
        second * (CGFloat)M_PI / 30.0 - (CGFloat)M_PI_2;

    CGContextSetLineCap(context, kCGLineCapRound);

    CGContextSetLineWidth(context, 2.0);
    CGContextMoveToPoint(context, center.x, center.y);

    CGContextAddLineToPoint(
        context,
        center.x + cos(hourAngle) * radius * 0.48,
        center.y + sin(hourAngle) * radius * 0.48
    );

    CGContextStrokePath(context);

    CGContextSetLineWidth(context, 1.4);
    CGContextMoveToPoint(context, center.x, center.y);

    CGContextAddLineToPoint(
        context,
        center.x + cos(minuteAngle) * radius * 0.72,
        center.y + sin(minuteAngle) * radius * 0.72
    );

    CGContextStrokePath(context);

    CGContextSetStrokeColorWithColor(
        context,
        [UIColor colorWithWhite:1.0 alpha:0.6].CGColor
    );

    CGContextSetLineWidth(context, 0.8);
    CGContextMoveToPoint(context, center.x, center.y);

    CGContextAddLineToPoint(
        context,
        center.x + cos(secondAngle) * radius * 0.82,
        center.y + sin(secondAngle) * radius * 0.82
    );

    CGContextStrokePath(context);

    CGContextSetFillColorWithColor(
        context,
        UIColor.whiteColor.CGColor
    );

    CGContextFillEllipseInRect(
        context,
        CGRectMake(
            center.x - 1.5,
            center.y - 1.5,
            3.0,
            3.0
        )
    );
}

@end

// =====================================
// Battery Reactive Living Idle Face
// =====================================

@interface AZRAIdleFaceView : UIView

@property(nonatomic, strong) UIColor *faceColor;
@property(nonatomic, strong) CAShapeLayer *leftEye;
@property(nonatomic, strong) CAShapeLayer *rightEye;
@property(nonatomic, strong) NSTimer *blinkTimer;
@property(nonatomic, assign) BOOL faceActive;

- (void)setThermalColor:(UIColor *)color;
- (void)setFaceActive:(BOOL)active;
- (void)scheduleNextBlink;
- (void)blink;

@end

@implementation AZRAIdleFaceView

- (instancetype)initWithFrame:(CGRect)frame {

    self = [super initWithFrame:frame];

    if (self) {

        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.userInteractionEnabled = NO;

        _faceColor =
            [UIColor colorWithRed:0.25
                            green:1.0
                             blue:0.48
                            alpha:1.0];

        _faceActive = NO;

        _leftEye = [CAShapeLayer layer];
        _rightEye = [CAShapeLayer layer];

        _leftEye.strokeColor = _faceColor.CGColor;
        _rightEye.strokeColor = _faceColor.CGColor;

        _leftEye.fillColor = UIColor.clearColor.CGColor;
        _rightEye.fillColor = UIColor.clearColor.CGColor;

        _leftEye.lineWidth = 1.7;
        _rightEye.lineWidth = 1.7;

        _leftEye.lineCap = kCALineCapRound;
        _rightEye.lineCap = kCALineCapRound;

        [self.layer addSublayer:_leftEye];
        [self.layer addSublayer:_rightEye];
    }

    return self;
}

- (void)setThermalColor:(UIColor *)color {

    if (!color) return;

    if ([_faceColor isEqual:color]) return;

    [UIView transitionWithView:self
                      duration:1.0
                       options:
        UIViewAnimationOptionTransitionCrossDissolve |
        UIViewAnimationOptionBeginFromCurrentState
                    animations:^{

        self.faceColor = color;

        self.leftEye.strokeColor = color.CGColor;
        self.rightEye.strokeColor = color.CGColor;

        [self setNeedsDisplay];

    } completion:nil];
}

// =====================================
// Eye Layout
// =====================================

- (void)layoutSubviews {

    [super layoutSubviews];

    CGFloat size = MIN(
        self.bounds.size.width,
        self.bounds.size.height
    );

    CGFloat centerX = self.bounds.size.width / 2.0;
    CGFloat centerY = self.bounds.size.height / 2.0;

    CGFloat radius = size * 0.40;

    CGFloat eyeY = centerY - radius * 0.28;
    CGFloat eyeOffset = radius * 0.38;

    CGFloat eyeHeight = 3.0;

    _leftEye.bounds = CGRectMake(0, 0, 2.0, eyeHeight);
    _rightEye.bounds = CGRectMake(0, 0, 2.0, eyeHeight);

    _leftEye.position = CGPointMake(
        centerX - eyeOffset,
        eyeY
    );

    _rightEye.position = CGPointMake(
        centerX + eyeOffset,
        eyeY
    );

    CGMutablePathRef path = CGPathCreateMutable();

    CGPathMoveToPoint(path, NULL, 1.0, 0.0);

    CGPathAddLineToPoint(
        path,
        NULL,
        1.0,
        eyeHeight
    );

    _leftEye.path = path;
    _rightEye.path = path;

    CGPathRelease(path);
}

// =====================================
// Living Face Activation
// =====================================

- (void)setFaceActive:(BOOL)active {

    if (_faceActive == active) return;

    _faceActive = active;

    if (active) {

        [self scheduleNextBlink];

        CABasicAnimation *leftGaze =
            [CABasicAnimation animationWithKeyPath:
                @"transform.translation.x"];

        leftGaze.fromValue = @(-0.65);
        leftGaze.toValue = @(0.65);
        leftGaze.duration = 2.8;
        leftGaze.autoreverses = YES;
        leftGaze.repeatCount = HUGE_VALF;

        leftGaze.timingFunction =
            [CAMediaTimingFunction functionWithName:
                kCAMediaTimingFunctionEaseInEaseOut];

        CABasicAnimation *rightGaze = [leftGaze copy];

        [_leftEye addAnimation:leftGaze
                        forKey:@"azra.eye.gaze"];

        [_rightEye addAnimation:rightGaze
                         forKey:@"azra.eye.gaze"];

    } else {

        [_blinkTimer invalidate];
        _blinkTimer = nil;

        [_leftEye removeAllAnimations];
        [_rightEye removeAllAnimations];

        _leftEye.transform = CATransform3DIdentity;
        _rightEye.transform = CATransform3DIdentity;
    }
}

// =====================================
// Natural Random Blinking
// =====================================

- (void)scheduleNextBlink {

    if (!_faceActive) return;

    [_blinkTimer invalidate];
    _blinkTimer = nil;

    NSTimeInterval interval =
        3.5 + (arc4random_uniform(31) / 10.0);

    _blinkTimer =
        [NSTimer scheduledTimerWithTimeInterval:interval
                                         target:self
                                       selector:@selector(blink)
                                       userInfo:nil
                                        repeats:NO];
}

- (void)blink {

    if (!_faceActive) return;

    CAKeyframeAnimation *blink =
        [CAKeyframeAnimation animationWithKeyPath:
            @"transform.scale.y"];

    blink.values = @[
        @1.0,
        @0.08,
        @1.0
    ];

    blink.keyTimes = @[
        @0.0,
        @0.5,
        @1.0
    ];

    blink.duration = 0.22;

    blink.timingFunction =
        [CAMediaTimingFunction functionWithName:
            kCAMediaTimingFunctionEaseInEaseOut];

    [_leftEye addAnimation:blink
                    forKey:@"azra.eye.blink"];

    [_rightEye addAnimation:blink
                     forKey:@"azra.eye.blink"];

    [self scheduleNextBlink];
}

- (void)dealloc {

    [_blinkTimer invalidate];
    _blinkTimer = nil;
}

// =====================================
// Face Drawing
// =====================================

- (void)drawRect:(CGRect)rect {

    CGContextRef context = UIGraphicsGetCurrentContext();
    if (!context) return;

    CGFloat size = MIN(
        rect.size.width,
        rect.size.height
    );

    CGPoint center = CGPointMake(
        rect.size.width / 2.0,
        rect.size.height / 2.0
    );

    CGFloat radius = size * 0.40;

    UIColor *neonColor =
        self.faceColor ?:
        [UIColor colorWithRed:0.25
                        green:1.0
                         blue:0.48
                        alpha:1.0];

    CGContextSaveGState(context);

    CGContextSetShadowWithColor(
        context,
        CGSizeZero,
        4.0,
        neonColor.CGColor
    );

    CGContextSetStrokeColorWithColor(
        context,
        neonColor.CGColor
    );

    CGContextSetLineWidth(context, 1.7);
    CGContextSetLineCap(context, kCGLineCapRound);

    CGContextStrokeEllipseInRect(
        context,
        CGRectMake(
            center.x - radius,
            center.y - radius,
            radius * 2.0,
            radius * 2.0
        )
    );

    CGContextSetLineWidth(context, 1.8);

    CGContextMoveToPoint(
        context,
        center.x - radius * 0.42,
        center.y + radius * 0.30
    );

    CGContextAddQuadCurveToPoint(
        context,
        center.x,
        center.y + radius * 0.78,
        center.x + radius * 0.42,
        center.y + radius * 0.30
    );

    CGContextStrokePath(context);

    CGContextRestoreGState(context);
}

@end

// =====================================
// Player Icon
// =====================================

@interface AZRAPlayerIconView : UIView
@property(nonatomic, assign) BOOL spotify;
@end

@implementation AZRAPlayerIconView

- (void)drawRect:(CGRect)rect {

    CGContextRef context = UIGraphicsGetCurrentContext();
    if (!context) return;

    CGFloat size = MIN(rect.size.width, rect.size.height);

    CGFloat centerX = rect.size.width / 2.0;
    CGFloat centerY = rect.size.height / 2.0;

    if (self.spotify) {

        CGFloat radius = size * 0.46;

        CGContextSetFillColorWithColor(
            context,
            [UIColor colorWithRed:0.11
                            green:0.72
                             blue:0.32
                            alpha:1.0].CGColor
        );

        CGContextFillEllipseInRect(
            context,
            CGRectMake(
                centerX - radius,
                centerY - radius,
                radius * 2.0,
                radius * 2.0
            )
        );

        CGContextSaveGState(context);

        CGContextSetStrokeColorWithColor(
            context,
            [UIColor colorWithRed:0.02
                            green:0.08
                             blue:0.04
                            alpha:1.0].CGColor
        );

        CGContextSetLineCap(context, kCGLineCapRound);

        CGFloat lineWidth = size * 0.075;
        CGContextSetLineWidth(context, lineWidth);

        CGContextMoveToPoint(
            context,
            centerX - size * 0.24,
            centerY - size * 0.13
        );

        CGContextAddQuadCurveToPoint(
            context,
            centerX,
            centerY - size * 0.27,
            centerX + size * 0.25,
            centerY - size * 0.12
        );

        CGContextStrokePath(context);

        CGContextSetLineWidth(context, lineWidth * 0.85);

        CGContextMoveToPoint(
            context,
            centerX - size * 0.21,
            centerY
        );

        CGContextAddQuadCurveToPoint(
            context,
            centerX,
            centerY - size * 0.10,
            centerX + size * 0.21,
            centerY + size * 0.02
        );

        CGContextStrokePath(context);

        CGContextSetLineWidth(context, lineWidth * 0.7);

        CGContextMoveToPoint(
            context,
            centerX - size * 0.17,
            centerY + size * 0.12
        );

        CGContextAddQuadCurveToPoint(
            context,
            centerX,
            centerY + size * 0.04,
            centerX + size * 0.17,
            centerY + size * 0.14
        );

        CGContextStrokePath(context);

        CGContextRestoreGState(context);

    } else {

        CGContextSetFillColorWithColor(
            context,
            UIColor.whiteColor.CGColor
        );

        CGContextMoveToPoint(
            context,
            centerX - size * 0.23,
            centerY - size * 0.34
        );

        CGContextAddLineToPoint(
            context,
            centerX + size * 0.34,
            centerY
        );

        CGContextAddLineToPoint(
            context,
            centerX - size * 0.23,
            centerY + size * 0.34
        );

        CGContextClosePath(context);
        CGContextFillPath(context);
    }
}

@end

// =====================================
// Natural Dynamic Equalizer - 4 Bars
// =====================================

@interface AZRAEqualizerView : UIView
@property(nonatomic, strong) NSMutableArray<CALayer *> *bars;
@end

@implementation AZRAEqualizerView

- (instancetype)initWithFrame:(CGRect)frame {

    self = [super initWithFrame:frame];

    if (self) {

        self.backgroundColor = UIColor.clearColor;
        self.userInteractionEnabled = NO;

        _bars = [NSMutableArray array];

        NSArray *patterns = @[
            @[
                @0.16, @0.48, @0.82, @0.56,
                @0.24, @0.68, @0.36, @0.16
            ],
            @[
                @0.20, @0.72, @0.42, @0.90,
                @0.58, @0.28, @0.76, @0.20
            ],
            @[
                @0.15, @0.38, @0.76, @0.46,
                @0.88, @0.52, @0.25, @0.15
            ],
            @[
                @0.18, @0.62, @0.30, @0.78,
                @0.44, @0.92, @0.36, @0.18
            ]
        ];

        NSArray *durations = @[
            @1.20,
            @1.47,
            @1.09,
            @1.35
        ];

        NSArray *delays = @[
            @0.00,
            @0.18,
            @0.35,
            @0.09
        ];

        for (NSInteger i = 0; i < 4; i++) {

            CALayer *bar = [CALayer layer];

            bar.backgroundColor =
                [UIColor colorWithWhite:1.0 alpha:0.95].CGColor;

            bar.cornerRadius = 1.0;
            bar.anchorPoint = CGPointMake(0.5, 0.5);

            bar.transform =
                CATransform3DMakeScale(1.0, 0.16, 1.0);

            [self.layer addSublayer:bar];
            [_bars addObject:bar];

            CAKeyframeAnimation *animation =
                [CAKeyframeAnimation
                    animationWithKeyPath:@"transform.scale.y"];

            animation.values = patterns[i];

            animation.keyTimes = @[
                @0.00,
                @0.14,
                @0.28,
                @0.42,
                @0.57,
                @0.71,
                @0.86,
                @1.00
            ];

            animation.duration =
                [durations[i] doubleValue];

            animation.repeatCount = HUGE_VALF;
            animation.calculationMode = kCAAnimationCubic;

            animation.beginTime =
                CACurrentMediaTime() +
                [delays[i] doubleValue];

            [bar addAnimation:animation
                       forKey:@"azra.equalizer.motion"];
        }
    }

    return self;
}

- (void)layoutSubviews {

    [super layoutSubviews];

    CGFloat count = 4.0;

    CGFloat barWidth = 1.8;
    CGFloat spacing = 3.2;

    CGFloat totalWidth =
        count * barWidth + (count - 1.0) * spacing;

    CGFloat startX =
        (self.bounds.size.width - totalWidth) / 2.0;

    CGFloat barHeight =
        self.bounds.size.height * 0.90;

    for (NSInteger i = 0; i < self.bars.count; i++) {

        CALayer *bar = self.bars[i];

        bar.bounds = CGRectMake(
            0,
            0,
            barWidth,
            barHeight
        );

        bar.position = CGPointMake(
            startX + i * (barWidth + spacing) + barWidth / 2.0,
            self.bounds.size.height / 2.0
        );
    }
}

@end

// =====================================
// AZRA Minimal Spider Silhouette
// =====================================

@interface AZRASpiderFigure : UIView
@property(nonatomic, strong) CALayer *leftArmPivot;
@property(nonatomic, strong) CALayer *rightArmPivot;
@property(nonatomic, strong) CALayer *leftLegPivot;
@property(nonatomic, strong) CALayer *rightLegPivot;
- (void)startLimbMotion;
- (void)stopLimbMotion;
@end

@implementation AZRASpiderFigure

- (CAShapeLayer *)shapeLayerWithPath:(UIBezierPath *)path {
    CAShapeLayer *shape = [CAShapeLayer layer];
    shape.frame = self.bounds;
    shape.path = path.CGPath;
    shape.fillColor = UIColor.blackColor.CGColor;
    shape.strokeColor = UIColor.clearColor.CGColor;
    shape.lineJoin = kCALineJoinRound;
    return shape;
}

- (CALayer *)limbPivotAt:(CGPoint)pivot path:(UIBezierPath *)path {
    CALayer *pivotLayer = [CALayer layer];
    pivotLayer.bounds = self.bounds;
    pivotLayer.position = pivot;
    pivotLayer.anchorPoint = CGPointMake(pivot.x / 24.0, pivot.y / 30.0);
    pivotLayer.backgroundColor = UIColor.clearColor.CGColor;
    CAShapeLayer *shape = [self shapeLayerWithPath:path];
    [pivotLayer addSublayer:shape];
    return pivotLayer;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;
    self.userInteractionEnabled = NO;

    // Solid, tapered arms and legs: no stick-figure outlines.
    UIBezierPath *leftArm = [UIBezierPath bezierPath];
    [leftArm moveToPoint:CGPointMake(9.0, 10.0)];
    [leftArm addCurveToPoint:CGPointMake(1.0, 4.0) controlPoint1:CGPointMake(5.5, 8.0) controlPoint2:CGPointMake(3.0, 3.0)];
    [leftArm addQuadCurveToPoint:CGPointMake(0.0, 5.7) controlPoint:CGPointMake(0.0, 5.0)];
    [leftArm addCurveToPoint:CGPointMake(8.7, 12.0) controlPoint1:CGPointMake(3.4, 7.5) controlPoint2:CGPointMake(6.4, 10.7)];
    [leftArm closePath];

    UIBezierPath *rightArm = [UIBezierPath bezierPath];
    [rightArm moveToPoint:CGPointMake(15.0, 10.0)];
    [rightArm addCurveToPoint:CGPointMake(23.0, 4.0) controlPoint1:CGPointMake(18.5, 8.0) controlPoint2:CGPointMake(21.0, 3.0)];
    [rightArm addQuadCurveToPoint:CGPointMake(24.0, 5.7) controlPoint:CGPointMake(24.0, 5.0)];
    [rightArm addCurveToPoint:CGPointMake(15.3, 12.0) controlPoint1:CGPointMake(20.6, 7.5) controlPoint2:CGPointMake(17.6, 10.7)];
    [rightArm closePath];

    UIBezierPath *leftLeg = [UIBezierPath bezierPath];
    [leftLeg moveToPoint:CGPointMake(9.2, 18.0)];
    [leftLeg addCurveToPoint:CGPointMake(4.0, 29.0) controlPoint1:CGPointMake(8.0, 21.0) controlPoint2:CGPointMake(3.5, 25.0)];
    [leftLeg addQuadCurveToPoint:CGPointMake(2.2, 28.0) controlPoint:CGPointMake(2.0, 29.0)];
    [leftLeg addCurveToPoint:CGPointMake(7.5, 16.8) controlPoint1:CGPointMake(4.0, 23.0) controlPoint2:CGPointMake(6.0, 19.0)];
    [leftLeg closePath];

    UIBezierPath *rightLeg = [UIBezierPath bezierPath];
    [rightLeg moveToPoint:CGPointMake(14.8, 18.0)];
    [rightLeg addCurveToPoint:CGPointMake(20.0, 29.0) controlPoint1:CGPointMake(16.0, 21.0) controlPoint2:CGPointMake(20.5, 25.0)];
    [rightLeg addQuadCurveToPoint:CGPointMake(21.8, 28.0) controlPoint:CGPointMake(22.0, 29.0)];
    [rightLeg addCurveToPoint:CGPointMake(16.5, 16.8) controlPoint1:CGPointMake(20.0, 23.0) controlPoint2:CGPointMake(18.0, 19.0)];
    [rightLeg closePath];

    _leftArmPivot = [self limbPivotAt:CGPointMake(9.0, 10.0) path:leftArm];
    _rightArmPivot = [self limbPivotAt:CGPointMake(15.0, 10.0) path:rightArm];
    _leftLegPivot = [self limbPivotAt:CGPointMake(9.2, 18.0) path:leftLeg];
    _rightLegPivot = [self limbPivotAt:CGPointMake(14.8, 18.0) path:rightLeg];
    [self.layer addSublayer:_leftLegPivot];
    [self.layer addSublayer:_rightLegPivot];
    [self.layer addSublayer:_leftArmPivot];
    [self.layer addSublayer:_rightArmPivot];

    CAShapeLayer *body = [CAShapeLayer layer];
    UIBezierPath *torso = [UIBezierPath bezierPath];
    [torso moveToPoint:CGPointMake(8.4, 8.2)];
    [torso addQuadCurveToPoint:CGPointMake(15.6, 8.2) controlPoint:CGPointMake(12.0, 7.1)];
    [torso addCurveToPoint:CGPointMake(14.4, 20.0) controlPoint1:CGPointMake(16.2, 12.0) controlPoint2:CGPointMake(15.4, 17.0)];
    [torso addQuadCurveToPoint:CGPointMake(12.0, 21.0) controlPoint:CGPointMake(13.0, 21.0)];
    [torso addQuadCurveToPoint:CGPointMake(9.6, 20.0) controlPoint:CGPointMake(11.0, 21.0)];
    [torso addCurveToPoint:CGPointMake(8.4, 8.2) controlPoint1:CGPointMake(8.6, 17.0) controlPoint2:CGPointMake(7.8, 12.0)];
    [torso closePath];
    body.path = torso.CGPath;
    body.fillColor = UIColor.blackColor.CGColor;
    [self.layer addSublayer:body];

    CAShapeLayer *mask = [CAShapeLayer layer];
    UIBezierPath *head = [UIBezierPath bezierPath];
    [head moveToPoint:CGPointMake(12.0, 0.4)];
    [head addCurveToPoint:CGPointMake(16.2, 4.1) controlPoint1:CGPointMake(15.8, 0.3) controlPoint2:CGPointMake(16.8, 2.0)];
    [head addQuadCurveToPoint:CGPointMake(12.0, 8.2) controlPoint:CGPointMake(15.8, 7.5)];
    [head addQuadCurveToPoint:CGPointMake(7.8, 4.1) controlPoint:CGPointMake(8.2, 7.5)];
    [head addCurveToPoint:CGPointMake(12.0, 0.4) controlPoint1:CGPointMake(7.2, 2.0) controlPoint2:CGPointMake(8.2, 0.3)];
    [head closePath];
    mask.path = head.CGPath;
    mask.fillColor = UIColor.blackColor.CGColor;
    [self.layer addSublayer:mask];
    return self;
}

- (void)animatePivot:(CALayer *)layer angle:(CGFloat)angle duration:(CGFloat)duration key:(NSString *)key {
    CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath:@"transform.rotation.z"];
    animation.values = @[@0.0, @(angle), @(-angle * 0.45), @0.0];
    animation.keyTimes = @[@0.0, @0.36, @0.72, @1.0];
    animation.duration = duration;
    animation.repeatCount = HUGE_VALF;
    animation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [layer addAnimation:animation forKey:key];
}

- (void)startLimbMotion {
    [self animatePivot:_leftArmPivot angle:-0.48 duration:0.46 key:@"azra.spider.arm.left"];
    [self animatePivot:_rightArmPivot angle:0.48 duration:0.50 key:@"azra.spider.arm.right"];
    [self animatePivot:_leftLegPivot angle:0.34 duration:0.58 key:@"azra.spider.leg.left"];
    [self animatePivot:_rightLegPivot angle:-0.34 duration:0.54 key:@"azra.spider.leg.right"];
}

- (void)stopLimbMotion {
    [_leftArmPivot removeAllAnimations];
    [_rightArmPivot removeAllAnimations];
    [_leftLegPivot removeAllAnimations];
    [_rightLegPivot removeAllAnimations];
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

    azraWidth =
        AZRAReadNumber(defaults, @"width", 180.0);

    azraHeight =
        AZRAReadNumber(defaults, @"height", 38.0);

    azraHorizontal =
        AZRAReadNumber(defaults, @"horizontal", 0.0);

    azraVertical =
        AZRAReadNumber(defaults, @"vertical", 12.0);

    azraRadius =
        AZRAReadNumber(defaults, @"radius", azraHeight / 2.0);

    CGRect bounds = UIScreen.mainScreen.bounds;

    azraWidth = MAX(110.0, MIN(280.0, azraWidth));
    azraHeight = MAX(28.0, MIN(65.0, azraHeight));

    azraHorizontal =
        MAX(-100.0, MIN(100.0, azraHorizontal));

    azraVertical =
        MAX(0.0, MIN(100.0, azraVertical));

    azraRadius =
        MAX(0.0, MIN(azraHeight / 2.0, azraRadius));

    if (bounds.size.width > 0) {

        azraWidth = MIN(
            azraWidth,
            MAX(1.0, bounds.size.width - 20.0)
        );
    }
}

// =====================================
// Battery Temperature Monitor
// AppleSmartBattery / IOKit
// =====================================

typedef CFMutableDictionaryRef (*AZRAIOServiceMatchingFunc)(
    const char *
);

typedef io_service_t (*AZRAIOServiceGetMatchingServiceFunc)(
    mach_port_t,
    CFDictionaryRef
);

typedef kern_return_t (*AZRAIORegistryCreatePropertiesFunc)(
    io_registry_entry_t,
    CFMutableDictionaryRef *,
    CFAllocatorRef,
    IOOptionBits
);

typedef kern_return_t (*AZRAIOObjectReleaseFunc)(
    io_object_t
);

static BOOL AZRAReadBatteryTemperature(CGFloat *temperature) {

    static void *ioKitHandle = NULL;

    static AZRAIOServiceMatchingFunc serviceMatching = NULL;
    static AZRAIOServiceGetMatchingServiceFunc getMatchingService = NULL;
    static AZRAIORegistryCreatePropertiesFunc createProperties = NULL;
    static AZRAIOObjectReleaseFunc objectRelease = NULL;

    static dispatch_once_t onceToken;

    dispatch_once(&onceToken, ^{

        ioKitHandle = dlopen(
            "/System/Library/Frameworks/IOKit.framework/IOKit",
            RTLD_LAZY
        );

        if (!ioKitHandle) return;

        serviceMatching =
            (AZRAIOServiceMatchingFunc)dlsym(
                ioKitHandle,
                "IOServiceMatching"
            );

        getMatchingService =
            (AZRAIOServiceGetMatchingServiceFunc)dlsym(
                ioKitHandle,
                "IOServiceGetMatchingService"
            );

        createProperties =
            (AZRAIORegistryCreatePropertiesFunc)dlsym(
                ioKitHandle,
                "IORegistryEntryCreateCFProperties"
            );

        objectRelease =
            (AZRAIOObjectReleaseFunc)dlsym(
                ioKitHandle,
                "IOObjectRelease"
            );
    });

    if (!serviceMatching ||
        !getMatchingService ||
        !createProperties ||
        !objectRelease) {
        return NO;
    }

    /*
     * IOPMPowerSource is the power-source dictionary used by battery
     * information readers. AppleSmartBattery is retained as a fallback.
     *
     * On these iOS battery services, Temperature is commonly reported
     * as hundredths of a degree Celsius (e.g. 4100 = 41.00Ã‚Â°C).
     * Do NOT interpret it as Kelvin.
     */
    const char *serviceNames[] = {
        "IOPMPowerSource",
        "AppleSmartBattery"
    };

    for (NSUInteger index = 0;
         index < sizeof(serviceNames) / sizeof(serviceNames[0]);
         index++) {

        CFMutableDictionaryRef matching =
            serviceMatching(serviceNames[index]);

        if (!matching) continue;

        io_service_t service =
            getMatchingService(0, matching);

        if (!service) continue;

        CFMutableDictionaryRef properties = NULL;

        kern_return_t result =
            createProperties(
                service,
                &properties,
                kCFAllocatorDefault,
                0
            );

        objectRelease(service);

        if (result != KERN_SUCCESS || !properties) {
            continue;
        }

        CFTypeRef temperatureValue =
            CFDictionaryGetValue(
                properties,
                CFSTR("Temperature")
            );

        double raw = 0.0;
        BOOL hasNumber = NO;

        if (temperatureValue &&
            CFGetTypeID(temperatureValue) == CFNumberGetTypeID()) {

            hasNumber = CFNumberGetValue(
                (CFNumberRef)temperatureValue,
                kCFNumberDoubleType,
                &raw
            );
        }

        CFRelease(properties);

        if (!hasNumber || !isfinite(raw)) {
            continue;
        }

        CGFloat batteryTemperature = (CGFloat)(raw / 100.0);

        /*
         * Physical sanity check prevents invalid values or a different
         * property scale from accidentally changing the face color.
         */
        if (batteryTemperature < 0.0 ||
            batteryTemperature > 80.0) {
            continue;
        }

        if (temperature) {
            *temperature = batteryTemperature;
        }

        return YES;
    }

    /*
     * If SpringBoard cannot read either registry service (for example
     * because of an entitlement restriction), keep the last valid color.
     */
    return NO;
}

// =====================================
// Battery Temperature Colors
// =====================================

static UIColor *AZRAColorForBatteryTemperature(
    CGFloat temperature
) {

    // Below 37Ã‚Â°C: Green
    if (temperature < 37.0) {

        return [UIColor colorWithRed:0.25
                               green:1.0
                                blue:0.48
                               alpha:1.0];
    }

    // 37Ã‚Â°C to below 42Ã‚Â°C: Orange
    if (temperature < 42.0) {

        return [UIColor colorWithRed:1.0
                               green:0.43
                                blue:0.12
                               alpha:1.0];
    }

    // 42Ã‚Â°C and above: Red
    return [UIColor colorWithRed:1.0
                           green:0.12
                            blue:0.16
                           alpha:1.0];
}

// =====================================
// Update Battery Temperature Color
// =====================================

static void AZRAUpdateBatteryTemperature(void) {

    if (!azraIdleFace) return;

    CGFloat temperature = NAN;

    if (!AZRAReadBatteryTemperature(&temperature)) {
        // Preserve the last valid color.
        return;
    }

    UIColor *color =
        AZRAColorForBatteryTemperature(temperature);

    if (!color) return;

    if ([azraLastBatteryColor isEqual:color]) {
        return;
    }

    azraLastBatteryColor = color;

    AZRAIdleFaceView *face =
        (AZRAIdleFaceView *)azraIdleFace;

    [face setThermalColor:color];
}

// =====================================
// Media Controller
// =====================================

static id AZRAGetMediaController(void) {

    Class controllerClass =
        NSClassFromString(@"SBMediaController");

    if (!controllerClass) return nil;

    SEL sharedSelector =
        NSSelectorFromString(@"sharedInstance");

    if (![controllerClass respondsToSelector:sharedSelector]) {
        return nil;
    }

    return ((id (*)(id, SEL))objc_msgSend)(
        controllerClass,
        sharedSelector
    );
}

// =====================================
// MediaRemote Now Playing Information
// =====================================

static void AZRARequestNowPlayingInfo(void) {

    static AZRAMediaRemoteGetInfoFunction getInfo = NULL;
    static dispatch_once_t onceToken;

    dispatch_once(&onceToken, ^{

        void *handle = dlopen(
            "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
            RTLD_LAZY
        );

        if (handle) {

            getInfo =
                (AZRAMediaRemoteGetInfoFunction)dlsym(
                    handle,
                    "MRMediaRemoteGetNowPlayingInfo"
                );
        }
    });

    if (!getInfo) return;

    NSUInteger requestToken = ++azraMediaRequestToken;

    getInfo(
        dispatch_get_main_queue(),
        ^(CFDictionaryRef information) {

            if (requestToken != azraMediaRequestToken) {
                return;
            }

            if (information &&
                CFGetTypeID(information) == CFDictionaryGetTypeID()) {

                NSDictionary *dictionary =
                    (__bridge NSDictionary *)information;

                azraNowPlayingInfo = [dictionary copy];

            } else {

                azraNowPlayingInfo = nil;
            }

            AZRAUpdateMusic();
        }
    );
}

// =====================================
// Unified Music Information
// =====================================

static NSDictionary *AZRAGetMusicInfo(void) {

    NSMutableDictionary *result =
        [NSMutableDictionary dictionary];

    NSDictionary *standardInfo =
        [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo;

    if ([standardInfo isKindOfClass:[NSDictionary class]]) {
        [result addEntriesFromDictionary:standardInfo];
    }

    id controller = AZRAGetMediaController();

    SEL infoSelector =
        NSSelectorFromString(@"nowPlayingInfo");

    if (controller &&
        [controller respondsToSelector:infoSelector]) {

        id controllerInfo =
            ((id (*)(id, SEL))objc_msgSend)(
                controller,
                infoSelector
            );

        if ([controllerInfo isKindOfClass:[NSDictionary class]]) {
            [result addEntriesFromDictionary:controllerInfo];
        }
    }

    if ([azraNowPlayingInfo isKindOfClass:[NSDictionary class]]) {
        [result addEntriesFromDictionary:azraNowPlayingInfo];
    }

    return result;
}

// =====================================
// Flexible Metadata Reader
// =====================================

static NSString *AZRAReadMetadataString(
    NSDictionary *info,
    NSArray<NSString *> *keys
) {

    for (NSString *key in keys) {

        id value = info[key];

        if ([value isKindOfClass:[NSString class]]) {

            NSString *text =
                [(NSString *)value
                    stringByTrimmingCharactersInSet:
                    [NSCharacterSet whitespaceAndNewlineCharacterSet]];

            if (text.length > 0) {
                return text;
            }
        }
    }

    return nil;
}

// =====================================
// Music Playback Detection
// =====================================

static BOOL AZRAIsMusicPlaying(void) {

    id controller = AZRAGetMediaController();

    SEL playingSelector =
        NSSelectorFromString(@"isPlaying");

    if (controller &&
        [controller respondsToSelector:playingSelector]) {

        return ((BOOL (*)(id, SEL))objc_msgSend)(
            controller,
            playingSelector
        );
    }

    MPNowPlayingInfoCenter *center =
        [MPNowPlayingInfoCenter defaultCenter];

    NSDictionary *info = center.nowPlayingInfo;

    id rateValue =
        info[MPNowPlayingInfoPropertyPlaybackRate];

    if ([rateValue respondsToSelector:@selector(doubleValue)]) {

        CGFloat playbackRate = [rateValue doubleValue];

        return isfinite(playbackRate) && playbackRate > 0.0;
    }

    return NO;
}

// =====================================
// Spotify Detection
// =====================================

static BOOL AZRADetectSpotify(void) {

    id controller = AZRAGetMediaController();

    if (!controller) return NO;

    SEL appSelector =
        NSSelectorFromString(@"nowPlayingApplication");

    if (![controller respondsToSelector:appSelector]) {
        return NO;
    }

    id application =
        ((id (*)(id, SEL))objc_msgSend)(
            controller,
            appSelector
        );

    if (!application) return NO;

    SEL bundleSelector =
        NSSelectorFromString(@"bundleIdentifier");

    if (![application respondsToSelector:bundleSelector]) {
        return NO;
    }

    id bundleIdentifier =
        ((id (*)(id, SEL))objc_msgSend)(
            application,
            bundleSelector
        );

    return [bundleIdentifier isKindOfClass:[NSString class]] &&
           [bundleIdentifier isEqualToString:@"com.spotify.client"];
}

// =====================================
// Music UI and Fade Transitions
// =====================================

static void AZRAUpdateMusic(void) {

    if (!azraLabel ||
        !azraClockView ||
        !azraIdleFace ||
        !azraPlayerIcon ||
        !azraEqualizer) {
        return;
    }

    NSDictionary *info = AZRAGetMusicInfo();

    BOOL playing = AZRAIsMusicPlaying();

    azraIsPlaying = playing;

    // Music always wins: interrupt and hide the spider if playback starts.
    if (playing && azraSpiderAnimating) {
        azraSpiderPending = YES;
        azraSpiderAnimating = NO;
        [azraSpiderContainer.layer removeAllAnimations];
        [azraSpiderFigure.layer removeAllAnimations];
        [(AZRASpiderFigure *)azraSpiderFigure stopLimbMotion];
        azraSpiderContainer.hidden = YES;
        azraSpiderContainer.alpha = 1.0;
        azraSpiderFigure.alpha = 0.0;
        azraSpiderFigure.transform = CGAffineTransformMakeTranslation(0.0, -25.0);
        azraSpiderWeb.strokeEnd = 0.0;
    }

    // A charging animation never competes with the music presentation.
    if (!playing && azraSpiderPending && !azraSpiderAnimating) {
        dispatch_async(dispatch_get_main_queue(), ^{
            AZRAPlaySpiderAnimation();
        });
    }

    [(AZRAIdleFaceView *)azraIdleFace
        setFaceActive:!playing];

    if (playing) {

        NSString *title = AZRAReadMetadataString(
            info,
            @[
                MPMediaItemPropertyTitle,
                @"kMRMediaRemoteNowPlayingInfoTitle",
                @"title",
                @"Title"
            ]
        );

        NSString *artist = AZRAReadMetadataString(
            info,
            @[
                MPMediaItemPropertyArtist,
                @"kMRMediaRemoteNowPlayingInfoArtist",
                @"artist",
                @"Artist"
            ]
        );

        if (title.length && artist.length) {

            azraLabel.text =
                [NSString stringWithFormat:@"%@\n%@",
                 title,
                 artist];

        } else if (title.length) {

            azraLabel.text = title;

        } else if (artist.length) {

            azraLabel.text = artist;

        } else {

            azraLabel.text = @"Music";
        }

        azraLabel.numberOfLines = 2;

        azraLabel.font =
            [UIFont systemFontOfSize:10.0
                              weight:UIFontWeightSemibold];

        azraLabel.textAlignment = NSTextAlignmentCenter;

        azraIsSpotify = AZRADetectSpotify();

        AZRAPlayerIconView *icon =
            (AZRAPlayerIconView *)azraPlayerIcon;

        if (icon.spotify != azraIsSpotify) {
            icon.spotify = azraIsSpotify;
            [icon setNeedsDisplay];
        }

    } else {

        azraLabel.text = @"";
        azraLabel.numberOfLines = 1;

        azraLabel.font =
            [UIFont systemFontOfSize:11.0
                              weight:UIFontWeightSemibold];

        azraLabel.textAlignment = NSTextAlignmentCenter;

        azraIsSpotify = NO;

        AZRAPlayerIconView *icon =
            (AZRAPlayerIconView *)azraPlayerIcon;

        if (icon.spotify) {
            icon.spotify = NO;
            [icon setNeedsDisplay];
        }
    }

    if (!azraMusicModeInitialized) {

        azraMusicModeInitialized = YES;
        azraLastMusicMode = playing;

        azraClockView.hidden = playing;
        azraIdleFace.hidden = playing;

        azraPlayerIcon.hidden = !playing;
        azraEqualizer.hidden = !playing;

        azraLabel.alpha = playing ? 1.0 : 0.0;

        azraClockView.alpha = playing ? 0.0 : 1.0;
        azraIdleFace.alpha = playing ? 0.0 : 1.0;

        azraPlayerIcon.alpha = playing ? 1.0 : 0.0;
        azraEqualizer.alpha = playing ? 1.0 : 0.0;

        return;
    }

    if (azraLastMusicMode != playing) {

        azraLastMusicMode = playing;

        azraClockView.hidden = NO;
        azraIdleFace.hidden = NO;
        azraPlayerIcon.hidden = NO;
        azraEqualizer.hidden = NO;

        [UIView animateWithDuration:0.42
                              delay:0
                            options:
                                UIViewAnimationOptionBeginFromCurrentState |
                                UIViewAnimationOptionCurveEaseInOut
                         animations:^{

            azraClockView.alpha = playing ? 0.0 : 1.0;
            azraIdleFace.alpha = playing ? 0.0 : 1.0;

            azraPlayerIcon.alpha = playing ? 1.0 : 0.0;
            azraEqualizer.alpha = playing ? 1.0 : 0.0;

            azraLabel.alpha = playing ? 1.0 : 0.0;

        } completion:^(BOOL finished) {

            if (!finished) return;

            if (azraLastMusicMode != playing) return;

            azraClockView.hidden = playing;
            azraIdleFace.hidden = playing;

            azraPlayerIcon.hidden = !playing;
            azraEqualizer.hidden = !playing;
        }];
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
        !azraClockView ||
        !azraPlayerIcon ||
        !azraEqualizer) {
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
        (screen.size.width - width) / 2.0 +
        azraHorizontal;

    CGFloat y = azraVertical;

    x = MAX(
        10.0,
        MIN(x, screen.size.width - width - 10.0)
    );

    y = MAX(
        0.0,
        MIN(y, screen.size.height - height)
    );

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

        azraPlayerIcon.frame = CGRectMake(
            8.0,
            (height - sideSize) / 2.0,
            sideSize,
            sideSize
        );

        CGFloat leftSpace = 34.0;
        CGFloat rightSpace = 36.0;

        azraLabel.frame = CGRectMake(
            leftSpace,
            3.0,
            MAX(30.0, width - leftSpace - rightSpace),
            height - 6.0
        );

        azraEqualizer.frame = CGRectMake(
            width - 31.0,
            (height - 22.0) / 2.0,
            25.0,
            22.0
        );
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
@end

static void AZRAPlaySpiderAnimation(void) {
    if (!azraSpiderContainer || !azraSpiderFigure || !azraSpiderWeb ||
        azraSpiderAnimating || azraIsPlaying) {
        if (azraIsPlaying) azraSpiderPending = YES;
        return;
    }

    azraSpiderPending = NO;
    azraSpiderAnimating = YES;

    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *container = azraSpiderContainer;
        UIView *figure = azraSpiderFigure;
        CAShapeLayer *web = azraSpiderWeb;

        if (!container || !figure || !web) {
            azraSpiderAnimating = NO;
            return;
        }

        [container.layer removeAllAnimations];
        [figure.layer removeAllAnimations];
        [(AZRASpiderFigure *)figure stopLimbMotion];

        container.hidden = NO;
        container.alpha = 1.0;
        container.transform = CGAffineTransformIdentity;
        figure.alpha = 0.0;
        figure.transform = CGAffineTransformMakeTranslation(0.0, -25.0);
        web.strokeEnd = 0.0;

        CABasicAnimation *threadDrop =
            [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
        threadDrop.fromValue = @0.0;
        threadDrop.toValue = @1.0;
        threadDrop.duration = 0.62;
        threadDrop.timingFunction =
            [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        web.strokeEnd = 1.0;
        [web addAnimation:threadDrop forKey:@"azra.spider.web.drop"];

        [UIView animateWithDuration:0.68
                              delay:0.0
             usingSpringWithDamping:0.78
              initialSpringVelocity:0.25
                            options:UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            figure.alpha = 1.0;
            figure.transform = CGAffineTransformIdentity;
        } completion:^(BOOL finished) {
            if (!finished || !azraSpiderAnimating) return;

            [(AZRASpiderFigure *)figure startLimbMotion];

            // A brief, restrained hanging pose before the climb.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                         (int64_t)(1.15 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                if (!azraSpiderAnimating || !azraSpiderFigure) return;

                [(AZRASpiderFigure *)figure stopLimbMotion];

                // Climb smoothly back into the capsule; the capsule is
                // already layered above the spider and masks its entrance.
                [UIView animateWithDuration:0.92
                                      delay:0.0
                                    options:UIViewAnimationOptionCurveEaseInOut
                                 animations:^{
                    figure.transform = CGAffineTransformMakeTranslation(0.0, -48.0);
                    figure.alpha = 0.0;
                    container.alpha = 0.0;
                    web.strokeEnd = 0.0;
                } completion:^(BOOL done) {
                    container.hidden = YES;
                    container.alpha = 1.0;
                    figure.alpha = 0.0;
                    figure.transform = CGAffineTransformMakeTranslation(0.0, -25.0);
                    web.strokeEnd = 0.0;
                    [container.layer removeAllAnimations];
                    [figure.layer removeAllAnimations];
                    azraSpiderAnimating = NO;
                }];
            });
        }];
    });
}

@implementation AZRAIslandController

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutSpider];
}

- (void)setupSpider {
    if (azraSpiderContainer) return;

    azraSpiderContainer = [[UIView alloc] initWithFrame:CGRectZero];
    azraSpiderContainer.backgroundColor = UIColor.clearColor;
    azraSpiderContainer.opaque = NO;
    azraSpiderContainer.userInteractionEnabled = NO;
    azraSpiderContainer.clipsToBounds = NO;

    azraSpiderWeb = [CAShapeLayer layer];
    azraSpiderWeb.strokeColor = [UIColor colorWithWhite:0.0 alpha:0.82].CGColor;
    azraSpiderWeb.fillColor = UIColor.clearColor.CGColor;
    azraSpiderWeb.lineWidth = 0.8;
    azraSpiderWeb.lineCap = kCALineCapRound;
    [azraSpiderContainer.layer addSublayer:azraSpiderWeb];

    azraSpiderFigure = [[AZRASpiderFigure alloc] initWithFrame:CGRectMake(0.0, 25.0, 24.0, 30.0)];
    azraSpiderFigure.alpha = 0.0;
    [azraSpiderContainer addSubview:azraSpiderFigure];

    // Add the spider first; the capsule is brought above it afterwards.
    [self.view addSubview:azraSpiderContainer];
    [self.view bringSubviewToFront:azraCapsule];
    azraSpiderContainer.hidden = YES;
}

- (void)layoutSpider {
    if (!azraSpiderContainer || !azraCapsule) return;

    CGRect capsuleFrame = azraCapsule.frame;
    azraSpiderContainer.frame =
        CGRectMake(CGRectGetMidX(capsuleFrame) - 12.0,
                   CGRectGetMaxY(capsuleFrame) - 1.0,
                   24.0, 58.0);

    azraSpiderWeb.frame = azraSpiderContainer.bounds;
    UIBezierPath *webPath = [UIBezierPath bezierPath];
    [webPath moveToPoint:CGPointMake(12.0, 0.0)];
    [webPath addLineToPoint:CGPointMake(12.0, 27.0)];
    azraSpiderWeb.path = webPath.CGPath;
    azraSpiderFigure.frame = CGRectMake(0.0, 25.0, 24.0, 30.0);
    [self.view bringSubviewToFront:azraCapsule];
}

- (void)batteryStateChanged:(NSNotification *)notification {
    UIDeviceBatteryState state = UIDevice.currentDevice.batteryState;
    BOOL charging =
        (state == UIDeviceBatteryStateCharging ||
         state == UIDeviceBatteryStateFull);

    if (charging && !azraWasCharging) {
        azraWasCharging = YES;

        if (azraIsPlaying) {
            azraSpiderPending = YES;
        } else {
            AZRAPlaySpiderAnimation();
        }
    } else if (!charging) {
        azraWasCharging = NO;
        // A pending animation belongs to this charging session only.
        if (!azraSpiderAnimating) azraSpiderPending = NO;
    }
}

- (void)viewDidLoad {

    [super viewDidLoad];

    self.view.backgroundColor = UIColor.clearColor;
    self.view.opaque = NO;

    azraCapsule = [[UIView alloc] initWithFrame:CGRectZero];

    azraCapsule.backgroundColor = UIColor.blackColor;
    azraCapsule.clipsToBounds = YES;
    azraCapsule.userInteractionEnabled = YES;

    azraLabel = [[UILabel alloc] initWithFrame:CGRectZero];

    azraLabel.textColor = UIColor.whiteColor;
    azraLabel.textAlignment = NSTextAlignmentCenter;

    azraLabel.font =
        [UIFont systemFontOfSize:11.0
                          weight:UIFontWeightSemibold];

    azraLabel.adjustsFontSizeToFitWidth = YES;
    azraLabel.minimumScaleFactor = 0.65;
    azraLabel.numberOfLines = 2;
    azraLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    azraClockView =
        [[AZRAClockView alloc] initWithFrame:CGRectZero];

    azraClockView.backgroundColor = UIColor.clearColor;
    azraClockView.userInteractionEnabled = NO;

    azraIdleFace =
        [[AZRAIdleFaceView alloc] initWithFrame:CGRectZero];

    azraIdleFace.backgroundColor = UIColor.clearColor;
    azraIdleFace.userInteractionEnabled = NO;

    // Initial battery temperature color
    AZRAUpdateBatteryTemperature();

    CABasicAnimation *faceAnimation =
        [CABasicAnimation
            animationWithKeyPath:@"transform.translation.y"];

    faceAnimation.fromValue = @(-1.5);
    faceAnimation.toValue = @(1.5);
    faceAnimation.duration = 0.85;
    faceAnimation.autoreverses = YES;
    faceAnimation.repeatCount = HUGE_VALF;

    [azraIdleFace.layer
        addAnimation:faceAnimation
        forKey:@"azra.face.motion"];

    azraPlayerIcon =
        [[AZRAPlayerIconView alloc] initWithFrame:CGRectZero];

    ((AZRAPlayerIconView *)azraPlayerIcon).spotify = NO;

    azraPlayerIcon.backgroundColor = UIColor.clearColor;
    azraPlayerIcon.userInteractionEnabled = NO;
    azraPlayerIcon.hidden = YES;
    azraPlayerIcon.alpha = 0.0;

    azraEqualizer =
        [[AZRAEqualizerView alloc] initWithFrame:CGRectZero];

    azraEqualizer.backgroundColor = UIColor.clearColor;
    azraEqualizer.hidden = YES;
    azraEqualizer.alpha = 0.0;

    [azraCapsule addSubview:azraLabel];
    [azraCapsule addSubview:azraClockView];
    [azraCapsule addSubview:azraIdleFace];
    [azraCapsule addSubview:azraPlayerIcon];
    [azraCapsule addSubview:azraEqualizer];

    [self.view addSubview:azraCapsule];
    [self setupSpider];
    [self.view bringSubviewToFront:azraCapsule];
    [self layoutSpider];

    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc]
            initWithTarget:self
            action:@selector(toggleIsland)];

    tap.numberOfTapsRequired = 1;

    [azraCapsule addGestureRecognizer:tap];

    AZRAUpdateLayout(NO);

    NSNotificationCenter *center =
        NSNotificationCenter.defaultCenter;

    UIDevice.currentDevice.batteryMonitoringEnabled = YES;
    [center addObserver:self
               selector:@selector(batteryStateChanged:)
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

    azraMusicTimer =
        [NSTimer timerWithTimeInterval:1.0
                                target:self
                              selector:@selector(refreshMusic:)
                              userInfo:nil
                               repeats:YES];

    azraClockTimer =
        [NSTimer timerWithTimeInterval:1.0
                                target:self
                              selector:@selector(refreshClock:)
                              userInfo:nil
                               repeats:YES];

    azraBatteryTimer =
        [NSTimer timerWithTimeInterval:10.0
                                target:self
                              selector:@selector(refreshBatteryTemperature:)
                              userInfo:nil
                               repeats:YES];

    [[NSRunLoop mainRunLoop]
        addTimer:azraMusicTimer
        forMode:NSRunLoopCommonModes];

    [[NSRunLoop mainRunLoop]
        addTimer:azraClockTimer
        forMode:NSRunLoopCommonModes];

    [[NSRunLoop mainRunLoop]
        addTimer:azraBatteryTimer
        forMode:NSRunLoopCommonModes];

    AZRARequestNowPlayingInfo();
    AZRAUpdateMusic();
    AZRAUpdateBatteryTemperature();

    UIDeviceBatteryState initialBatteryState = UIDevice.currentDevice.batteryState;
    azraWasCharging =
        (initialBatteryState == UIDeviceBatteryStateCharging ||
         initialBatteryState == UIDeviceBatteryStateFull);

    if (azraWasCharging) {
        if (azraIsPlaying) {
            azraSpiderPending = YES;
        } else {
            AZRAPlaySpiderAnimation();
        }
    }
}

- (void)refreshMusic:(NSTimer *)timer {

    AZRARequestNowPlayingInfo();
    AZRAUpdateMusic();
}

- (void)refreshClock:(NSTimer *)timer {

    if (!azraIsPlaying) {
        [azraClockView setNeedsDisplay];
    }
}

- (void)refreshBatteryTemperature:(NSTimer *)timer {

    AZRAUpdateBatteryTemperature();
}

- (void)screenChanged:(NSNotification *)notification {

    dispatch_async(dispatch_get_main_queue(), ^{

        AZRALoadPreferences();
        AZRAUpdateLayout(NO);
        [self layoutSpider];
        AZRAUpdateBatteryTemperature();
    });
}

- (void)toggleIsland {

    azraExpanded = !azraExpanded;

    AZRAUpdateLayout(YES);
    [self layoutSpider];
}

- (void)dealloc {

    azraSpiderAnimating = NO;
    azraSpiderPending = NO;
    [azraSpiderFigure.layer removeAllAnimations];
    [(AZRASpiderFigure *)azraSpiderFigure stopLimbMotion];
    [azraSpiderContainer removeFromSuperview];
    azraSpiderContainer = nil;
    azraSpiderFigure = nil;
    azraSpiderWeb = nil;

    [azraMusicTimer invalidate];
    [azraClockTimer invalidate];
    [azraBatteryTimer invalidate];

    azraMusicTimer = nil;
    azraClockTimer = nil;
    azraBatteryTimer = nil;

    [NSNotificationCenter.defaultCenter removeObserver:self];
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
        dispatch_time(
            DISPATCH_TIME_NOW,
            (int64_t)(2 * NSEC_PER_SEC)
        ),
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
