# Everything runs in Docker, because rb2c makes Linux binaries. Only `make methods` also works without it.

APP ?= bench/app.rb
OUT ?= tmp/$(basename $(notdir $(APP)))
CPUS ?= 4

IMAGE := rb2c-dev
DOCKER = docker run --rm --cpus=$(CPUS) -v "$(CURDIR)":/app -w /app $(IMAGE)

.DEFAULT_GOAL := help
.PHONY: help runtime bin dist build ext c methods test oldest lint check fuzz bench shell clean

help: ## Show this list
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{ printf "  make %-10s %s\n", $$1, $$2 }'

runtime: ## Build the image with the static CRuby (once, about a minute)
	docker build -f runtime/Dockerfile --target dev -t $(IMAGE) .

build: runtime ## Make a Linux binary: make build APP=app.rb OUT=tmp/app
	@mkdir -p $(dir $(OUT))
	$(DOCKER) exe/rb2c build $(APP) $(OUT)

# rb2c builds itself with the Ruby of this image, so it needs no static CRuby. PLATFORM=linux/amd64 makes the one of the other machine.
RUBY := ruby:4.1
PLATFORM ?=
BIN ?= tmp/bin
SELF = mkdir -p /tmp/rb2c && cp -R exe lib /tmp/rb2c/ && \
	gcc -O2 -static -s lib/rb2c/c/launcher.c -o /tmp/rb2c/lib/rb2c/launcher -lz && \
	exe/rb2c build /tmp/rb2c $(BIN)/rb2c --command exe/rb2c

bin: ## Make rb2c itself one file: tmp/bin/rb2c
	@mkdir -p $(BIN)
	docker run --rm --cpus=$(CPUS) $(if $(PLATFORM),--platform $(PLATFORM)) -v "$(CURDIR)":/app -w /app $(RUBY) sh -c '$(SELF)'

dist: ## Make the files of a release in tmp/dist, for the two machines
	$(MAKE) bin PLATFORM=linux/arm64 BIN=tmp/dist/linux-arm64
	$(MAKE) bin PLATFORM=linux/amd64 BIN=tmp/dist/linux-amd64
	docker run --rm -e RB2C_URL -v "$(CURDIR)":/app -w /app $(RUBY) ruby packaging/release.rb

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

shell: runtime ## Open a shell in the image
	docker run --rm -it --cpus=$(CPUS) -v "$(CURDIR)":/app -w /app $(IMAGE) bash

clean: ## Remove tmp/
	rm -rf tmp
