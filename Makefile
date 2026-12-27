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

ifneq ($(wildcard extensions/hemogram/.git),)
SUBMODULES += extensions/hemogram
endif

# Embed Blood on Apple silicon. USE_BLOOD=0 keeps a pure Swift search build.
USE_BLOOD ?= $(if $(filter arm64,$(shell uname -m)),1,0)
BLOOD_OUT := $(CURDIR)/.build/blood

.PHONY: build setup run test test-lua blood test-blood bench bench-search check app install watch uninstall release
build:
	swift build -c release $(SEARCH_FLAGS)
setup:      # check out the pinned Lua source
	git submodule update --init -- $(SUBMODULES)
run: .build/lua
	swift run -c release $(SEARCH_FLAGS) raymarch
test: test-lua
	swift test $(TESTFLAGS) $(SEARCH_FLAGS)

ifeq ($(USE_BLOOD),1)
SEARCH_FLAGS := -Xswiftc -DRAYMARCH_BLOOD -Xswiftc "-I$(BLOOD_OUT)" -Xlinker "$(BLOOD_OUT)/libRayBlood.a"
build run bench bench-search check: blood
test: test-blood

# Hemogram links its own Blood core. Without the checkout Raymarch builds with no hemogram command.
ifneq ($(wildcard extensions/hemogram/.git),)
export RAYMARCH_HEMOGRAM := 1
SEARCH_FLAGS += -Xswiftc "-I$(BLOOD_OUT)/HemogramCore" -Xlinker "$(BLOOD_OUT)/libHemogram.a"
blood: hemogram
test-blood: test-hemogram
endif
endif

.PHONY: hemogram test-hemogram
hemogram:
	$(MAKE) -C extensions/hemogram core OUT="$(BLOOD_OUT)"
test-hemogram: hemogram
	$(MAKE) -C extensions/hemogram test OUT="$(BLOOD_OUT)"

# Import the compiler's own C declarations. All generated files, including the store,
# stay in this worktree's build directory.
.build/blood/module.modulemap: Makefile
	@mkdir -p "$(@D)"
	@echo 'module RayBlood { header "RayBlood.h" export * }' > "$@"
blood: .build/blood/module.modulemap
	@command -v blood >/dev/null || { echo "Install Blood 0.0.22 or use make USE_BLOOD=0" >&2; exit 1; }
	cd Sources/RayBlood && MACOSX_DEPLOYMENT_TARGET=13.0 blood --db "$(BLOOD_OUT)/store" build raysearch \
		--target macos-arm64 --emit staticlib --rt-prefix raymarch \
		--emit-header "$(BLOOD_OUT)/RayBlood.h" -o "$(BLOOD_OUT)/libRayBlood.a"
test-blood: blood
	cd Sources/RayBlood && blood --db "$(BLOOD_OUT)/store" test --release

# Run plugin tests on the same Lua version shipped in the app.
.build/lua: $(wildcard Vendor/Lua/*.c Vendor/Lua/*.h)
	mkdir -p .build
	xcrun clang -O2 -mmacosx-version-min=13.0 -DLUA_USE_POSIX Vendor/Lua/onelua.c -o $@
test-lua: .build/lua
	@set -e; for suite in Tests/Lua/*.lua; do echo "$$suite"; .build/lua -E "$$suite"; done
bench:      # time searching, typing, moving the selection and opening, on your own apps
	swift run -c release $(SEARCH_FLAGS) raymarch --bench
bench-search: # compare the embedded and Swift matchers without starting the launcher
	swift run -c release $(SEARCH_FLAGS) raymarch --bench-search
check: .build/lua
	swift run $(SEARCH_FLAGS) raymarch --check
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
