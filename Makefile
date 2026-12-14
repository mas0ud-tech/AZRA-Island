
ARCHS = arm64
TARGET = iphone:clang:latest:15.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AZRAIsland

AZRAIsland_FILES = Tweak.xm
AZRAIsland_CFLAGS = -fobjc-arc
AZRAIsland_FRAMEWORKS = UIKit MediaPlayer

include $(THEOS_MAKE_PATH)/tweak.mk

BUNDLE_NAME = AZRAIslandPrefs

AZRAIslandPrefs_FILES = AZRAIslandPrefsController.m
AZRAIslandPrefs_FRAMEWORKS = UIKit
AZRAIslandPrefs_PRIVATE_FRAMEWORKS = Preferences
AZRAIslandPrefs_INSTALL_PATH = /Library/PreferenceBundles
AZRAIslandPrefs_RESOURCE_FILES = AZRAIslandPrefs/Root.plist
AZRAIslandPrefs_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk

THEOS_PACKAGE_SCHEME = rootless
