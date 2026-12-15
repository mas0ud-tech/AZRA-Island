
#import "AZRAHotspotCollector.h"

#import <sys/types.h>
#import <sys/sysctl.h>

NSString * const AZRAHotspotClientMACKey = @"mac";
NSString * const AZRAHotspotClientIPKey = @"ip";
NSString * const AZRAHotspotClientInterfaceKey = @"interface";
NSString * const AZRAHotspotClientLastSeenKey = @"lastSeen";

static NSString * const kAZRADevicesPath =
    @"/var/mobile/Library/Caches/com.azra.island-hotspot-devices.plist";

static NSString * const kAZRAStatusPath =
    @"/var/mobile/Library/Caches/com.azra.island-hotspot-status.plist";

static NSTimeInterval const kAZRAClientGracePeriod = 240.0;
static NSTimeInterval const kAZRAMonitorStatusMaxAge = 30.0;

static NSDictionary *AZRAReadPlist(NSString *path) {
    NSDictionary *data = [NSDictionary dictionaryWithContentsOfFile:path];

    if (![data isKindOfClass:[NSDictionary class]]) {
        return nil;
    }

    return data;
}

NSDictionary<NSString *, NSDate *> *AZRACopyHotspotLastSeen(void) {
    NSDictionary *data = AZRAReadPlist(kAZRADevicesPath);
    NSDictionary *lastSeen = data[@"lastSeenByMAC"];

    if (![lastSeen isKindOfClass:[NSDictionary class]]) {
        return @{};
    }

    NSMutableDictionary *result = [NSMutableDictionary dictionary];

    [lastSeen enumerateKeysAndObjectsUsingBlock:
        ^(id key, id value, BOOL *stop) {
            if ([key isKindOfClass:[NSString class]] &&
                [value isKindOfClass:[NSDate class]]) {
                result[key] = value;
            }
        }];

    return result;
}

NSArray<NSDictionary *> *AZRACopyHotspotClients(void) {
    NSDictionary *data = AZRAReadPlist(kAZRADevicesPath);

    if (!data) {
        return @[];
    }

    NSDictionary *lastSeen = AZRACopyHotspotLastSeen();
    NSDictionary *clients = data[@"clientsByMAC"];

    if (![clients isKindOfClass:[NSDictionary class]]) {
        return @[];
    }

    NSDate *now = [NSDate date];
    NSMutableArray *result = [NSMutableArray array];

    [clients enumerateKeysAndObjectsUsingBlock:
        ^(id mac, id details, BOOL *stop) {
            if (![mac isKindOfClass:[NSString class]] ||
                ![details isKindOfClass:[NSDictionary class]]) {
                return;
            }

            NSDate *lastActivity = lastSeen[mac];

            if (![lastActivity isKindOfClass:[NSDate class]]) {
                return;
            }

            NSTimeInterval age =
                [now timeIntervalSinceDate:lastActivity];

            if (age < 0 || age > kAZRAClientGracePeriod) {
                return;
            }

            NSMutableDictionary *client = [details mutableCopy];

            client[AZRAHotspotClientMACKey] = mac;
            client[AZRAHotspotClientLastSeenKey] = lastActivity;

            [result addObject:client];
        }];

    return result;
}

BOOL AZRAHotspotIsActive(void) {
    int forwarding = 0;
    size_t size = sizeof(forwarding);

    if (sysctlbyname("net.inet.ip.forwarding",
                     &forwarding,
                     &size,
                     NULL,
                     0) != 0) {
        return NO;
    }

    return forwarding != 0;
}

BOOL AZRAHotspotMonitorIsAvailable(void) {
    NSDictionary *status = AZRAReadPlist(kAZRAStatusPath);

    if (!status) {
        return NO;
    }

    NSString *state = status[@"state"];
    NSDate *updated = status[@"updated"];

    if (![state isKindOfClass:[NSString class]] ||
        ![updated isKindOfClass:[NSDate class]]) {
        return NO;
    }

    if (![state isEqualToString:@"monitoring"]) {
        return NO;
    }

    NSTimeInterval age =
        [[NSDate date] timeIntervalSinceDate:updated];

    return age >= 0 && age <= kAZRAMonitorStatusMaxAge;
}
