# SPDX-License-Identifier: MIT

CONFIG :=
SIGN := auto
ARCH := native
DEST :=
FILTER :=
VERBOSE :=
VERSION :=
export CONFIG SIGN ARCH DEST FILTER VERBOSE VERSION

SHELL := /bin/bash
QUIET := $(if $(VERBOSE),,@)
WORK := --scratch-path .build/work

.PHONY: help build app run test test-threads images icon docs install uninstall release release-pre clean check
.NOTPARALLEL:

help:
	@echo "make build         Build without making the app"
	@echo "make app           Build dist/Tabtop.app and sign it"
	@echo "make run           Build dist/Tabtop.app, quit the Tabtop that is running and open the new one"
	@echo "make install       Build it and copy it to DEST"
	@echo "make uninstall     Remove the copy in DEST and keep saved tabs and settings"
	@echo "make test          Run every test, or those that match FILTER"
	@echo "make test-threads  Look for threads that get in each other's way"
	@echo "make images        Draw Tabtop with made-up windows and check the pictures"
	@echo "make icon          Draw the app icon again from Sources/TabtopUI/TabtopIcon.swift"
	@echo "make docs          Write the command list in docs/commands.md again"
	@echo "make check         Run what GitHub runs on every push"
	@echo "make release       Tag main as VERSION, which releases it to everyone"
	@echo "make release-pre   Tag main as VERSION, which releases it to those who include pre-releases"
	@echo "make clean         Delete the build files and dist/Tabtop.app"
	@echo
	@echo "Options, such as make app SIGN=adhoc"
	@echo "  CONFIG   debug or release. Default: debug for build, release for the app"
	@echo "  SIGN     auto, adhoc or the name of a certificate. Default: auto"
	@echo "  ARCH     native, arm64, x86_64 or universal. Default: native"
	@echo "  DEST     Folder for install and uninstall. Default: /Applications, or ~/Applications if you cannot write there"
	@echo "  FILTER   Tests to run, such as FILTER=ParityTests. Default: all"
	@echo "  VERBOSE  1 shows every step. Default: off"
	@echo "  VERSION  The tag to release, such as v0.4.0, or v0.4.0-beta.1 for a pre-release"

build:
	$(QUIET)scripts/swift-build.sh "$${CONFIG:-debug}" $(WORK)

app:
	$(QUIET)scripts/build-app.sh

run:
	$(QUIET)scripts/build-app.sh --quit-running
	$(QUIET)open dist/Tabtop.app

install:
	$(QUIET)scripts/install.sh check
	$(QUIET)scripts/build-app.sh
	$(QUIET)scripts/install.sh install dist/Tabtop.app

uninstall:
	$(QUIET)scripts/install.sh uninstall

release release-pre:
	$(QUIET)scripts/release.sh $@

test:
	$(QUIET)swift test $(WORK) $${FILTER:+--filter "$$FILTER"}

test-threads:
	$(QUIET)scripts/test-threads.sh

images:
	$(QUIET)swift test $(WORK) --filter TabtopUITests
	$(QUIET)for look in light dark; do cp ".build/strip-previews/page-desktop-$$look.png" "docs/images/desktop-$$look.png"; done
	@echo "Pictures: .build/strip-previews. The two on the web page are now in docs/images."

icon:
	$(QUIET)swift test $(WORK) --filter TabtopIconTests/testWritesEveryPicture
	$(QUIET)iconutil --convert icns --output assets/Tabtop.icns .build/strip-previews/Tabtop.iconset
	$(QUIET)cp .build/strip-previews/icon.png docs/images/icon.png

docs:
	$(QUIET)swift build $(WORK) --product tabtop
	$(QUIET)scripts/write-command-list.sh

check:
	$(QUIET)swift --version
	$(QUIET)swift build $(WORK) --build-tests
	$(QUIET)swift test $(WORK) --skip-build --skip testRedrawIsFast

clean:
	$(QUIET)scripts/stop-if-running.sh dist/Tabtop.app
	$(QUIET)rm -rf .build dist/Tabtop.app
	$(QUIET)if [ -d dist ]; then rmdir dist 2>/dev/null || echo "Kept other files in dist."; fi
