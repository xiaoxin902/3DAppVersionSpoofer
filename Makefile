export THEOS_PACKAGE_SCHEME = rootless
export TARGET = iphone:clang:latest:16.0
export ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard
FINALPACKAGE = 1

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = 3DAppVersionSpoofer
3DAppVersionSpoofer_FILES = Tweak.x AVSTweak.m Shared/AVSConfig.m
3DAppVersionSpoofer_CFLAGS = -fobjc-arc -fvisibility=hidden
3DAppVersionSpoofer_FRAMEWORKS = Foundation UIKit CoreFoundation
3DAppVersionSpoofer_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += 3dappversionspooferprefs
include $(THEOS_MAKE_PATH)/aggregate.mk
