TARGET := iphone:clang:16.5:14.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

SWIFTC := $(THEOS)/toolchain/linux/iphone/bin/swiftc
LIPO := $(THEOS)/toolchain/linux/iphone/bin/lipo
SWIFT_RES := $(THEOS)/toolchain/linux/iphone/lib/swift
SDK_PATH := $(THEOS)/sdks/iPhoneOS16.5.sdk
WIDGET_SWIFT_OBJ := .theos/SoniqMusicWidget.swift.o

APPEX_NAME = SoniqMusicWidget
SoniqMusicWidget_BUNDLE_NAME = SoniqMusicWidget
SoniqMusicWidget_INSTALL_PATH = /Applications/SoniqMusic.app/PlugIns
SoniqMusicWidget_FILES = stub.c
SoniqMusicWidget_FRAMEWORKS = WidgetKit SwiftUI UIKit Foundation
SoniqMusicWidget_LDFLAGS = $(WIDGET_SWIFT_OBJ) -e _main -rpath /usr/lib/swift -L$(SWIFT_RES)/iphoneos -L$(SDK_PATH)/usr/lib/swift
SoniqMusicWidget_CODESIGN_FLAGS = -Sentitlements.plist

before-all:: $(WIDGET_SWIFT_OBJ)

$(WIDGET_SWIFT_OBJ): SoniqMusicWidget.swift
	@mkdir -p $(dir $@)
	$(SWIFTC) -module-name SoniqMusicWidget -target arm64-apple-ios14.0 -sdk $(SDK_PATH) -resource-dir $(SWIFT_RES) -application-extension -parse-as-library -O -c $< -o .theos/SoniqMusicWidget.arm64.o
	$(SWIFTC) -module-name SoniqMusicWidget -target arm64e-apple-ios14.0 -sdk $(SDK_PATH) -resource-dir $(SWIFT_RES) -application-extension -parse-as-library -O -c $< -o .theos/SoniqMusicWidget.arm64e.o
	$(LIPO) -create .theos/SoniqMusicWidget.arm64.o .theos/SoniqMusicWidget.arm64e.o -output $@

clean::
	rm -f $(WIDGET_SWIFT_OBJ) .theos/SoniqMusicWidget.arm64.o .theos/SoniqMusicWidget.arm64e.o

include $(THEOS_MAKE_PATH)/appex.mk
