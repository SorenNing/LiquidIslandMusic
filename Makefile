.PHONY: check
check:
	python3 tests/test_contracts.py

# Manual dual-architecture Xcode build only (never invoked by default):
# python3 tools/build-manual.py --scheme rootless --authorization I_HAVE_NEW_EXPLICIT_BUILD_PERMISSION
# python3 tools/build-manual.py --scheme roothide --authorization I_HAVE_NEW_EXPLICIT_BUILD_PERMISSION
