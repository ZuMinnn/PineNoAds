TARGET := iphone:clang:latest:15.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = PineNoAds

PineNoAds_FILES = Tweak.x
PineNoAds_CFLAGS = -fobjc-arc -Wno-unused-function
PineNoAds_FRAMEWORKS = Foundation UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
