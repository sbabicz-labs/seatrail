.PHONY: app test policy release

app:
	scripts/build.sh

test:
	xcrun swift test -Xswiftc -warnings-as-errors

policy:
	scripts/policy.sh

release:
	scripts/release.sh
