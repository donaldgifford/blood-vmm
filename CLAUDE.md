# blood-vmm

A Blood implementation of rust-vmm and the low-level packages it needs. Part of the work is finding out what can be pure Blood with FFI and what needs a Rust or C wrapper.

## Route

- **Write Blood (syntax, idioms, CLI, std):** the `blood` skill, vendored from upstream in `.claude/skills/blood/`.
- **Style, naming, visibility, ownership rules, defaults:** the `blood-reference` skill. It points into `docs/blood/VERSION/`.
- **Patterns this repo has proven (FFI shapes, owners, fake hosts, spikes):** the `blood-vmm` skill.
- **What we are building and why:** `docs/rfc/`. An RFC states intent. It does not choose wrappers.
- **Decisions, including every wrapper:** `docs/adr/`.
- **Which package is pure Blood, wrapped or blocked:** INV-0005 in `docs/investigation/`.
- **The packages:** `pkg/`, in the workspace at the repository root, with a guest that uses them in `examples/`. Their gate is `tests/run.sh`, with misuse cases in `tests/refused/` and the C checks in `tests/conformance/`.
- **Experiments and their records:** `docs/impl/`, `spikes/`, `docs/evidence/`.
- **The guest kernel:** pinned in `tools/guest-kernel/kernel.lock`. `tools/guest-kernel/fetch.sh` prints its path and downloads it once to `~/.cache/blood-vmm`.
- **Document tooling:** `docz` through `mise exec -- docz`. Run `docz update` after editing a document.

## Workflow

```sh
blood test --db "$scratch"   # inner loop, from a package or workspace root
just blood                   # finish gate for Blood code: blood check, then blood lint
just kvm-bindings            # regenerate pkg/kvm_bindings from the kernel headers
just lint                    # markdown, YAML, Actions and docz
just test-pkg                # package gate: tests/run.sh
just test                    # the package gate, then every spike under spikes/
just check                   # all of the above, before a commit
```

- Always pass `--db` with a scratch directory, so a run does not share state with the user-wide cache.
- `blood lint` fails on warnings and prints advice. Fix warnings. Read advice and decide.
- CI runs `just lint` and `just kvm-bindings-check`. It has no Blood toolchain, so `just blood` and `just test` are local gates.
- `pkg/kvm_bindings/x86_64/abi.blood` is generated. To export a new request, constant or structure, add it to the allowlist in `tools/kvm-bindgen/gen.c` and run `just kvm-bindings`. Never edit the file by hand.
- After commits, regenerate the changelog in its own `chore(changelog): ...` commit with `mise exec -- git-cliff -o CHANGELOG.md`.

## Blood versions

Blood is pre-alpha and breaks between releases with no compatibility layer.

- `just blood-docs [VERSION]` fetches that release's docs, skill and notes into `docs/blood/VERSION/`. The directory is ignored by git and shared between worktrees. Run it once per version. The default is the `blood` on PATH.
- Each release ships `UPGRADE.md` and `api-diff.txt`. `just blood-api-diff [VERSION]` prints both. Read them before upgrading and whenever something that worked stops compiling.
- To move to a new toolchain: fetch its docs, read the two files, run `just blood-skill VERSION` to update the vendored skill, bump `toolchain` in every `workspace.blood` and `package.blood`, run `just check`, then update the Environment table in INV-0005 and add a row to Reruns in `docs/evidence/README.md`. Statuses there apply to one compiler.
- `blood toolchain install VERSION` puts a toolchain beside the one on PATH, and `blood` then runs whichever a manifest pins. `blood rewrite --to VERSION --from OLD`, run in each workspace and spike with `BLOOD_TOOLCHAIN=VERSION`, prints the migration notes that match our code and bumps the pin with `--apply`. A new CLI refuses pins below its own minimum, so go straight to the target release.
- Three runners write a pin into a workspace they generate: `tests/run.sh`, `spikes/p12/run.sh` and `spikes/p13/run.sh`. Bump them by hand.
- Look up a symbol with `blood map --sig` and `blood show --docs`. Look up a topic with `blood guide <topic>`. Do not rely on memory or copy signatures into documents.

## Invariants

- **Pure Blood first.** Try the direct FFI path. If it cannot work, record the gap in INV-0005 and decide a wrapper in an ADR that names the upstream change that would remove it.
- **Visibility is always written.** `pub` on exports, `priv` on everything else. A bare item is public today.
- **Evidence before status.** A capability or package is Pure only with a linked record under `docs/evidence/`. Say what a spike did not cover.
- **Spikes stay.** They are rerun on every toolchain upgrade.
- **A package test must be able to fail.** A new behaviour gets a planted defect in `tests/run.sh`, and a new ownership rule gets a case in `tests/refused/`.
- **Dependencies are checked twice.** The compiler refuses a dependency the manifest does not declare. `tools/depcheck` refuses one the design does not allow.
- **FFI packages are trusted code.** `std.Unsafe` needs an `ffi` block. Keep `extern service` declarations private and list every symbol.
- **Shell for repo tooling.** Upstream writes its tooling in Blood. Here a spike's runner must not depend on what it tests, so `run.sh` and `tools/` stay shell for Phase 0.
