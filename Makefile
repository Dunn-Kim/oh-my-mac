APP := Oh My Mac.app
BIN := $(APP)/Contents/MacOS/OhMyMac
SOURCES := $(shell find Sources -name '*.swift')

# A plain app bundle built with swiftc: no Xcode project. Signed ad hoc so macOS runs it on this Mac.
app: $(SOURCES) Info.plist
	mkdir -p "$(APP)/Contents/MacOS"
	cp Info.plist "$(APP)/Contents/Info.plist"
	xcrun swiftc -O -parse-as-library $(SOURCES) -o "$(BIN)"
	codesign --force --sign - "$(APP)"

test: app
	"$(BIN)" --selftest

run: app
	open "$(APP)"

install: app
	mkdir -p "$(HOME)/Applications"
	rm -rf "$(HOME)/Applications/$(APP)"
	cp -R "$(APP)" "$(HOME)/Applications/"

.PHONY: app test run install
