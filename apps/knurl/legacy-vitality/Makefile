BINARY_NAME = vitality
BUILD_DIR = .build/release
INSTALL_DIR = /usr/local/bin
ENTITLEMENTS = Resources/Vitality.entitlements

# Auto-detect signing identity (first Apple Development cert found)
SIGNING_IDENTITY := $(shell security find-identity -v -p codesigning | grep "Apple Development" | head -1 | sed 's/.*"\(.*\)".*/\1/')

.PHONY: build sign install clean status

build:
	swift build -c release

sign: build
	@if [ -z "$(SIGNING_IDENTITY)" ]; then \
		echo "Error: No Apple Development signing identity found."; \
		echo "Open Xcode → Settings → Accounts → Manage Certificates to create one."; \
		exit 1; \
	fi
	@echo "Signing with: $(SIGNING_IDENTITY)"
	codesign --force --sign "$(SIGNING_IDENTITY)" \
		--entitlements $(ENTITLEMENTS) \
		--options runtime \
		$(BUILD_DIR)/$(BINARY_NAME)
	@echo "Signed successfully."

install: sign
	cp $(BUILD_DIR)/$(BINARY_NAME) $(INSTALL_DIR)/$(BINARY_NAME)
	@echo "Installed to $(INSTALL_DIR)/$(BINARY_NAME)"
	@echo "Run 'vitality authorize' to grant HealthKit access (one-time)."

clean:
	swift package clean
	rm -rf .build

status:
	@echo "Binary: $(BUILD_DIR)/$(BINARY_NAME)"
	@echo "Signing identity: $(SIGNING_IDENTITY)"
	@codesign -dvvv $(BUILD_DIR)/$(BINARY_NAME) 2>/dev/null || echo "Not yet built/signed."
