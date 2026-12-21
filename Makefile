THEOS_PACKAGE_SCHEME ?= rootless
TARGET := iphone:clang:16.5:9.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

SWIFTC := $(THEOS)/toolchain/linux/iphone/bin/swiftc
LIPO := $(THEOS)/toolchain/linux/iphone/bin/lipo
LDID := $(THEOS)/toolchain/linux/iphone/bin/ldid
SWIFT_RES := $(THEOS)/toolchain/linux/iphone/lib/swift
SDK_PATH := $(THEOS)/sdks/iPhoneOS16.5.sdk
BRIDGE_DYLIB := .theos/SMWidgetBridge.dylib

APPLICATION_NAME = SoniqMusic

SoniqMusic_FILES = Sources/main.m Sources/AppDelegate.m Sources/SMTrack.m Sources/SMTrackActions.m Sources/SMAudioEngine.m Sources/SMColorExtractor.m Sources/SMVisualizerView.m Sources/SMLibraryViewController.m Sources/SMNowPlayingViewController.m Sources/SMEqualizerViewController.m Sources/SMMiniPlayerBar.m Sources/SMVideoImportViewController.m Sources/SMAudioShim.m Sources/SMCoverFlowView.m Sources/SMMetallicVolumeSlider.m Sources/SMClassicLibraryViewController.m Sources/SMClassicNowPlayingViewController.m
SoniqMusic_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore AVFoundation AudioToolbox CoreMedia MediaPlayer Accelerate MobileCoreServices CoreMotion
SoniqMusic_WEAK_FRAMEWORKS = PhotosUI UniformTypeIdentifiers AVFAudio AVKit
SoniqMusic_CFLAGS = -fobjc-arc -IVendor -Wno-deprecated-declarations -Wno-unused-function -Wno-unused-variable
SoniqMusic_CODESIGN_FLAGS = -Sentitlements.plist

SUBPROJECTS += Widget BgKeepAlive

before-all:: $(BRIDGE_DYLIB)

$(BRIDGE_DYLIB): Sources/SMWidgetBridge.swift
	@mkdir -p $(dir $@)
	$(SWIFTC) -module-name SMWidgetBridge -target arm64-apple-ios14.0 -sdk $(SDK_PATH) -resource-dir $(SWIFT_RES) -parse-as-library -O -c $< -o .theos/SMWidgetBridge.arm64.o
	$(SWIFTC) -module-name SMWidgetBridge -target arm64e-apple-ios14.0 -sdk $(SDK_PATH) -resource-dir $(SWIFT_RES) -parse-as-library -O -c $< -o .theos/SMWidgetBridge.arm64e.o
	$(THEOS)/toolchain/linux/iphone/bin/clang -dynamiclib -target arm64-apple-ios14.0 -isysroot $(SDK_PATH) -fuse-ld=$(THEOS)/toolchain/linux/iphone/bin/ld -framework Foundation -framework WidgetKit -L$(SWIFT_RES)/iphoneos -L$(SDK_PATH)/usr/lib/swift -rpath /usr/lib/swift -install_name @rpath/SMWidgetBridge.dylib .theos/SMWidgetBridge.arm64.o -o .theos/SMWidgetBridge.arm64.dylib
	$(THEOS)/toolchain/linux/iphone/bin/clang -dynamiclib -target arm64e-apple-ios14.0 -isysroot $(SDK_PATH) -fuse-ld=$(THEOS)/toolchain/linux/iphone/bin/ld -framework Foundation -framework WidgetKit -L$(SWIFT_RES)/iphoneos -L$(SDK_PATH)/usr/lib/swift -rpath /usr/lib/swift -install_name @rpath/SMWidgetBridge.dylib .theos/SMWidgetBridge.arm64e.o -o .theos/SMWidgetBridge.arm64e.dylib
	$(LIPO) -create .theos/SMWidgetBridge.arm64.dylib .theos/SMWidgetBridge.arm64e.dylib -output $@
	$(LDID) -S $@

after-stage::
	cp $(BRIDGE_DYLIB) "$(THEOS_STAGING_DIR)/Applications/SoniqMusic.app/SMWidgetBridge.dylib"

clean::
	rm -f $(BRIDGE_DYLIB) .theos/SMWidgetBridge.arm64.o .theos/SMWidgetBridge.arm64e.o .theos/SMWidgetBridge.arm64.dylib .theos/SMWidgetBridge.arm64e.dylib

include $(THEOS_MAKE_PATH)/application.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
