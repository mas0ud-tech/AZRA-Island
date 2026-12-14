
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

@interface AZRAIslandPrefsController : PSListController
@end

@implementation AZRAIslandPrefsController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root"
                                                  target:self];
    }
    return _specifiers;
}

- (void)setPreferenceValue:(id)value
                 specifier:(PSSpecifier *)specifier {

    NSString *key = [specifier propertyForKey:@"key"];
    if (key.length == 0) return;

    NSUserDefaults *defaults =
        [[NSUserDefaults alloc] initWithSuiteName:@"com.azra.island"];

    [defaults setObject:value forKey:key];
    [defaults synchronize];

    CFNotificationCenterPostNotification(
        CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.azra.island/preferences.changed"),
        NULL,
        NULL,
        YES
    );
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {

    NSString *key = [specifier propertyForKey:@"key"];

    NSUserDefaults *defaults =
        [[NSUserDefaults alloc] initWithSuiteName:@"com.azra.island"];

    id value = [defaults objectForKey:key];

    if (value) return value;

    return [specifier propertyForKey:@"default"];
}

@end
