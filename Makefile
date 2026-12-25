# Command Line Tools ship Swift Testing, and its macros, outside the default search paths.
FW := $(shell xcode-select -p)/Library/Developer/Frameworks
TESTFLAGS := -Xswiftc -F -Xswiftc $(FW) -Xlinker -F -Xlinker $(FW) -Xlinker -rpath -Xlinker $(FW) \
	-Xlinker -rpath -Xlinker $(FW)/../usr/lib \
	-Xswiftc -plugin-path -Xswiftc $(shell xcode-select -p)/usr/lib/swift/host/plugins/testing

SUBMODULES := Vendor/Lua
ifneq ($(wildcard extensions/transcribe/.git),)
SUBMODULES += extensions/transcribe
endif
ifneq ($(wildcard extensions/cursor-fx/.git),)
SUBMODULES += extensions/cursor-fx
endif

.PHONY: build setup run test test-lua bench check app install watch uninstall release
build:
	swift build -c release
setup:      # check out the pinned Lua source
	git submodule update --init -- $(SUBMODULES)
run: .build/lua
	swift run -c release raymarch
test: test-lua
	swift test $(TESTFLAGS)
# Run plugin tests on the same Lua version shipped in the app.
.build/lua: $(wildcard Vendor/Lua/*.c Vendor/Lua/*.h)
	mkdir -p .build
	xcrun clang -O2 -mmacosx-version-min=13.0 -DLUA_USE_POSIX Vendor/Lua/onelua.c -o $@
test-lua: .build/lua
	@set -e; for suite in Tests/Lua/*.lua; do echo "$$suite"; .build/lua -E "$$suite"; done
bench:      # time searching, typing, moving the selection and opening, on your own apps
	swift run -c release raymarch --bench
check: .build/lua
	swift run raymarch --check
app:        # build .build/Raymarch.app
	scripts/bundle.sh
install:    # build, replace ~/Applications/Raymarch.app and restart it
	scripts/install.sh
release:    # publish a GitHub release and update the Homebrew tap (sylvanfranklin/raymarch)
	scripts/release.sh
watch:      # reinstall on every source change
	scripts/watch.sh
uninstall:
	-pkill -f "$(HOME)/Applications/Raymarch.app/Contents/MacOS/raymarch"
	rm -rf "$(HOME)/Applications/Raymarch.app"
