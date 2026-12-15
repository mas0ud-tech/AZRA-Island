
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString * const AZRAHotspotClientMACKey;
FOUNDATION_EXPORT NSString * const AZRAHotspotClientIPKey;
FOUNDATION_EXPORT NSString * const AZRAHotspotClientInterfaceKey;
FOUNDATION_EXPORT NSString * const AZRAHotspotClientLastSeenKey;

/// Reads the current network interfaces and ARP table.
/// This function does not require root privileges.
NSArray<NSDictionary *> *AZRACopyHotspotClients(void);

/// Returns YES when the Personal Hotspot network appears active.
/// This does not mean that a client is connected.
BOOL AZRAHotspotIsActive(void);

/// Reads the daemon's last-seen timestamps.
/// An empty dictionary means unavailable/unknown, not disconnected.
NSDictionary<NSString *, NSDate *> *AZRACopyHotspotLastSeen(void);

/// Returns YES only when the daemon status file indicates
/// that packet monitoring is currently active.
BOOL AZRAHotspotMonitorIsAvailable(void);

NS_ASSUME_NONNULL_END
