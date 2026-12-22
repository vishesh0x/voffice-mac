# Voffice for Mac. Needs macOS with Xcode, rustup and XcodeGen (brew install xcodegen).
.PHONY: all core core-debug project test build open clean

all: core project build

core:            ## voffice-core for Apple silicon and Intel (release) + Swift bindings
	scripts/build-core.sh

core-debug:      ## faster core build for development
	CORE_PROFILE=debug scripts/build-core.sh

project:         ## Voffice.xcodeproj from project.yml
	xcodegen generate

test:            ## the VofficeKit tests (core glue, readers, writers, renderers)
	swift test --package-path Packages/VofficeKit

build: project   ## the app, unsigned
	xcodebuild -project Voffice.xcodeproj -scheme Voffice -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build

open: project
	open Voffice.xcodeproj

clean:
	rm -rf Voffice.xcodeproj Packages/VofficeKit/Generated Packages/VofficeKit/.build build DerivedData
