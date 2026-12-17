# mysupermarket_ios/Makefile
TARGET := iphone:clang:latest:14.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = mysupermarket_cheat
mysupermarket_cheat_FILES = src/entry.mm src/il2cpp_bridge.mm src/menu_ui.mm
mysupermarket_cheat_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics
mysupermarket_cheat_CFLAGS = -fobjc-arc -std=c++17 -O2 -Wall
mysupermarket_cheat_CCFLAGS = -fobjc-arc -std=c++17 -O2 -Wall

include $(THEOS_MAKE_PATH)/tweak.mk
