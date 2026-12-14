
#import <UIKit/UIKit.h>

static UIWindow *azraWindow;
static UIView *azraCapsule;
static UILabel *azraLabel;
static BOOL azraExpanded = NO;

@interface AZRAIslandController : UIViewController
@end

@implementation AZRAIslandController

- (void)viewDidLoad {
    [super viewDidLoad];

    self.view.backgroundColor = UIColor.clearColor;

    azraCapsule = [[UIView alloc] initWithFrame:
                   CGRectMake(0, 0, 110, 34)];

    azraCapsule.backgroundColor = UIColor.blackColor;
    azraCapsule.layer.cornerRadius = 17;
    azraCapsule.clipsToBounds = YES;

    azraLabel = [[UILabel alloc] initWithFrame:
                 azraCapsule.bounds];

    azraLabel.text = @"AZRA";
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
    azraCapsule.userInteractionEnabled = YES;
}

- (void)toggleIsland {
    azraExpanded = !azraExpanded;

    CGFloat width = azraExpanded ? 220 : 110;

    [UIView animateWithDuration:0.35
                          delay:0
         usingSpringWithDamping:0.75
          initialSpringVelocity:0.4
                        options:UIViewAnimationOptionCurveEaseInOut
                     animations:^{
        azraCapsule.frame =
            CGRectMake(0, 0, width, 34);

        azraLabel.frame = azraCapsule.bounds;
        azraLabel.text =
            azraExpanded ? @"AZRA ISLAND" : @"AZRA";
    } completion:nil];
}

@end

%ctor {
    if (![NSBundle.mainBundle.bundleIdentifier
          isEqualToString:@"com.apple.springboard"]) {
        return;
    }

    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW,
                      (int64_t)(3 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{

        CGRect screen = UIScreen.mainScreen.bounds;

        CGFloat width = 110;
        CGFloat x = (screen.size.width - width) / 2.0;

        azraWindow = [[UIWindow alloc]
                      initWithFrame:CGRectMake(x, 8, width, 34)];

        azraWindow.windowLevel = UIWindowLevelStatusBar + 1;
        azraWindow.backgroundColor = UIColor.clearColor;
        azraWindow.rootViewController =
            [AZRAIslandController new];

        azraWindow.hidden = NO;
    });
}
