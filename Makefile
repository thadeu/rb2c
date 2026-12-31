# What needs the static CRuby or a Linux runs in Docker. On a Mac, `bundle exec rspec` runs the specs of the Mac.

APP ?= bench/app.rb
OUT ?= tmp/$(basename $(notdir $(APP)))
CPUS ?= 4

# For `rb2c version`: the commit, and -dirty when a file has changes
export COMMIT ?= $(shell git describe --always --dirty --abbrev=7 --exclude '*' 2>/dev/null)

IMAGE := rb2c-dev
DOCKER = docker run --rm --cpus=$(CPUS) -v "$(CURDIR)":/app -w /app $(IMAGE)

.DEFAULT_GOAL := help
ARCH ?= $(patsubst x86_64,amd64,$(patsubst aarch64,arm64,$(shell uname -m)))
.PHONY: help runtime bin bin-linux dist tag build ext c methods test oldest lint check fuzz bench calc shell clean

help: ## Show this list
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{ printf "  make %-10s %s\n", $$1, $$2 }'

runtime: ## Build the image with the static CRuby (once, about three minutes)
	docker build -f runtime/Dockerfile --target dev -t $(IMAGE) .

build: runtime ## Make a Linux binary: make build APP=app.rb OUT=tmp/app
	@mkdir -p $(dir $(OUT))
	$(DOCKER) packaging/apart.sh $(APP) $(OUT)

# rb2c builds itself, with the Ruby of an image for Linux, and with the Ruby of this machine for a Mac.
RUBY := ruby:4.1
BIN ?= tmp/bin

bin: ## Make rb2c itself one file, for this machine: tmp/bin/rb2c
	packaging/self.sh $(BIN)/rb2c

bin-linux: ## The same for a Linux: make bin-linux ARCH=amd64
	docker run --rm --cpus=$(CPUS) --platform linux/$(ARCH) -e COMMIT -v "$(CURDIR)":/app -w /app $(RUBY) sh -c 'gem install --silent --no-document ract && packaging/self.sh $(BIN)/rb2c'

dist: ## Make the files of a release in tmp/dist: the two of Linux, and the one of this machine
	$(MAKE) bin-linux ARCH=arm64 BIN=tmp/dist/linux-arm64
	$(MAKE) bin-linux ARCH=amd64 BIN=tmp/dist/linux-amd64
	[ "$$(uname)" != Darwin ] || $(MAKE) bin BIN=tmp/dist/darwin-$(ARCH)
	ruby packaging/release.rb

# make tag minor DRY=1 only says the next version, and YES=1 pushes with no question
ifeq ($(firstword $(MAKECMDGOALS)),tag)
BUMP := $(word 2,$(MAKECMDGOALS))
$(if $(BUMP),$(eval $(BUMP): ; @:))
endif

tag: ## Make a version, and start its release: make tag patch, minor, major or 0.9.0
	@scripts/tag.sh "$(BUMP)" $(if $(DRY),--dry-run) $(if $(YES),--yes)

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
