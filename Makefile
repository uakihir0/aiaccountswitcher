APP_NAME := Codex Provider Switcher
DERIVED := build/DerivedData
APP := $(DERIVED)/Build/Products/Release/$(APP_NAME).app
VERSION := $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' CodexProviderSwitcher/Resources/Info.plist 2>/dev/null || echo 0.1.0)

.PHONY: project build debug run test cli dmg clean

project:
	xcodegen generate

build: project
	xcodebuild -project CodexProviderSwitcher.xcodeproj -scheme CodexProviderSwitcher \
	  -configuration Release -derivedDataPath $(DERIVED) build

debug: project
	xcodebuild -project CodexProviderSwitcher.xcodeproj -scheme CodexProviderSwitcher \
	  -configuration Debug -derivedDataPath $(DERIVED) build

run: debug
	open "$(DERIVED)/Build/Products/Debug/$(APP_NAME).app"

test:
	swift test

cli:
	swift build -c release --product cps
	@echo "→ .build/release/cps"

dmg: build
	scripts/make-dmg.sh "$(APP)" "build/CodexProviderSwitcher-$(VERSION).dmg"

clean:
	rm -rf build .build CodexProviderSwitcher.xcodeproj
