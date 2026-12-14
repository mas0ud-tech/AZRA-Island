
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

@interface AZRAIslandPrefsController : PSListController
@end

@implementation AZRAIslandPrefsController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:
                       @"Root"
                       target:self];
    }

    return _specifiers;
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];

    if (key.length == 0) return;

    NSMutableDictionary *settings =
        [[NSUserDefaults standardUserDefaults]
         persistentDomainForName:@"com.azra.island"];

    if (!settings) {
        settings = [NSMutableDictionary dictionary];
    }

    settings[key] = value;

    [[NSUserDefaults standardUserDefaults]
     setPersistentDomain:settings
     forName:@"com.azra.island"];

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

    NSDictionary *settings =
        [[NSUserDefaults standardUserDefaults]
         persistentDomainForName:@"com.azra.island"];

    return settings[key] ?: [specifier propertyForKey:@"default"];
}

@end
