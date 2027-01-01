NAME := Odysseus
SCHEME := Feather
PLATFORMS := iphoneos maccatalyst

TMP := $(TMPDIR)/$(NAME)
CERT_JSON_URL := https://backloop.dev/pack.json

.PHONY: all clean deps $(PLATFORMS)

all: $(PLATFORMS)

clean:
	rm -rf $(TMP)
	rm -rf packages
	rm -rf Payload

deps:
	rm -rf deps || true
	mkdir -p deps

	# Only for Fully Local installs. Without it the app uses Semi Local.
	@if curl -fsSL -m 30 "$(CERT_JSON_URL)" -o cert.json; then \
		jq -r '.cert' cert.json > deps/server.crt; \
		jq -r '.key1, .key2' cert.json > deps/server.pem; \
		jq -r '.info.domains.commonName' cert.json > deps/commonName.txt; \
	else \
		echo "No local server certificate, continuing without it"; \
	fi


$(PLATFORMS): deps
	rm -rf _build

	@if [ "$@" = "iphoneos" ]; then \
		DEST="generic/platform=iOS"; \
	else \
		DEST="generic/platform=macOS,variant=Mac Catalyst"; \
	fi; \
	xcodebuild \
		-project Feather.xcodeproj \
		-scheme $(SCHEME) \
		-configuration Release \
		-destination "$$DEST" \
		-derivedDataPath $(TMP)/$@ \
		-skipPackagePluginValidation \
		CODE_SIGNING_ALLOWED=NO \
		ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES=NO

	mkdir -p _build/Payload
	cp -R _build/Applications/*.app _build/Payload/$(NAME).app
	chmod -R 0755 _build/Payload/$(NAME).app
	codesign --force --sign - --timestamp=none _build/Payload/$(NAME).app
	cp deps/* _build/Payload/$(NAME).app/ 2>/dev/null || true

	mkdir -p packages

	@if [ "$@" = "iphoneos" ]; then \
		ditto -c -k --sequesterRsrc --keepParent _build/Payload "packages/$(NAME).ipa"; \
	else \
		ditto -c -k --sequesterRsrc --keepParent _build/Payload/$(NAME).app "packages/$(NAME)_Catalyst.zip"; \
	fi
