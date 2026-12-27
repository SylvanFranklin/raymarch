# The portable launcher is a standalone Blood workspace. It needs no submodules.
BLOOD ?= blood
OUT ?= .build/raymarch
ARGS ?=

.PHONY: build setup run test check snapshot
build:
	@mkdir -p "$(dir $(OUT))"
	$(BLOOD) build -o "$(OUT)"

setup:
	$(BLOOD) pkg fetch

run:
	$(BLOOD) run -- $(ARGS)

test:
	$(BLOOD) test

check: build
	$(BLOOD) check
	$(BLOOD) lint
	"$(OUT)" --check

snapshot: build
	"$(OUT)" --snapshot .build/raymarch.png $(ARGS)
