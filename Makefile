export ARCHS = arm64 arm64e
export TARGET = iphone:clang:16.5:15.0
export THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AntiBlackout

AntiBlackout_FILES = Tweak.xm
AntiBlackout_CFLAGS = -fobjc-arc -Wno-everything
AntiBlackout_FRAMEWORKS = UIKit Foundation
AntiBlackout_LIBRARIES = substrate

# Linux 主机（GitHub Actions ubuntu runner）需要额外适配
ifeq ($(shell uname -s),Linux)
AntiBlackout_CFLAGS += -fno-modules -nostdinc++
AntiBlackout_LDFLAGS += -fuse-ld=lld
endif

include $(THEOS_MAKE_PATH)/tweak.mk
