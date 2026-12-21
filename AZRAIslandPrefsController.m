
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>

static NSString * const kAZRAPreferencesSuite =
    @"com.azra.island";

static CFStringRef const kAZRAPreferencesChangedNotification =
    CFSTR("com.azra.island/preferences.changed");

@interface AZRAIslandPrefsController : PSListController
@end

@implementation AZRAIslandPrefsController

#pragma mark - Specifiers

- (NSArray *)specifiers {

    if (!_specifiers) {

        _specifiers = [self loadSpecifiersFromPlistName:@"Root"
                                                  target:self];

        if (!_specifiers) {
            _specifiers = [NSMutableArray array];
        }
    }

    return _specifiers;
}

#pragma mark - Defaults

- (NSUserDefaults *)azraDefaults {

    return [[NSUserDefaults alloc]
        initWithSuiteName:kAZRAPreferencesSuite];
}

#pragma mark - Read Preferences

- (id)readPreferenceValue:(PSSpecifier *)specifier {

    NSString *key = [specifier propertyForKey:@"key"];

    if (![key isKindOfClass:[NSString class]] ||
        key.length == 0) {
        return nil;
    }

    NSUserDefaults *defaults = [self azraDefaults];

    id value = [defaults objectForKey:key];

    if (value != nil) {
        return value;
    }

    return [specifier propertyForKey:@"default"];
}

#pragma mark - Save Preferences

- (void)setPreferenceValue:(id)value
                 specifier:(PSSpecifier *)specifier {

    NSString *key = [specifier propertyForKey:@"key"];

    if (![key isKindOfClass:[NSString class]] ||
        key.length == 0 ||
        value == nil) {
        return;
    }

    NSUserDefaults *defaults = [self azraDefaults];

    [defaults setObject:value forKey:key];

    BOOL saved = [defaults synchronize];

    if (!saved) {
        NSLog(@"[AZRA Island] Failed to synchronize preferences.");
    }

    CFNotificationCenterPostNotification(
        CFNotificationCenterGetDarwinNotifyCenter(),
        kAZRAPreferencesChangedNotification,
        NULL,
        NULL,
        YES
    );
}

@end
