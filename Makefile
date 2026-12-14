
ARCHS = arm64
TARGET = iphone:clang:latest:15.0

THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

# =========================
# AZRA ISLAND TWEAK
# =========================

TWEAK_NAME = AZRAIsland

AZRAIsland_FILES = Tweak.xm
AZRAIsland_CFLAGS = -fobjc-arc
AZRAIsland_FRAMEWORKS = UIKit MediaPlayer

include $(THEOS_MAKE_PATH)/tweak.mk

# =========================
# AZRA ISLAND PREFERENCES
# =========================

BUNDLE_NAME = AZRAIslandPrefs

AZRAIslandPrefs_FILES = AZRAIslandPrefsController.m
AZRAIslandPrefs_FRAMEWORKS = UIKit
AZRAIslandPrefs_PRIVATE_FRAMEWORKS = Preferences
AZRAIslandPrefs_CFLAGS = -fobjc-arc

AZRAIslandPrefs_INSTALL_PATH = /Library/PreferenceBundles

AZRAIslandPrefs_RESOURCE_FILES = \
    AZRAIslandPrefs/Root.plist

AZRAIslandPrefs_INFO_PLIST = AZRAIslandPrefs/Info.plist

include $(THEOS_MAKE_PATH)/bundle.mk

# =========================
# PACKAGE SETTINGS
# =========================

include $(THEOS_MAKE_PATH)/aggregate.mk
