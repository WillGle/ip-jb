SHELL := /usr/bin/env bash

.PHONY: help setup fetch udev check dfu downgrade verify test clean

help:
	@echo "iPhone 4 iOS 7.1.2 -> 5.1.1 runbook"
	@echo ""
	@echo "  make setup      Prepare NixOS host tools and bundled-library symlinks"
	@echo "  make fetch      Download and verify both IPSWs"
	@echo "  make udev       Install the temporary 05ac udev rule (sudo)"
	@echo "  make check      Detect the connected device"
	@echo "  make dfu        Force true DFU via the DFU IPSW (ERASES DATA)"
	@echo "  make downgrade  Build the jailbroken 5.1.1 IPSW and restore"
	@echo "  make verify     Verify the post-restore state"
	@echo "  make test       Run syntax and consistency checks"
	@echo "  make clean      Remove local logs and runtime markers"

setup:
	./scripts/setup-host.sh

fetch:
	./scripts/fetch-ipsws.sh

udev:
	sudo ./scripts/setup-udev.sh

check:
	./scripts/check-device.sh

dfu:
	./scripts/drive-dfu-ipsw.sh --yes

downgrade:
	./scripts/drive-powdersn0w.sh --yes

verify:
	./scripts/verify-post.sh

test:
	./scripts/test.sh

clean:
	rm -rf logs
	rm -f tmp*.log
