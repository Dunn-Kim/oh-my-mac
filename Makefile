SOURCES := $(shell find Sources -name '*.swift')

siri: $(SOURCES)
	xcrun swiftc -O $(SOURCES) -o $@

test: siri
	./siri selftest

install: siri
	mkdir -p $(HOME)/.local/bin
	ln -sf $(CURDIR)/siri $(HOME)/.local/bin/siri

.PHONY: test install
