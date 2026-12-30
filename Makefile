NAME := $(shell plutil -extract CFBundleExecutable raw Resources/Info.plist)
APP := build/$(NAME).app
BINARY := $(APP)/Contents/MacOS/$(NAME)
SOURCES := $(wildcard Sources/*.m)
MIN_MACOS := $(shell plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)
FLAGS := -fobjc-arc -Wall -Wextra -Werror -mmacosx-version-min=$(MIN_MACOS) -ISources
FRAMEWORKS := -framework Foundation -framework CoreGraphics -framework IOKit

.PHONY: all check test status
all: $(BINARY)

$(BINARY): $(SOURCES) Sources/Display.h Resources/Info.plist Resources/$(NAME).icns Makefile
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	xcrun clang $(FLAGS) -Os -Wl,-dead_strip,-x $(SOURCES) $(FRAMEWORKS) -o "$@"
	cp Resources/Info.plist $(APP)/Contents/
	cp Resources/$(NAME).icns $(APP)/Contents/Resources/
	codesign --force --sign - $(APP)

build/tests: Tests/*.m $(filter-out Sources/main.m,$(SOURCES)) Sources/Display.h Makefile
	mkdir -p build
	xcrun clang $(FLAGS) -g -O0 $(filter %.m,$^) $(FRAMEWORKS) -o "$@"

test: check
check: all build/tests
	codesign --verify --strict $(APP)
	plutil -lint $(APP)/Contents/Info.plist
	xcrun vtool -show-build $(BINARY) | grep -F 'minos $(MIN_MACOS)'
	./build/tests
	@$(BINARY) invalid 2>/dev/null; test $$? -eq 2

status: all
	@$(BINARY) status
