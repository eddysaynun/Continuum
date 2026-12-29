.PHONY: build test probe install update uninstall clean dmg release-dmg test-updates

build:
	./scripts/build-app.sh

dmg: test
	./scripts/build-dmg.sh

test-updates: dmg
	python3 -B scripts/test-updates.py

release-dmg: test
	./scripts/build-dmg.sh --notarize

test:
	swift run ContinuumSelfTest

probe:
	swift run ContinuumHelper --probe-sensors >/dev/null
	swift run ContinuumHelper --probe-power
	swift run ContinuumHelper --probe-sleep
	swift run ContinuumHelper --probe-fans

install: build
	sudo ./scripts/install-root.sh
	./scripts/cleanup-build-app.sh
	open /Applications/Continuum.app

update:
	./scripts/update.sh

uninstall:
	./scripts/uninstall-user.sh
	sudo ./scripts/uninstall-root.sh

clean:
	swift package clean
	rm -rf build
