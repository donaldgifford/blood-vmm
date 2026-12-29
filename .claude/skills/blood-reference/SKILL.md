---
name: blood-reference
description: Upstream Blood reference docs for the pinned toolchain version - style guide, naming lexicon, visibility and privacy rules, ownership and view rules, runtime defaults, package capabilities, and per-release UPGRADE.md and api-diff.txt. Use when deciding how Blood code should be named or structured, when a privacy, view or ownership diagnostic needs explaining, when upgrading the Blood toolchain, or when behavior differs between Blood versions.
---

# Blood reference docs

The docs live in `docs/blood/VERSION/`, one directory per toolchain version. They are fetched, not committed.

1. Find the version: `blood --version`.
2. If `docs/blood/VERSION/` is missing, run `just blood-docs`. For another version, `just blood-docs 0.0.22`.
3. Read the file the question needs. Do not read them all.

| Question | File under `docs/blood/VERSION/` |
| --- | --- |
| How should this be written, named or laid out? | `docs/style.md` |
| Who can see or build what: `pub`, `priv`, fields, tests | `docs/style.md`, section "Visibility" |
| Which verb, suffix or error name? | `docs/style.md`, sections "Operation vocabulary" and "Nouns and suffixes" |
| Which rules does upstream treat as invariants? | `docs/invariants.md` |
| What can a view do, and where can it be kept? | `docs/features/ownership-spec.md` |
| What does Blood pick by default, and what may a package do (`caps`, `allow_ffi`, `Grant`)? | `docs/blood-defaults.md` |
| What broke or changed in this release? | `UPGRADE.md`, then `api-diff.txt` |
| What does upstream ask of contributors and agents? | `AGENTS.md` |
| A guide card as a file | `docs/guide/<topic>.md`, the same text as `blood guide <topic>` |

## Version differences

- `api-diff.txt` lists every removed, changed and added public signature against the previous release. Search it for the symbol before assuming an API exists.
- To compare two versions, fetch both and diff the files: `diff docs/blood/0.0.25/docs/style.md docs/blood/0.0.26/docs/style.md`.
- Upstream moves files between releases. Up to 0.0.22 the style guide was `docs/blood-style.md` and naming was `docs/lexicon.md`. If a path in the table is missing, list `docs/blood/VERSION/docs/`.
- Some rules in the style guide are marked planned or target. They are not in the compiler yet. Test before relying on one.

## Rules

- These files describe one version. Check that the directory matches `blood --version`.
- A live answer beats a document: `blood map --sig`, `blood show --docs`, `blood guide <topic>`.
- Parts of `AGENTS.md` and the style guide govern the Blood compiler repository. This repository's own rules are in `CLAUDE.md`.
