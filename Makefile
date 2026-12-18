THEOS_PACKAGE_SCHEME ?= rootless
TARGET := iphone:clang:16.5:16.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

SWIFTC := $(THEOS)/toolchain/linux/iphone/bin/swiftc
LIPO := $(THEOS)/toolchain/linux/iphone/bin/lipo
SWIFT_RES := $(THEOS)/toolchain/linux/iphone/lib/swift
SDK_PATH := $(THEOS)/sdks/iPhoneOS16.5.sdk
BRIDGE_SWIFT_OBJ := .theos/SMWidgetBridge.swift.o

APPLICATION_NAME = SoniqMusic

SoniqMusic_FILES = Sources/main.m Sources/AppDelegate.m Sources/SMTrack.m Sources/SMTrackActions.m Sources/SMAudioEngine.m Sources/SMColorExtractor.m Sources/SMVisualizerView.m Sources/SMLibraryViewController.m Sources/SMNowPlayingViewController.m Sources/SMEqualizerViewController.m Sources/SMMiniPlayerBar.m Sources/SMVideoImportViewController.m Sources/SMAudioShim.m
SoniqMusic_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore AVFoundation AudioToolbox CoreMedia MediaPlayer Accelerate UniformTypeIdentifiers PhotosUI WidgetKit
SoniqMusic_CFLAGS = -fobjc-arc -IVendor -Wno-deprecated-declarations -Wno-unused-function -Wno-unused-variable
SoniqMusic_LDFLAGS = $(BRIDGE_SWIFT_OBJ) -rpath /usr/lib/swift -L$(SWIFT_RES)/iphoneos -L$(SDK_PATH)/usr/lib/swift
SoniqMusic_CODESIGN_FLAGS = -Sentitlements.plist

SUBPROJECTS += Widget

before-all:: $(BRIDGE_SWIFT_OBJ)

$(BRIDGE_SWIFT_OBJ): Sources/SMWidgetBridge.swift
	@mkdir -p $(dir $@)
	$(SWIFTC) -module-name SoniqMusic -target arm64-apple-ios16.0 -sdk $(SDK_PATH) -resource-dir $(SWIFT_RES) -parse-as-library -O -c $< -o .theos/SMWidgetBridge.arm64.o
	$(SWIFTC) -module-name SoniqMusic -target arm64e-apple-ios16.0 -sdk $(SDK_PATH) -resource-dir $(SWIFT_RES) -parse-as-library -O -c $< -o .theos/SMWidgetBridge.arm64e.o
	$(LIPO) -create .theos/SMWidgetBridge.arm64.o .theos/SMWidgetBridge.arm64e.o -output $@

clean::
	rm -f $(BRIDGE_SWIFT_OBJ) .theos/SMWidgetBridge.arm64.o .theos/SMWidgetBridge.arm64e.o

include $(THEOS_MAKE_PATH)/application.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
