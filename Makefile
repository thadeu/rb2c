# What needs the static CRuby or a Linux runs in Docker. On a Mac, `bundle exec rspec` runs the specs of the Mac.

APP ?= bench/app.rb
OUT ?= tmp/$(basename $(notdir $(APP)))
CPUS ?= 4

IMAGE := rb2c-dev
DOCKER = docker run --rm --cpus=$(CPUS) -v "$(CURDIR)":/app -w /app $(IMAGE)

.DEFAULT_GOAL := help
ARCH ?= $(patsubst x86_64,amd64,$(patsubst aarch64,arm64,$(shell uname -m)))
.PHONY: help runtime bin bin-linux dist release build ext c methods test oldest lint check fuzz bench calc shell clean

help: ## Show this list
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{ printf "  make %-10s %s\n", $$1, $$2 }'

runtime: ## Build the image with the static CRuby (once, about three minutes)
	docker build -f runtime/Dockerfile --target dev -t $(IMAGE) .

build: runtime ## Make a Linux binary: make build APP=app.rb OUT=tmp/app
	@mkdir -p $(dir $(OUT))
	$(DOCKER) exe/rb2c build $(APP) $(OUT)

# rb2c builds itself, with the Ruby of an image for Linux, and with the Ruby of this machine for a Mac.
RUBY := ruby:4.1
BIN ?= tmp/bin
COPY = rm -rf $(BIN)/work && mkdir -p $(BIN)/work && cp -R exe lib $(BIN)/work/
SELF = build $(BIN)/work -o $(BIN)/rb2c --command exe/rb2c

bin: ## Make rb2c itself one file, for this machine: tmp/bin/rb2c
	@$(COPY)
	ruby exe/rb2c $(SELF)
	@rm -rf $(BIN)/work

bin-linux: ## The same for a Linux: make bin-linux ARCH=amd64
	@$(COPY)
	docker run --rm --cpus=$(CPUS) --platform linux/$(ARCH) -v "$(CURDIR)":/app -w /app $(RUBY) ruby exe/rb2c $(SELF)
	@rm -rf $(BIN)/work

dist: ## Make the files of a release in tmp/dist: the two of Linux, and the one of this machine
	$(MAKE) bin-linux ARCH=arm64 BIN=tmp/dist/linux-arm64
	$(MAKE) bin-linux ARCH=amd64 BIN=tmp/dist/linux-amd64
	[ "$$(uname)" != Darwin ] || $(MAKE) bin BIN=tmp/dist/darwin-$(ARCH)
	ruby packaging/release.rb

release: ## Make the release of GitHub from this machine, which has to be a Mac: it has all the targets
	@[ "$$(uname)" = Darwin ] || { echo "make release needs a Mac, for the file of a Mac" >&2; exit 1; }
	@[ -z "$$(git status --porcelain)" ] || { echo "there are files without a commit" >&2; exit 1; }
	$(MAKE) dist
	gh release create "v$$(ruby -Ilib -rrb2c/version -e 'print RB2C::VERSION')" tmp/dist/*.tar.gz tmp/dist/checksums.txt tmp/dist/rb2c.rb --generate-notes

ext: runtime ## Make an extension: make ext APP=app.rb OUT=tmp/app
	$(DOCKER) exe/rb2c ext $(APP) $(OUT)

c: runtime ## Print the C of a file: make c APP=file.rb
	@$(DOCKER) exe/rb2c c $(APP)

methods: runtime ## Say which methods go to C: make methods APP="a.rb b.rb"
	@$(DOCKER) exe/rb2c check $(APP)

test: runtime ## Run the specs
	$(DOCKER) bundle exec rspec

oldest: ## Run the specs on the oldest Ruby that works, 4.0
	docker build -f runtime/Dockerfile --target oldest -t $(IMAGE)-oldest .
	docker run --rm --cpus=$(CPUS) -v "$(CURDIR)":/app -w /app $(IMAGE)-oldest bundle exec rspec

lint: runtime ## Run RuboCop
	$(DOCKER) bundle exec rubocop

check: test lint ## What the CI runs

fuzz: runtime ## Look for a wrong answer with random programs, for a minute: make fuzz, or make fuzz SEED=123
	@docker run --rm --cpus=$(CPUS) -m 4g -e SEED=$(SEED) -e SECONDS=$(or $(SECONDS),60) -v "$(CURDIR)":/app -w /app $(IMAGE) ruby fuzz/run.rb

bench: runtime ## Compare with Ruby, YJIT, Rust and Go
	@mkdir -p tmp/bench
	docker run --rm --cpus=$(CPUS) -v "$(CURDIR)":/app -w /app rust:1.92-slim rustc -C opt-level=3 -C strip=symbols bench/work.rs -o tmp/bench/rust
	docker run --rm --cpus=$(CPUS) -v "$(CURDIR)":/app -w /app golang:1.27 go build -ldflags="-s -w" -o tmp/bench/go bench/work.go
	$(DOCKER) ruby bench/run.rb

calc: runtime ## Compare with the numbers of Spinel, and keep the table in bench/calc/TIME
	docker run --rm --cpus=2 -e NOW=$(shell date +%Y%d%m%H%M) -v "$(CURDIR)":/app -w /app $(IMAGE) ruby bench/calc/run.rb

shell: runtime ## Open a shell in the image
	docker run --rm -it --cpus=$(CPUS) -v "$(CURDIR)":/app -w /app $(IMAGE) bash

clean: ## Remove tmp/
	rm -rf tmp
