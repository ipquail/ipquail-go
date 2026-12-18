APP := ipquail
PACKAGE := ./ipquail
BIN_DIR := bin
GO ?= go
GOFLAGS ?=
NVM_DIR ?= $(HOME)/.nvm
NVM := . "$(NVM_DIR)/nvm.sh" &&
PUBLIC_DIR := ipquail/public
# renovate: datasource=go depName=golang.org/x/vuln
GOVULNCHECK_VERSION ?= v1.10.0
VERSION ?= $(shell git describe --tags --always --dirty 2>/dev/null || echo dev)
REVISION ?= $(shell git rev-parse --short=7 HEAD 2>/dev/null || echo unknown)
CREATED ?= $(shell date -u +%Y-%m-%dT%H:%M:%SZ)
VERSION_PKG := ipquail/internal/version
LDFLAGS := -X $(VERSION_PKG).Version=$(VERSION) -X $(VERSION_PKG).Commit=$(REVISION) -X $(VERSION_PKG).Date=$(CREATED)

.PHONY: all build run test race fmt vet verify govulncheck docker release-check release-tags-check release-binary-check github-release-check snapshot web web-install web-deploy web-check clean

all: build

build: web-deploy
	@mkdir -p $(BIN_DIR)
	$(GO) build $(GOFLAGS) -ldflags "$(LDFLAGS)" -o $(BIN_DIR)/$(APP) $(PACKAGE)

run: web-deploy
	$(GO) run $(GOFLAGS) $(PACKAGE)

web: web-deploy

web-install: node_modules/.package-lock.json

node_modules/.package-lock.json: package-lock.json
	$(NVM) nvm exec --silent npm ci

web-deploy: web-install
	$(NVM) nvm exec --silent npm run build

# Fails if the committed index.html does not reference the installed Bootstrap
# and jQuery versions, which happens when a dependency update lands without
# running `npm run build` and committing the result.
web-check:
	npm run build
	@git diff --quiet -- $(PUBLIC_DIR)/index.html || { \
		echo "$(PUBLIC_DIR)/index.html is stale: run 'npm ci && npm run build' and commit it"; \
		git diff -- $(PUBLIC_DIR)/index.html; \
		exit 1; \
	}

test:
	$(GO) test $(GOFLAGS) ./...

race:
	$(GO) test $(GOFLAGS) -race ./...

fmt:
	$(GO) fmt ./...

vet:
	$(GO) vet $(GOFLAGS) ./...

verify:
	@unformatted="$$(gofmt -l $$(find . -type f -name '*.go' -not -path './vendor/*'))"; \
	if [ -n "$$unformatted" ]; then \
		echo "The following Go files need formatting:"; \
		echo "$$unformatted"; \
		exit 1; \
	fi
	$(GO) mod tidy -diff

govulncheck:
	$(GO) run golang.org/x/vuln/cmd/govulncheck@$(GOVULNCHECK_VERSION) ./...

docker:
	docker build --platform linux/amd64 \
		--build-arg VERSION=$(VERSION) --build-arg REVISION=$(REVISION) --build-arg CREATED=$(CREATED) \
		-t ipquail-go:local .

release-check:
	goreleaser check

# Offline test of release tag selection (git only; TEST_GORELEASER=1 adds GoReleaser).
release-tags-check:
	scripts/test-release-tags.sh

# Offline regression suite for release archive and executable identity checks.
release-binary-check:
	scripts/test-fetch-release-binary.sh

# Offline test of scripts/publish-github-release.sh with stub gh and curl.
github-release-check:
	scripts/test-github-release.sh

# Local GoReleaser build into dist/; publishes nothing.
snapshot: web-install
	$(NVM) nvm exec --silent goreleaser release --snapshot --clean --skip=publish

clean:
	$(GO) clean
	$(RM) $(BIN_DIR)/$(APP)
	$(RM) $(PUBLIC_DIR)/css/bootstrap*.css
	$(RM) $(PUBLIC_DIR)/css/bootstrap*.css.map
	$(RM) $(PUBLIC_DIR)/js/vendor/jquery*.js
	$(RM) $(PUBLIC_DIR)/js/vendor/jquery*.map
	@rmdir $(BIN_DIR) 2>/dev/null || true
