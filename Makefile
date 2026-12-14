
ARCHS = arm64
TARGET = iphone:clang:latest:15.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AZRAIsland

AZRAIsland_FILES = Tweak.xm
AZRAIsland_CFLAGS = -fobjc-arc
AZRAIsland_FRAMEWORKS = UIKit MediaPlayer

include $(THEOS_MAKE_PATH)/tweak.mk

THEOS_PACKAGE_SCHEME = rootless
