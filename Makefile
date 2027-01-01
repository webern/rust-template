# The build entry points. The /proj-build-doctrine skill governs this file:
# target names are a verb then a scope, the bare verb does everything, help
# lists build, test, check, clean in that order, and set targets come first.

.DEFAULT_GOAL := help

SCRIPTS := scripts

# Flags for every cargo call. `ci` adds --locked so a stale Cargo.lock fails
# there instead of being rewritten.
CARGO_FLAGS ?=

# The tests run for every crate, or for the one named: `make test-fast CRATE=proj`.
CRATE ?=
TEST_SCOPE := $(if $(CRATE),--package $(CRATE),--workspace)

# Tools from crates.io are installed at these versions into a cargo home in this
# checkout, so they do not touch the developer's. Builds use the usual cargo
# home, which keeps the crates they download shared between checkouts.
# Renovate moves each version, and finds it by the comment above it, so a new
# tool needs one. It finds deslag's in .agents/deslag.toml.
# actionlint and shellcheck are not on crates.io: scripts/fetch-release-tool.sh
# downloads the binaries of their GitHub releases into the same bin directory.
TOOLS_CARGO_HOME := $(CURDIR)/.cargo-home
# renovate: datasource=github-releases depName=rhysd/actionlint versioning=semver extractVersion=^v(?<version>.+)$
ACTIONLINT_VERSION := 1.7.12
# renovate: datasource=crate depName=ast-grep versioning=semver
AST_GREP_VERSION := 0.51.4
# renovate: datasource=crate depName=cargo-deny versioning=semver
CARGO_DENY_VERSION := 0.22.3
# renovate: datasource=crate depName=cargo-machete versioning=semver
CARGO_MACHETE_VERSION := 0.9.2
# renovate: datasource=crate depName=cargo-sort versioning=semver
CARGO_SORT_VERSION := 2.1.5
DESLAG_VERSION := $(shell sed -n 's/^deslag_version = "\(.*\)"$$/\1/p' .agents/deslag.toml)
# renovate: datasource=github-releases depName=koalaman/shellcheck versioning=semver extractVersion=^v(?<version>.+)$
SHELLCHECK_VERSION := 0.12.0
# renovate: datasource=crate depName=typos-cli versioning=semver
TYPOS_VERSION := 1.53.0

ACTIONLINT := $(TOOLS_CARGO_HOME)/bin/actionlint
AST_GREP := $(TOOLS_CARGO_HOME)/bin/ast-grep
CARGO_DENY := $(TOOLS_CARGO_HOME)/bin/cargo-deny
CARGO_MACHETE := $(TOOLS_CARGO_HOME)/bin/cargo-machete
CARGO_SORT := $(TOOLS_CARGO_HOME)/bin/cargo-sort
DESLAG := $(TOOLS_CARGO_HOME)/bin/deslag
SHELLCHECK := $(TOOLS_CARGO_HOME)/bin/shellcheck
TYPOS := $(TOOLS_CARGO_HOME)/bin/typos

# One stamp per installed tool, named <crate>@<version>.
TOOL_STAMPS := $(TOOLS_CARGO_HOME)/.stamps
ACTIONLINT_STAMP := $(TOOL_STAMPS)/actionlint@$(ACTIONLINT_VERSION)
AST_GREP_STAMP := $(TOOL_STAMPS)/ast-grep@$(AST_GREP_VERSION)
CARGO_DENY_STAMP := $(TOOL_STAMPS)/cargo-deny@$(CARGO_DENY_VERSION)
CARGO_MACHETE_STAMP := $(TOOL_STAMPS)/cargo-machete@$(CARGO_MACHETE_VERSION)
CARGO_SORT_STAMP := $(TOOL_STAMPS)/cargo-sort@$(CARGO_SORT_VERSION)
DESLAG_STAMP := $(TOOL_STAMPS)/deslag@$(DESLAG_VERSION)
SHELLCHECK_STAMP := $(TOOL_STAMPS)/shellcheck@$(SHELLCHECK_VERSION)
TYPOS_STAMP := $(TOOL_STAMPS)/typos-cli@$(TYPOS_VERSION)

.PHONY: help \
        build build-release \
        test test-fast test-release test-slow \
        check check-actions check-ast-grep check-clippy check-deny check-deslag check-doc \
        check-fmt check-machete check-msrv check-publish check-shell check-toml check-typos \
        clean clean-build clean-tools \
        ci \
        fetch-tools \
        fix fix-clippy fix-deslag fix-fmt fix-toml \
        preflight

help:
	@echo "build          build the library and binary with the debug profile"
	@echo "build-release  build with the release profile"
	@echo "test           run every test: fast, release, then slow. CRATE=<name> runs one crate's"
	@echo "test-fast      run the tests to use after every edit, doctests included"
	@echo "test-release   run the tests of the release scripts, in repositories made for them"
	@echo "test-slow      run the tests marked #[ignore], which are the slow ones"
	@echo "check          run every check that gates CI: fmt, toml, clippy, ast-grep, deny,"
	@echo "               machete, doc, typos, deslag, shell, actions"
	@echo "check-actions  lint the GitHub workflows with actionlint, and their scripts with shellcheck"
	@echo "check-ast-grep run the custom lints in lints/, and their test cases"
	@echo "check-clippy   clippy with warnings denied, tests included"
	@echo "check-deny     check dependencies for advisories, licenses and sources; needs the network"
	@echo "check-deslag   lint the prose .agents/deslag.toml selects"
	@echo "check-doc      build the docs with warnings denied"
	@echo "check-fmt      rustfmt in check mode"
	@echo "check-machete  check that every crate uses each dependency it names"
	@echo "check-msrv     cargo check on the rust-version in Cargo.toml; installs that toolchain,"
	@echo "               so not part of check"
	@echo "check-publish  cargo publish --dry-run of every crate; slow, so not part of check"
	@echo "check-shell    lint the scripts in scripts/ with shellcheck"
	@echo "check-toml     check that every Cargo.toml is sorted and formatted"
	@echo "check-typos    spell check the tree"
	@echo "clean          remove everything make created"
	@echo "clean-build    remove what cargo built"
	@echo "clean-tools    remove the tools fetch-tools installed"
	@echo "ci             what CI runs first: preflight, check, build, test-fast, with --locked"
	@echo "fetch-tools    install the tools the checks use; each check installs what it needs"
	@echo "fix            apply every automatic fix: fmt, toml, clippy, deslag"
	@echo "fix-clippy     apply clippy's suggested fixes"
	@echo "fix-deslag     replace banned characters, then report what is left"
	@echo "fix-fmt        rustfmt in place"
	@echo "fix-toml       sort and format every Cargo.toml"
	@echo "preflight      report what must be installed by hand before a build can succeed"

# ---------------------------------------------------------------------------
# build

build: preflight
	cargo build $(CARGO_FLAGS) --all-features

build-release: preflight
	cargo build $(CARGO_FLAGS) --all-features --release

# ---------------------------------------------------------------------------
# test

test: test-fast test-release test-slow

# What to run after every edit. cargo skips a test marked `#[ignore]`, which is
# how a slow test is marked; the /proj-test-doctrine skill says when to mark one.
test-fast: preflight
	cargo test $(CARGO_FLAGS) --all-features $(TEST_SCOPE)

# The scripts that decide what a release does are tested against small git
# repositories that the test makes in a temporary directory, with crates.io and
# GitHub stood in for by directories of files. About half a minute, and only
# those scripts can break it, so `ci` leaves it out; CI runs it as a job of
# its own.
test-release: preflight
	@$(SCRIPTS)/test-release.sh

# Only the tests marked `#[ignore]`. Doctests are left out, since an ignored
# doctest is one that is not meant to run.
test-slow: preflight
	cargo test $(CARGO_FLAGS) --all-features $(TEST_SCOPE) --lib --bins --tests -- --ignored

# ---------------------------------------------------------------------------
# check

check: check-fmt check-toml check-clippy check-ast-grep check-deny check-machete check-doc \
       check-typos check-deslag check-shell check-actions

# actionlint hands the script of each `run` step to shellcheck.
check-actions: $(ACTIONLINT_STAMP) $(SHELLCHECK_STAMP)
	$(ACTIONLINT) -shellcheck $(SHELLCHECK)

# The custom lints: sgconfig.yml names the rules, and each rule has test
# cases that show what it catches and what it lets through.
check-ast-grep: $(AST_GREP_STAMP)
	$(AST_GREP) test --skip-snapshot-tests
	$(AST_GREP) scan

check-clippy: preflight
	cargo clippy $(CARGO_FLAGS) --all-features --all-targets -- -D warnings

check-deny: $(CARGO_DENY_STAMP)
	$(CARGO_DENY) $(CARGO_FLAGS) --all-features check

check-deslag: $(DESLAG_STAMP)
	$(DESLAG) check

# rustdoc has warnings of its own, broken links say, that clippy never sees.
check-doc: preflight
	RUSTDOCFLAGS="-D warnings" cargo doc $(CARGO_FLAGS) --all-features --no-deps

check-fmt: preflight
	cargo fmt -- --check

check-machete: $(CARGO_MACHETE_STAMP)
	$(CARGO_MACHETE)

# Shows that the workspace builds on the oldest Rust it says it supports. A
# second toolchain, so out of `check` and `ci`; CI runs it as a job of its own.
check-msrv: preflight
	@$(SCRIPTS)/check-msrv.sh

# Builds each crate from its package, which catches a file the package left out
# but the build needs. Too slow for `check`; the release workflow runs it, on
# the tree with the version of the release written into it.
check-publish: preflight
	cargo publish $(CARGO_FLAGS) --workspace --dry-run --all-features

# cargo-sort reads its settings from tomlfmt.toml.
# -x follows a script that another one sources.
check-shell: $(SHELLCHECK_STAMP)
	$(SHELLCHECK) -x $(SCRIPTS)/*.sh

check-toml: $(CARGO_SORT_STAMP)
	$(CARGO_SORT) --workspace --check --check-format .

check-typos: $(TYPOS_STAMP)
	$(TYPOS)

# ---------------------------------------------------------------------------
# clean

clean: clean-build clean-tools

clean-build:
	cargo clean

clean-tools:
	rm -rf $(TOOLS_CARGO_HOME)

# ---------------------------------------------------------------------------
# ci, fetch, fix, preflight

# A target-specific variable reaches the prerequisites, so every cargo call
# under ci is --locked.
ci: CARGO_FLAGS += --locked
ci: preflight check build test-fast

fetch-tools: $(ACTIONLINT_STAMP) $(AST_GREP_STAMP) $(CARGO_DENY_STAMP) $(CARGO_MACHETE_STAMP) \
             $(CARGO_SORT_STAMP) $(DESLAG_STAMP) $(SHELLCHECK_STAMP) $(TYPOS_STAMP)

# The two that are downloaded. These rules are exact, so make prefers them to
# the pattern below, which installs from crates.io.
$(ACTIONLINT_STAMP) $(SHELLCHECK_STAMP): | preflight
	@mkdir -p $(TOOL_STAMPS)
	@rm -f $(TOOL_STAMPS)/$(firstword $(subst @, ,$(@F)))@*
	@$(SCRIPTS)/fetch-release-tool.sh $(subst @, ,$(@F)) $(TOOLS_CARGO_HOME)/bin
	@touch $@

# The stamp of any other version goes first, so that going back to that version
# installs it again.
$(TOOL_STAMPS)/%: | preflight
	@mkdir -p $(TOOL_STAMPS)
	@rm -f $(TOOL_STAMPS)/$(firstword $(subst @, ,$*))@*
	CARGO_HOME=$(TOOLS_CARGO_HOME) cargo install --locked --root $(TOOLS_CARGO_HOME) $*
	@touch $@

# deslag goes last because it fails when it leaves something to fix by hand.
fix: fix-fmt fix-toml fix-clippy fix-deslag

fix-clippy: preflight
	cargo clippy $(CARGO_FLAGS) --all-features --all-targets --fix --allow-dirty --allow-staged

fix-deslag: $(DESLAG_STAMP)
	$(DESLAG) fix

fix-fmt: preflight
	cargo fmt

fix-toml: $(CARGO_SORT_STAMP)
	$(CARGO_SORT) --workspace .

preflight:
	@$(SCRIPTS)/preflight.sh
