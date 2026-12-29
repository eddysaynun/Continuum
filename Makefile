.PHONY: build test ui-previews probe install update uninstall clean dmg github-dmg release-dmg test-updates

build:
	./scripts/build-app.sh

dmg: test
	./scripts/build-dmg.sh

test-updates: dmg
	python3 -B scripts/test-updates.py

github-dmg:
	./scripts/build-dmg.sh --github
	python3 -B scripts/test-updates.py --github

release-dmg: test
	./scripts/build-dmg.sh --notarize

test:
	swift build --product ContinuumSelfTest
	codesign --force --sign - .build/debug/ContinuumSelfTest
	.build/debug/ContinuumSelfTest
	./scripts/test-integration.sh

ui-previews:
	swift build --product ContinuumSelfTest
	./scripts/test-integration.sh --render build/ui-review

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
