APP_NAME := Codex Provider Switcher
DERIVED := build/DerivedData
APP := $(DERIVED)/Build/Products/Release/$(APP_NAME).app
VERSION ?= $(shell sed -n 's/^ *MARKETING_VERSION: *"\(.*\)"/\1/p' project.yml)
BUILD_NUMBER ?= 1

.PHONY: project build debug run test cli zip dmg icon clean

project:
	xcodegen generate

build: project
	xcodebuild -project CodexProviderSwitcher.xcodeproj -scheme CodexProviderSwitcher \
	  -configuration Release -derivedDataPath $(DERIVED) \
	  -destination 'generic/platform=macOS' \
	  MARKETING_VERSION=$(VERSION) CURRENT_PROJECT_VERSION=$(BUILD_NUMBER) build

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

zip: build
	ditto -c -k --sequesterRsrc --keepParent "$(APP)" "build/CodexProviderSwitcher-$(VERSION).zip"
	@echo "→ build/CodexProviderSwitcher-$(VERSION).zip"

icon:
	swift scripts/generate-app-icon.swift

dmg: build
	scripts/make-dmg.sh "$(APP)" "build/CodexProviderSwitcher-$(VERSION).dmg"

clean:
	rm -rf build .build CodexProviderSwitcher.xcodeproj
