#import "AZRAHotspotCollector.h"

#include <sys/types.h>
#include <sys/sysctl.h>
#include <sys/socket.h>
#include <net/if.h>
#include <net/if_dl.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>

NSString * const AZRAHotspotClientMACKey = @"mac";
NSString * const AZRAHotspotClientIPKey = @"ip";
NSString * const AZRAHotspotClientNameKey = @"name";
NSString * const AZRAHotspotClientInterfaceKey = @"interface";
NSString * const AZRAHotspotClientARPExpireKey = @"arpExpires";
NSString * const AZRAHotspotClientLeaseEndKey = @"leaseEnd";

#ifndef NET_RT_FLAGS
#define NET_RT_FLAGS 2
#endif

#ifndef RTF_LLINFO
#define RTF_LLINFO 0x400
#endif

#ifndef NET_RT_IFLIST2
#define NET_RT_IFLIST2 6
#endif

#ifndef RTM_IFINFO2
#define RTM_IFINFO2 0x12
#endif

#ifndef IFF_UP
#define IFF_UP 0x1
#endif

#ifndef IFF_RUNNING
#define IFF_RUNNING 0x40
#endif

#pragma mark - Routing structures

struct azra_rt_metrics {
    u_int32_t locks;
    u_int32_t mtu;
    u_int32_t hopcount;
    int32_t expire;
    u_int32_t recvpipe;
    u_int32_t sendpipe;
    u_int32_t ssthresh;
    u_int32_t rtt;
    u_int32_t rttvar;
    u_int32_t pksent;
    u_int32_t state;
    u_int32_t filler[3];
};

struct azra_rt_msghdr {
    u_short msglen;
    u_char version;
    u_char type;
    u_short index;
    int flags;
    int addrs;
    pid_t pid;
    int seq;
    int error;
    int use;
    u_int32_t inits;
    struct azra_rt_metrics metrics;
};

struct azra_if_data64 {
    u_char type;
    u_char typelen;
    u_char physical;
    u_char addrlen;
    u_char hdrlen;
    u_char recvquota;
    u_char xmitquota;
    u_char unused;
    u_int32_t mtu;
    u_int32_t metric;
    u_int64_t baudrate;
    u_int64_t ipackets;
    u_int64_t ierrors;
    u_int64_t opackets;
    u_int64_t oerrors;
    u_int64_t collisions;
    u_int64_t ibytes;
    u_int64_t obytes;
    u_int64_t imcasts;
    u_int64_t omcasts;
    u_int64_t iqdrops;
    u_int64_t noproto;
    u_int32_t recvtiming;
    u_int32_t xmittiming;
    struct {
        int32_t sec;
        int32_t usec;
    } lastchange;
};

struct azra_if_msghdr2 {
    u_short msglen;
    u_char version;
    u_char type;
    int addrs;
    int flags;
    u_short index;
    int snd_len;
    int snd_maxlen;
    int snd_drops;
    int timer;
    struct azra_if_data64 data;
};

#define AZRA_SA_SIZE(sa) \
    (((struct sockaddr *)(sa))->sa_len \
        ? (1 + ((((struct sockaddr *)(sa))->sa_len - 1) | 3)) \
        : 4)

#pragma mark - Sysctl reader

static char *AZRAReadSysctl(
    int *mib,
    u_int mibLength,
    size_t *outputLength
) {
    for (int attempt = 0; attempt < 5; attempt++) {
        size_t length = 0;

        if (sysctl(mib, mibLength, NULL, &length, NULL, 0) < 0 ||
            length == 0) {
            return NULL;
        }

        length += length / 8 + 1024;

        char *buffer = malloc(length);
        if (!buffer) return NULL;

        if (sysctl(mib, mibLength, buffer, &length, NULL, 0) == 0) {
            *outputLength = length;
            return buffer;
        }

        free(buffer);

        if (errno != ENOMEM) return NULL;
    }

    return NULL;
}

#pragma mark - Interface helpers

static BOOL AZRAIsTetherBridge(NSString *name) {
    if (![name hasPrefix:@"bridge"]) return NO;

    NSString *digits = [name substringFromIndex:6];

    return digits.length >= 3 && digits.integerValue >= 100;
}

static BOOL AZRAIsAPInterface(NSString *name) {
    return [name hasPrefix:@"ap"];
}

NSArray<NSDictionary *> *AZRACopyHotspotInterfaces(void) {
    int mib[6] = { CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0 };

    size_t length = 0;
    char *buffer = AZRAReadSysctl(mib, 6, &length);

    if (!buffer) return @[];

    NSMutableArray *result = [NSMutableArray array];

    char *next = buffer;
    char *limit = buffer + length;

    while (next + sizeof(struct azra_if_msghdr2) <= limit) {
        struct azra_if_msghdr2 *header =
            (struct azra_if_msghdr2 *)next;

        if (header->msglen == 0 ||
            next + header->msglen > limit) {
            break;
        }

        if (header->type == RTM_IFINFO2) {
            struct sockaddr_dl *link =
                (struct sockaddr_dl *)(header + 1);

            if (link->sdl_nlen > 0 &&
                link->sdl_nlen < IFNAMSIZ) {

                NSString *name =
                    [[NSString alloc] initWithBytes:link->sdl_data
                                             length:link->sdl_nlen
                                           encoding:NSUTF8StringEncoding];

                if (name.length) {
                    BOOL up =
                        (header->flags & IFF_UP) &&
                        (header->flags & IFF_RUNNING);

                    [result addObject:@{
                        @"name": name,
                        @"index": @(header->index),
                        @"up": @(up),
                        @"flags": @((unsigned)header->flags)
                    }];
                }
            }
        }

        next += header->msglen;
    }

    free(buffer);

    return result;
}

BOOL AZRAHotspotIsActive(void) {
    NSArray *interfaces = AZRACopyHotspotInterfaces();

    for (NSDictionary *interface in interfaces) {
        if (![interface[@"up"] boolValue]) continue;

        NSString *name = interface[@"name"];

        if (AZRAIsTetherBridge(name) ||
            AZRAIsAPInterface(name)) {
            return YES;
        }
    }

    int forwarding = 0;
    size_t length = sizeof(forwarding);

    if (sysctlbyname("net.inet.ip.forwarding",
                     &forwarding,
                     &length,
                     NULL,
                     0) == 0) {
        return forwarding != 0;
    }

    return NO;
}

#pragma mark - DHCP names

static NSString *AZRANormaliseMAC(NSString *raw) {
    if (!raw.length) return nil;

    NSRange comma = [raw rangeOfString:@","];

    NSString *body = comma.location == NSNotFound
        ? raw
        : [raw substringFromIndex:comma.location + 1];

    NSArray<NSString *> *parts =
        [body componentsSeparatedByString:@":"];

    if (parts.count != 6) return body.lowercaseString;

    NSMutableArray *normalised =
        [NSMutableArray arrayWithCapacity:6];

    for (NSString *part in parts) {
        unsigned int value = 0;

        [[NSScanner scannerWithString:part] scanHexInt:&value];

        [normalised addObject:
            [NSString stringWithFormat:@"%02x", value & 0xff]];
    }

    return [normalised componentsJoinedByString:@":"];
}

static NSDictionary<NSString *, NSDictionary *> *
AZRACopyDHCPNames(void) {
    NSString *path = @"/var/db/dhcpd_leases";

    NSString *contents =
        [NSString stringWithContentsOfFile:path
                                   encoding:NSUTF8StringEncoding
                                      error:NULL];

    if (!contents.length) return @{};

    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSMutableDictionary *record = nil;

    for (NSString *rawLine in
         [contents componentsSeparatedByString:@"\n"]) {

        NSString *line =
            [rawLine stringByTrimmingCharactersInSet:
                NSCharacterSet.whitespaceCharacterSet];

        if ([line isEqualToString:@"{"]) {
            record = [NSMutableDictionary dictionary];
            continue;
        }

        if ([line isEqualToString:@"}"]) {
            NSString *mac = record[@"mac"];

            if (mac.length) {
                NSDictionary *old = result[mac];
                NSDate *oldDate = old[@"leaseEnd"];
                NSDate *newDate = record[@"leaseEnd"];

                if (!old ||
                    (newDate &&
                     (!oldDate ||
                      [newDate compare:oldDate] == NSOrderedDescending))) {
                    result[mac] = [record copy];
                }
            }

            record = nil;
            continue;
        }

        if (!record) continue;

        NSRange separator = [line rangeOfString:@"="];

        if (separator.location == NSNotFound) continue;

        NSString *key = [line substringToIndex:separator.location];
        NSString *value = [line substringFromIndex:separator.location + 1];

        if ([key isEqualToString:@"name"]) {
            record[@"name"] = value;
        }
        else if ([key isEqualToString:@"hw_address"]) {
            NSString *mac = AZRANormaliseMAC(value);
            if (mac) record[@"mac"] = mac;
        }
        else if ([key isEqualToString:@"lease"]) {
            unsigned long long seconds = 0;

            NSScanner *scanner =
                [NSScanner scannerWithString:value];

            if ([value hasPrefix:@"0x"]) {
                scanner.scanLocation = 2;
            }

            if ([scanner scanHexLongLong:&seconds] && seconds > 0) {
                record[@"leaseEnd"] =
                    [NSDate dateWithTimeIntervalSince1970:seconds];
            }
        }
    }

    return result;
}

#pragma mark - ARP neighbours

static BOOL AZRAIsMulticastMAC(NSString *mac) {
    if (mac.length < 2) return YES;

    unsigned int first = 0;

    [[NSScanner scannerWithString:
        [mac substringToIndex:2]] scanHexInt:&first];

    return (first & 1) != 0;
}

static BOOL AZRAIsHotspotInterfaceName(NSString *name) {
    return AZRAIsTetherBridge(name) ||
           AZRAIsAPInterface(name) ||
           [name isEqualToString:@"en2"];
}

static NSArray<NSDictionary *> *AZRACopyARPEntries(void) {
    int mib[6] = {
        CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_FLAGS, RTF_LLINFO
    };

    size_t length = 0;
    char *buffer = AZRAReadSysctl(mib, 6, &length);

    if (!buffer) return @[];

    NSMutableArray *result = [NSMutableArray array];

    char *next = buffer;
    char *limit = buffer + length;

    while (next + sizeof(struct azra_rt_msghdr) <= limit) {
        struct azra_rt_msghdr *header =
            (struct azra_rt_msghdr *)next;

        if (header->msglen == 0 ||
            next + header->msglen > limit) {
            break;
        }

        char *messageEnd = next + header->msglen;

        struct sockaddr *addresses[8] = {0};

        char *cursor = next + sizeof(struct azra_rt_msghdr);

        for (int bit = 0; bit < 8; bit++) {
            if (!(header->addrs & (1 << bit))) continue;

            if (cursor + sizeof(struct sockaddr) > messageEnd) {
                break;
            }

            struct sockaddr *address =
                (struct sockaddr *)cursor;

            addresses[bit] = address;

            size_t step = AZRA_SA_SIZE(address);

            if (step == 0 || cursor + step > messageEnd) {
                break;
            }

            cursor += step;
        }

        struct sockaddr *destination = addresses[0];
        struct sockaddr *gateway = addresses[1];

        if (destination &&
            gateway &&
            destination->sa_family == AF_INET &&
            gateway->sa_family == AF_LINK) {

            struct sockaddr_in *ip =
                (struct sockaddr_in *)destination;

            struct sockaddr_dl *link =
                (struct sockaddr_dl *)gateway;

            if (link->sdl_alen == 6 &&
                (char *)link + link->sdl_len <= messageEnd) {

                unsigned char *macBytes =
                    (unsigned char *)LLADDR(link);

                NSString *mac = [NSString stringWithFormat:
                    @"%02x:%02x:%02x:%02x:%02x:%02x",
                    macBytes[0], macBytes[1], macBytes[2],
                    macBytes[3], macBytes[4], macBytes[5]];

                char ipBuffer[INET_ADDRSTRLEN] = {0};

                inet_ntop(AF_INET,
                          &ip->sin_addr,
                          ipBuffer,
                          sizeof(ipBuffer));

                char interfaceBuffer[IFNAMSIZ] = {0};

                if_indextoname(link->sdl_index, interfaceBuffer);

                NSString *ipString =
                    [NSString stringWithUTF8String:ipBuffer];

                NSString *interfaceName =
                    [NSString stringWithUTF8String:interfaceBuffer];

                if (ipString.length &&
                    interfaceName.length &&
                    !AZRAIsMulticastMAC(mac) &&
                    ![ipString isEqualToString:@"172.20.10.1"]) {

                    [result addObject:@{
                        AZRAHotspotClientMACKey: mac,
                        AZRAHotspotClientIPKey: ipString,
                        AZRAHotspotClientInterfaceKey: interfaceName,
                        AZRAHotspotClientARPExpireKey:
                            @(header->metrics.expire)
                    }];
                }
            }
        }

        next += header->msglen;
    }

    free(buffer);

    return result;
}

#pragma mark - Client filtering

NSArray<NSDictionary *> *AZRACopyHotspotClients(void) {
    NSArray *interfaces = AZRACopyHotspotInterfaces();

    NSMutableSet *hotspotInterfaces = [NSMutableSet set];

    for (NSDictionary *interface in interfaces) {
        if (![interface[@"up"] boolValue]) continue;

        NSString *name = interface[@"name"];

        if (AZRAIsHotspotInterfaceName(name)) {
            [hotspotInterfaces addObject:name];
        }
    }

    if (hotspotInterfaces.count == 0) return @[];

    NSDictionary *leases = AZRACopyDHCPNames();
    NSArray *arpEntries = AZRACopyARPEntries();

    NSMutableArray *result = [NSMutableArray array];

    for (NSDictionary *entry in arpEntries) {
        NSString *interfaceName =
            entry[AZRAHotspotClientInterfaceKey];

        NSString *ip = entry[AZRAHotspotClientIPKey];
        NSString *mac = entry[AZRAHotspotClientMACKey];

        BOOL onHotspotInterface =
            [hotspotInterfaces containsObject:interfaceName];

        BOOL onHotspotSubnet =
            [ip hasPrefix:@"172.20.10."];

        if (!onHotspotInterface && !onHotspotSubnet) continue;

        NSDictionary *lease = leases[mac];

        NSMutableDictionary *client = [entry mutableCopy];

        NSString *name = lease[@"name"];
        if (name.length) {
            client[AZRAHotspotClientNameKey] = name;
        }

        NSDate *leaseEnd = lease[@"leaseEnd"];
        if (leaseEnd) {
            client[AZRAHotspotClientLeaseEndKey] = leaseEnd;
        }

        [result addObject:[client copy]];
    }

    return result;
}
