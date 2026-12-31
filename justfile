# blood-vmm — task runner
#
# Project automation via just. Run `mise install` first for the pinned tools.

set shell := ["bash", "-eu", "-o", "pipefail", "-c"]

project_name      := "blood-vmm"
project_owner     := "donaldgifford"
allowed_licenses  := "Apache-2.0,MIT,BSD-2-Clause,BSD-3-Clause,ISC,MPL-2.0"

# Version info derived from git; falls back to dev when not in a repo or tag-less.
commit_hash := `git rev-parse --short HEAD 2>/dev/null || echo unknown`
version     := `git describe --tags --always --dirty 2>/dev/null || echo dev`

# Default: list recipes
_default:
    @just --list --unsorted

# ─── Lint & format ─────────────────────────────────────────────────

# Run every linter
[group('lint')]
lint: lint-md lint-yaml lint-actions lint-docs

# Run markdownlint-cli2 (archive and generated files excluded)
[group('lint')]
lint-md:
    @markdownlint-cli2 "**/*.md" "#.claude" "#archive" "#CHANGELOG.md" "#docs/blood"

# Run markdownlint-cli2 with --fix
[group('lint')]
lint-md-fix:
    @markdownlint-cli2 --fix "**/*.md" "#.claude" "#archive" "#CHANGELOG.md" "#docs/blood"

# Run yamllint
[group('lint')]
lint-yaml:
    @yamllint .

# Check YAML formatting with yamlfmt
[group('lint')]
lint-yaml-fmt:
    @yamlfmt -lint .

# Format YAML with yamlfmt
[group('lint')]
fmt-yaml:
    @yamlfmt .

# Lint GitHub Actions workflows
[group('lint')]
lint-actions:
    @actionlint

# Validate docz documents and their indexes
[group('lint')]
lint-docs:
    @docz validate --strict

# Format the given files with prettier (docz documents are not wrapped, so no repo-wide run)
[group('lint')]
fmt-prettier +files:
    @prettier --write {{files}}

# ─── Blood ──────────────────────────────────────────────────────────

# Regenerate pkg/kvm_bindings from the kernel headers (allowlist: tools/kvm-bindgen/gen.c)
[group('blood')]
kvm-bindings:
    @tools/kvm-bindgen/run.sh

# Check that the committed bindings are what the generator prints
[group('blood')]
kvm-bindings-check:
    @tools/kvm-bindgen/run.sh --check

# Every directory that roots a Blood package or workspace. `.` is the
# workspace for pkg/ and tests/conformance.
blood_roots := ". spikes/p00/ws spikes/p01 spikes/p02 spikes/p03 spikes/p04/ws spikes/p04b/ws spikes/p05 spikes/p06/ws spikes/p08 spikes/p11/ws"

# Toolchain version on PATH, such as 0.0.22
blood_version := `blood --version 2>/dev/null | awk '{print $2}' || echo unknown`

# Type and ownership check for every Blood package
[group('blood')]
blood-check:
    @db="$(mktemp -d)"; trap 'rm -rf "$db"' EXIT; \
    for d in {{blood_roots}}; do \
      printf '%-18s ' "$d"; (cd "$d" && blood --db "$db/$(echo "$d" | tr /. __)" check 2>&1 | tail -n 1) || exit 1; \
    done

# Lint every Blood package (warnings fail, advice is printed)
[group('blood')]
blood-lint:
    @db="$(mktemp -d)"; trap 'rm -rf "$db"' EXIT; rc=0; \
    for d in {{blood_roots}}; do \
      echo "== $d"; (cd "$d" && blood --db "$db/$(echo "$d" | tr /. __)" lint) || rc=1; \
    done; exit $rc

# Finish gate for Blood code: check, then lint
[group('blood')]
blood: blood-check blood-lint

# Fetch upstream docs and release notes into docs/blood/VERSION (not committed)
[group('blood')]
blood-docs version=blood_version:
    @tools/blood-docs/sync.sh {{version}}

# Replace the committed .claude/skills/blood with VERSION's upstream skill
[group('blood')]
blood-skill version=blood_version:
    @tools/blood-docs/sync.sh {{version}} --skill

# Show what changed in the Blood API for VERSION
[group('blood')]
blood-api-diff version=blood_version:
    @test -f docs/blood/{{version}}/api-diff.txt || tools/blood-docs/sync.sh {{version}}
    @cat docs/blood/{{version}}/UPGRADE.md docs/blood/{{version}}/api-diff.txt

# ─── Test ───────────────────────────────────────────────────────────

# Run the package gate and every Phase 0 spike
[group('test')]
test: test-pkg test-spikes

# Package gate: tests in both profiles, dependencies, misuse cases, planted defects
[group('test')]
test-pkg:
    @tests/run.sh

# Run every Phase 0 spike (KVM spikes report BLOCKED without /dev/kvm)
[group('test')]
test-spikes:
    @for r in spikes/p*/run.sh; do [ -x "$r" ] || continue; echo "== $r"; "$r"; done

# ─── Composite gates ────────────────────────────────────────────────

# Pre-commit gate: lint + Blood check and lint + test
[group('gate')]
check: lint blood test
    @echo "✓ Pre-commit checks passed"
