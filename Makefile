# Command Line Tools ship Swift Testing outside the default search path.
FW := $(shell xcode-select -p)/Library/Developer/Frameworks
TESTFLAGS := -Xswiftc -F -Xswiftc $(FW) -Xlinker -F -Xlinker $(FW) -Xlinker -rpath -Xlinker $(FW) \
	-Xlinker -rpath -Xlinker $(FW)/../usr/lib

.PHONY: build run test check
build:
	swift build -c release
run:
	swift run -c release raymarch
test:
	swift test $(TESTFLAGS)
check:
	swift run raymarch --check
