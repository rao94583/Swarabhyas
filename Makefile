# Command-line front end to the Xcode toolchain, so day-to-day work needs no
# Xcode GUI. `make help` lists the targets.

PROJECT     := Swarabhyas.xcodeproj
SCHEME      := Swarabhyas
BUNDLE_ID   := io.github.rao94583.Swarabhyas
SIMULATOR   ?= iPhone 17
# Identifier (UDID) of your iPhone, as shown by `make devices`. Building for
# the specific device also registers it with your developer team.
DEVICE      ?=
CONFIG      ?= Release
BUILD_DIR   := build
XCODEBUILD  := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -derivedDataPath $(BUILD_DIR) -quiet

.PHONY: help test test-sim build sim device devices midi-monitor demo clean

help:
	@echo "make test                 core unit tests on the Mac (fast)"
	@echo "make test-sim             core unit tests on the iOS simulator"
	@echo "make build                build the app for the simulator"
	@echo "make sim                  build, install and launch in the simulator ($(SIMULATOR))"
	@echo "make devices              list connected iPhones"
	@echo "make device DEVICE=udid   build ($(CONFIG)), install and launch on an iPhone"
	@echo "make midi-monitor        print incoming MIDI on the Mac (ARGS=--all for everything)"
	@echo "make demo                record the demo video in the simulator (build/demo)"
	@echo "make clean"

test:
	cd SwarabhyasCore && swift test

test-sim:
	cd SwarabhyasCore && xcodebuild -scheme SwarabhyasCore -derivedDataPath ../$(BUILD_DIR)/core \
		-destination 'platform=iOS Simulator,name=$(SIMULATOR)' -quiet test

build:
	$(XCODEBUILD) -configuration Debug -destination 'platform=iOS Simulator,name=$(SIMULATOR)' build

sim: build
	xcrun simctl bootstatus '$(SIMULATOR)' -b
	# Xcode 27 replaced Simulator.app with Device Hub, which shows simulator screens.
	open "$$(xcode-select -p)/../Applications/DeviceHub.app"
	xcrun simctl install '$(SIMULATOR)' $(BUILD_DIR)/Build/Products/Debug-iphonesimulator/Swarabhyas.app
	xcrun simctl launch '$(SIMULATOR)' $(BUNDLE_ID)

devices:
	xcrun devicectl list devices

device:
	@test -n "$(DEVICE)" || { echo "Set DEVICE=<UDID> (see make devices)"; exit 1; }
	@xcrun devicectl list devices 2>/dev/null | grep '$(DEVICE)' | grep -qv unavailable || { \
		echo "The iPhone isn't reachable. Unlock it and plug it in, or wake it on the same Wi-Fi as this Mac."; \
		echo "Device Hub (or make devices) shows when it's connected."; exit 1; }
	$(XCODEBUILD) -configuration $(CONFIG) -destination 'platform=iOS,id=$(DEVICE)' -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
	xcrun devicectl device install app --device '$(DEVICE)' $(BUILD_DIR)/Build/Products/$(CONFIG)-iphoneos/Swarabhyas.app
	xcrun devicectl device process launch --device '$(DEVICE)' $(BUNDLE_ID)

midi-monitor:
	@mkdir -p $(BUILD_DIR)
	swiftc -O Tools/midi-monitor.swift -o $(BUILD_DIR)/midi-monitor
	$(BUILD_DIR)/midi-monitor $(ARGS)

demo:
	python3 Tools/demo/make_demo.py

clean:
	rm -rf $(BUILD_DIR) SwarabhyasCore/.build
