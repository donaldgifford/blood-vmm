---
id: INV-0001
title: "Prepare blood-vmm for Phase 0"
status: Open
author: Donald Gifford
created: 2026-12-24
---

<!-- markdownlint-disable-file MD025 MD041 -->

# INV-0001: Prepare blood-vmm for Phase 0

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Question](#question)
- [Hypothesis](#hypothesis)
- [Context](#context)
- [Approach](#approach)
- [Environment](#environment)
- [Findings](#findings)
  - [Template audit](#template-audit)
  - [Workspace trial](#workspace-trial)
  - [Upstream implications](#upstream-implications)
  - [Intake disposition](#intake-disposition)
- [Conclusion](#conclusion)
- [Recommendation](#recommendation)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:question:start-->
## Question

What must change in the template before contributors can reproduce P00 and start independent KVM, ABI and ownership experiments?

<!--docz:question:end-->

<!--docz:hypothesis:start-->
## Hypothesis

One Blood workspace can host the first executable and library. Ordinary Linux CI can check most early contracts while a separate trusted runner handles guest execution.

<!--docz:hypothesis:end-->

<!--docz:context:start-->
## Context

**Triggered by:** [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md)

At baseline `331dfa0` the repository contained planning material and maintenance tooling. No Blood package, native adapter, guest or runner was checked in. [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) define the proposed scope.

<!--docz:context:end-->

<!--docz:approach:start-->
## Approach

Read the repository README and all eight intake files, inspect the recipes and automation, compare the source map with five upstream Git checkouts, then run the C probe and a disposable two-member Blood workspace. Keep toolchain observations separate from acceptance decisions.

<!--docz:approach:end-->

<!--docz:environment:start-->
## Environment

| Component | Version / Value |
| --- | --- |
| Host | Linux x86_64 |

24 December 2026, Linux 6.18.59 x86_64, GCC 16.2.0, Docz 2.8.1 and Blood 0.0.21 (ecd70744, store vintage 84dcf744). No standalone `clang` on PATH. The session that ran these checks could not see `/dev/kvm`. The workstation does have it: [INV-0004](0004-adversarially-review-the-initial-documentation-set.md) later opened the device and read API version 12. The upstream snapshot below differs from the installed compiler.

<!--docz:environment:end-->

<!--docz:findings:start-->
## Findings

### Template audit

| Area | Observed at baseline | Change and verification |
| --- | --- | --- |
| Entry points | README refers to absent CLAUDE.md. The docs landing page points at nonexistent numbered paths. CONTRIBUTING recommends `just lint`. | Use the new Docz index. Align CONTRIBUTING with tested commands and document ordinary versus trusted runs. Verify from a clean checkout. |
| Task runner | `just --list` fails at line 62 because `check` depends on undefined `lint`. The header promises a missing Makefile. | Define the aggregate, replace `./...` patterns with explicit file sets, remove unsupported `yamllint --fix` and give Prettier a check target. Require `just --list`, `just lint` and `just check` to work and propagate failures. |
| Toolchain | mise pins Docz but floats just, actionlint, jq and git-cliff. It supplies no Blood, Clang or UAPI snapshot. The ignore file covers editors and OS files. | Pin the build environment by digest and record the Blood archive hash. Track manifests and applicable locks. Ignore `.blood/`, native intermediates and raw logs. Recheck Renovate rules against the pins. |
| Identity | Backstage calls this a production Go service. TechDocs points at the root without mkdocs.yml. README declares Apache-2.0 with no LICENSE file. | Describe an experimental Blood library, verify TechDocs generation or remove its annotation, confirm licensing and add the corresponding text before distribution. Review upstream notices. |
| Automation | CI labels and scans with Trivy. No Docz, Blood, ABI or KVM job exists. PR labels drive a version bump on main. | Retain scans. Add strict Docz and local-link checks. Use `dont-release` for research. Review release and changelog triggers together before tagging packages. Extend labels and ownership for native and generated changes. |

### Workspace trial

Blood's [discovery code](https://github.com/anomalyco/blood/blob/bf8a1b9cafed283b954815a106e3795620f32650/compiler/drive_core/workspace/discover.blood) reads package manifests and resolves capabilities. The [package guide](https://github.com/anomalyco/blood/blob/bf8a1b9cafed283b954815a106e3795620f32650/docs/guide/packages.md) documents member lookup, grants and the workspace toolchain field. Reproduce in an empty temporary directory.

1. Run `blood new --workspace trial`, enter `trial`, then run `blood new app` and `blood new --lib helper`.
2. Set `Workspace { members: ["app", "helper"] }` in `workspace.blood`. Add `deps: [Dep { name: "helper" }]` inside the app's `Package`. Change only the output call in `app/main.blood` to `std.sys.Stdio.write_out(helper.greet())?`.
3. Use a fresh absolute directory for `blood --db DIR check`, then the same option for `test` and `test --release`. From `app/` run `run` and `run --release` with that database. Repeat with a second fresh database.
4. Change the dependency name to `missing` and check. Restore it, invert the assertion in `helper/lib.blood` and test.

Both databases gave two passing tests per mode and printed `hello from helper` in each run. Each negative control exited 1. The CLI rejected `blood pkg add helper --path ../helper`. A workspace check also passed with the helper call before adding the explicit dependency. Test forbidden imports independently before relying on manifests to enforce DESIGN-0002. Fresh databases alone do not establish clean builds with a pinned dependency store.

### Upstream implications

All eleven rust-vmm blob prefixes and three Blood standard library prefixes matched. The [FFI guide](https://github.com/anomalyco/blood/blob/bf8a1b9cafed283b954815a106e3795620f32650/docs/guide/ffi.md) changed from the recorded `975699ac` to `9f46dee1`. It documents symbol grants, dependency permissions, C source builds and C unions. Try direct representations first. Test missing grants, mutability, errno and nested layouts in both modes. The existing variadic ioctl takes a mutable SockValue. It cannot establish every KVM call shape.

The Rust implementation distinguishes value and pointer calls, retains integer capability results, makes registration unsafe and borrows exit data. Keep the lease and reply tests. The [Linux KVM API](https://docs.kernel.org/virt/kvm/api.html) requires re-entry for pending I/O completion and samples immediate exit at entry. P08 still needs a wakeup path. Atomic accesses in Blood's perf implementation and fences in Rust queues leave P09 open.

### Intake disposition

The original README became the basis of the active index. The seven numbered files map in order to [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [IMPL-0002](../impl/0002-delivery-roadmap.md) · [INV-0002](../investigation/0002-evaluate-blood-and-rust-vmm-precedents.md) · [INV-0003](../investigation/0003-measure-the-linux-x8664-kvm-abi.md). The unmodified snapshot lives in `archive/ingest/` outside the published docs tree. Its original relative links assume a different extraction layout. Use the active index for navigation.

The mapping is by file, not by content. The active documents have since diverged from the archive, which is kept byte for byte and is superseded wherever the two disagree.

| Topic | Archive | Active documents |
| --- | --- | --- |
| What the RFC asks for | Approve a bounded feasibility effort | Build a Blood implementation of rust-vmm and classify each package |
| Wrappers | A narrow C boundary is preferred up front | Pure Blood first. Each Rust or C wrapper gets an ADR when found |
| Result values | PASS, FAIL, BLOCKED, PASS_WITH_ADAPTER | PASS, PASS_WITH_WRAPPER, FAIL, BLOCKED |
| Layout | `vmm_sys/native/` and `apps/microvm/` | Wrapper code beside the package that needs it. No application. `pkg/blood_vmm/` added |
| Roadmap phase 1 | Extract packages from spikes | Build core packages during validation |
| Roadmap phase 5 | A MicroVM command-line application | The `blood-vmm` library |
| Links | Written for a different extraction layout | 14 of the archive's 26 relative links do not resolve in place |

Keep the RFC proposed, designs and plans in draft, and record ADRs only after reviewing results.

<!--docz:findings:end-->

<!--docz:conclusion:start-->
## Conclusion

Begin with a reproducible workspace and an independent C reference. Build the Linux host and KVM binding packages in Blood first. The local C report matched all 16 rows, but no Blood ABI comparison or guest ran. All twelve acceptance decisions remain open.

<!--docz:conclusion:end-->

<!--docz:recommendation:start-->
## Recommendation

1. Repair the task runner and contributor instructions. Add Docz validation and ordinary Linux CI. Check that a broken assertion fails the job.
2. Land `spikes/p00/` with two workspace members, a runner, exact build inputs and a small report under `docs/evidence/`. Rebuild from two clean stores. Verify both profiles and negative controls. Report missing hardware as BLOCKED and fail any required hardware job.
3. In parallel, put the C oracle in `tools/abi_check/`. Pin exported headers and exercise deliberate mismatches. Include KVM_SET_TSS_ADDR for the applicable x86 path. Gate live control calls on P01 and the P02 subset.
4. Run reviewed revisions on disposable KVM workers without deployment credentials. Require P05, P07 and normal P11 alongside the ordinary prerequisites before declaring the package set ready. Add mixed lifecycle stress after P08. Re-run affected lanes on compiler and header upgrades.
5. Verify that each package builds without the C probes. Keep platform FFI in Blood and isolate any missing capability with a reproducer before considering upstream work.

<!--docz:recommendation:end-->

<!--docz:references:start-->
## References

[DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [IMPL-0002](../impl/0002-delivery-roadmap.md) · [INV-0002](../investigation/0002-evaluate-blood-and-rust-vmm-precedents.md) · [INV-0003](../investigation/0003-measure-the-linux-x8664-kvm-abi.md)

<!--docz:references:end-->
