TARGET := iphone:clang:16.5:9.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = SoniqBgKeepAlive
SoniqBgKeepAlive_FILES = Tweak.x
SoniqBgKeepAlive_CFLAGS = -fobjc-arc -Wno-deprecated-declarations

include $(THEOS_MAKE_PATH)/tweak.mk
