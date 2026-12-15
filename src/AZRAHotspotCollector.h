
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString * const AZRAHotspotClientMACKey;
FOUNDATION_EXPORT NSString * const AZRAHotspotClientIPKey;
FOUNDATION_EXPORT NSString * const AZRAHotspotClientNameKey;
FOUNDATION_EXPORT NSString * const AZRAHotspotClientInterfaceKey;
FOUNDATION_EXPORT NSString * const AZRAHotspotClientARPExpireKey;
FOUNDATION_EXPORT NSString * const AZRAHotspotClientLeaseEndKey;

FOUNDATION_EXPORT NSArray<NSDictionary *> *AZRACopyHotspotInterfaces(void);

FOUNDATION_EXPORT BOOL AZRAHotspotIsActive(void);

FOUNDATION_EXPORT NSArray<NSDictionary *> *AZRACopyHotspotClients(void);

NS_ASSUME_NONNULL_END
