# The portable launcher is a standalone Blood workspace. It needs no submodules.
BLOOD ?= blood
OUT ?= .build/raymarch
ARGS ?=

.PHONY: build setup run test test-window check snapshot
build:
	@mkdir -p "$(dir $(OUT))"
	$(BLOOD) build -o "$(OUT)"

setup:
	$(BLOOD) pkg fetch

run:
	$(BLOOD) run -- $(ARGS)

test:
	$(BLOOD) test

test-window:
	RAYMARCH_TEST_UI=1 BLOOD_NO_VERDICT_CACHE=1 $(BLOOD) test -k "native hidden panel"

check: build
	$(BLOOD) check
	$(BLOOD) lint
	"$(OUT)" --check

snapshot: build
	"$(OUT)" --snapshot .build/raymarch.png $(ARGS)
