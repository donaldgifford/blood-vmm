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
    @markdownlint-cli2 "**/*.md" "#.claude" "#archive" "#CHANGELOG.md"

# Run markdownlint-cli2 with --fix
[group('lint')]
lint-md-fix:
    @markdownlint-cli2 --fix "**/*.md" "#.claude" "#archive" "#CHANGELOG.md"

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

# ─── Test ───────────────────────────────────────────────────────────

# Run every Phase 0 spike (KVM spikes report BLOCKED without /dev/kvm)
[group('test')]
test:
    @for r in spikes/p*/run.sh; do [ -x "$r" ] || continue; echo "== $r"; "$r"; done

# ─── Composite gates ────────────────────────────────────────────────

# Pre-commit gate: lint + test
[group('gate')]
check: lint test
    @echo "✓ Pre-commit checks passed"
