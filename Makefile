export ARCHS = arm64 arm64e
export TARGET = iphone:clang:16.5:15.0
export THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AntiBlackout

AntiBlackout_FILES = Tweak.xm
AntiBlackout_CFLAGS = -fobjc-arc -Wno-everything
AntiBlackout_FRAMEWORKS = UIKit Foundation
AntiBlackout_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
