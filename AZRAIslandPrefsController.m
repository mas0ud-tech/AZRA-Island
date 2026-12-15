
#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <CoreFoundation/CoreFoundation.h>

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

- (NSUserDefaults *)azraDefaults {
    return [[NSUserDefaults alloc] initWithSuiteName:@"com.azra.island"];
}

- (void)notifyPreferencesChanged {
    CFNotificationCenterPostNotification(
        CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.azra.island/preferences.changed"),
        NULL,
        NULL,
        YES
    );
}

- (void)setPreferenceValue:(id)value
                 specifier:(PSSpecifier *)specifier {

    NSString *key = [specifier propertyForKey:@"key"];
    if (key.length == 0 || !value) return;

    NSUserDefaults *defaults = [self azraDefaults];

    [defaults setObject:value forKey:key];
    [defaults synchronize];

    [self notifyPreferencesChanged];
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {

    NSString *key = [specifier propertyForKey:@"key"];
    if (key.length == 0) return nil;

    NSUserDefaults *defaults = [self azraDefaults];
    id value = [defaults objectForKey:key];

    if (value) {
        return value;
    }

    return [specifier propertyForKey:@"default"];
}

@end
