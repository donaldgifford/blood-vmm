---
id: INV-0004
title: "Adversarially review the initial documentation set"
status: Concluded
author: Donald Gifford
created: 2026-12-24
---

<!-- markdownlint-disable-file MD025 MD041 -->

# INV-0004: Adversarially review the initial documentation set

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Question](#question)
- [Hypothesis](#hypothesis)
- [Context](#context)
- [Approach](#approach)
- [Environment](#environment)
- [Findings](#findings)
  - [What held up](#what-held-up)
  - [Archive reference mismatches](#archive-reference-mismatches)
  - [Decision quality](#decision-quality)
  - [Evidence](#evidence)
  - [Design](#design)
  - [Plans](#plans)
- [Conclusion](#conclusion)
- [Recommendation](#recommendation)
  - [Follow-up: RFC-0001 reframed](#follow-up-rfc-0001-reframed)
  - [Follow-up: tracker and restructure](#follow-up-tracker-and-restructure)
  - [Follow-up: remaining findings](#follow-up-remaining-findings)
  - [Follow-up: author decisions](#follow-up-author-decisions)
  - [Follow-up: tooling](#follow-up-tooling)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:question:start-->
## Question

Can the documentation in PR #3 be accepted as the basis for Phase 0? Specifically: do its claims survive independent checking, do the designs and plans agree with each other, and do the active documents still match the originals preserved in `archive/ingest/`?

<!--docz:question:end-->

<!--docz:hypothesis:start-->
## Hypothesis

The set passes strict validation, so structural problems should be rare. The likelier defects are semantic. The plans were migrated from seven source files and then changed again by a second commit that forbade C helpers. I expected that second change to leave contradictions with the archive, unrecorded decisions and evidence claims that hold only for the session that produced them.

<!--docz:hypothesis:end-->

<!--docz:context:start-->
## Context

**Triggered by:** PR #3 (`docs/repository-setup`), which introduces [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [IMPL-0002](../impl/0002-delivery-roadmap.md) · [INV-0001](0001-prepare-blood-vmm-for-phase-0.md) · [INV-0002](0002-evaluate-blood-and-rust-vmm-precedents.md) · [INV-0003](0003-measure-the-linux-x8664-kvm-abi.md)

The PR has two commits. `05b0631` migrated the planning files to Docz. `72d91bb` then required pure Blood packages and recast the end product as a library. The RFC is Proposed and nothing has been accepted. This review reads the set the way a sceptical approver would. It changes no other document apart from adding itself to the indexes.

<!--docz:context:end-->

<!--docz:approach:start-->
## Approach

1. Read every active document, the root README, the index and all eight archived files at `72d91bb`.
2. Rerun the mechanical claims: strict Docz validation, relative links in both trees, byte equality of the archive against baseline `331dfa0`, and the 15 upstream blob prefixes at their pinned commits.
3. Rerun the C probe from INV-0003 on the workstation, then add the fields and requests P05 and P07 consume.
4. Compare each archived file with its successor and list every change of substance.
5. Cross-read the designs and plans for contradictions, contracts without an owner and gates that cannot fail cleanly.

Each finding has an ID and a severity. High means it should be resolved before the RFC is accepted. Medium means before the affected experiment starts. Low is cleanup. No Blood code was compiled and `/dev/kvm` was not opened.

<!--docz:approach:end-->

<!--docz:environment:start-->
## Environment

| Component | Version / Value |
| --- | --- |
| Reviewed revision | `72d91bb` on `docs/repository-setup`, baseline `331dfa0` |
| Host | Linux 6.18.59 x86_64 |
| C compiler | GCC 16.2.0. No `clang` on PATH |
| UAPI headers | 7.2.0 per `linux/version.h`, from the glibc 2.44 development output in the Nix store |
| Blood | 0.0.21 (ecd70744, store vintage 84dcf744), version queried only |
| Docz | 2.8.1 |
| `/dev/kvm` | Present. Character device 10,232, owner root:kvm, mode 0666 |

<!--docz:environment:end-->

<!--docz:findings:start-->
## Findings

### What held up

| Claim | Result |
| --- | --- |
| Strict validation passes | `docz validate --strict` exits 0 |
| Local links resolve | Every relative link in the README, index and active documents resolves |
| Archive matches the originals byte for byte | All eight blobs equal `331dfa0:docs/ingest/*` |
| Upstream prefixes match (INV-0001, INV-0002) | 11 rust-vmm and 4 Blood blobs match at the pinned commits, including the updated FFI guide `9f46dee1` |
| Address-based atomics are reserved for the standard library (INV-0002) | `std/sync/atomic.blood` lines 87–90 at `bf8a1b9c` say so |
| The C probe matches all 16 rows (INV-0003) | Reproduced with GCC 16.2.0 |
| Internal counts | Twelve experiments, 16 probe rows and the seven-file mapping are consistent across documents |

The mechanical work is sound. The problems are in what the documents decide, what they claim about the host and where they disagree.

### Archive reference mismatches

**A1 · Low · 14 of 26 relative links in the archive are broken.** The archived README links to `docs/01-blood-vmm-rfc.md` through `docs/07-abi-baseline.md`. Each numbered file links its index as `../README.md`. Neither target exists under `archive/ingest/`. The twelve sibling links resolve. INV-0001 notes that the links assume a different layout, but the archived README still says its "root mirrors the proposed repository so links work after extraction". Nothing at the archive root says otherwise.

**A2 · High · The migration reversed positions and INV-0001 records it as a mapping.** INV-0001 says the seven files "map in order" to the active documents. That is true of the file order. It is not true of the content. The README and index both call the archive "the original proposal" without saying it is superseded on any point.

| Topic | Archive | Active | Where the change is recorded |
| --- | --- | --- | --- |
| What the RFC asks for | "Approve a bounded feasibility effort", then decide whether to invest | "Build independently usable Linux x86_64 packages" and compose the library. The "Decision requested" section is gone | Nowhere |
| Preferred alternative | Blood packages with a narrow C boundary | Pure Blood. "Maintain C helpers" is a rejected row | Commit message only |
| Pure Blood from the start | Rejected: "A single missing ABI operation could stall independent work" | Adopted. The row and its objection are deleted | Nowhere |
| Exit if Blood cannot carry it | "If C has to own the whole VM lifecycle, revisit the Rust wrapper option" | None | Nowhere |
| Result vocabulary | PASS, FAIL, BLOCKED, PASS_WITH_ADAPTER with `adapter_and_removal_test` | PASS, FAIL, BLOCKED with `platform_symbols`, `reproducer`, `blocked_dependents` | IMPL-0001 text |
| Per-experiment fallbacks | P01 fixed-signature wrapper, P02 C accessors for unions, P08 pthread bridge, P09 reviewed native helpers | All four removed. The dependent work is blocked instead | IMPL-0001 text |
| Signal handler | "may set `immediate_exit`" | Only after P08 proves signal safety in Blood | DESIGN-0001 text |
| Layout | `vmm_sys/native/`, `apps/microvm/` | Both removed. `pkg/blood_vmm/` added. `virtio_bindings` gains a dependency row | DESIGN-0002 text |
| Roadmap phase 1 | "Extract": promote from spikes, delete duplicate spike logic after parity | "Foundation": build packages during validation | IMPL-0002 text |
| Roadmap phase 5 | "MicroVM": CLI, configuration, optional networking | "blood-vmm": a library. Applications are out of scope | IMPL-0002 text |

A reader who follows the README to the archive finds an RFC that prefers the option the active RFC forbids. `docs/adr/` is empty.

### Decision quality

**D1 · High · The RFC adopts the alternative its source rejected and drops the objection.** The Alternatives section opens with a bullet stating the choice and then lists three rejected rows. Pure Blood is not weighed against anything. The risk the archive named is absent from the risk table. The set's own evidence suggests the risk is live:

- INV-0002 shows `std.rt.atomic_load_at` is unavailable to external packages on 0.0.21. P09 needs acquire and release operations on mapped memory. With native helpers forbidden, P09 will probably end BLOCKED on this compiler. Roadmap phase 4 builds the queue "after P09".
- INV-0001 and INV-0002 both note the only existing `ioctl` takes a mutable `SockValue`. If P01 cannot express the scalar and pointer shapes, everything from P05 onward stops.
- P08 needs a handler written in Blood that is safe to run asynchronously. Nothing in the set shows Blood can install one.

None of this means the decision is wrong. It means the RFC should state the trade it is making. These three outcomes are predictions from reading, not test results.

**D2 · High · There is no project-level stop condition.** A confirmed language gap "blocks only dependent work" until an upstream change lands. No time box, no count of blocked gates and no fallback ends the effort. The README still says "feasibility stage" while the RFC summary no longer asks for a bounded study. An approver cannot tell what accepting RFC-0001 commits them to.

**D3 · Medium · The feasibility gates now presuppose the packages.** P07 must be "a Blood integration example using the public host, KVM and memory packages". DESIGN-0002 lands `vmm_sys` and `kvm_bindings` straight after P00. The archive ran throwaway spikes first and extracted packages afterwards. A P07 failure can no longer separate "Blood cannot do this" from "this package boundary is wrong". IMPL-0001 still creates `spikes/pNN/` for every experiment, so the same work has two homes.

**D4 · Medium · The risk table is two rows with likelihood "Unknown".** The pre-alpha compiler appears only in prose. The pure-Blood stall, the absence of a provisioned KVM runner and the single maintainer of the ABI manifest are not listed. In the success table, the evidence for "Continue with a documented limitation" is an action, not evidence.

### Evidence

**E1 · High · `/dev/kvm` exists on the workstation.** INV-0001's environment, its conclusion, the index and the PR description say the host lacks the device. From this session it is present and world-writable. The kernel, GCC and Blood versions here equal those INV-0001 recorded, so this is the same machine. My inference is that the earlier session ran in a sandbox that hid the device. P05 and P07 are therefore not hardware-blocked on this host, and the plan's "no hardware access" path is more pessimistic than it needs to be. I did not open the device, so access from a Blood process is still untested.

**E2 · Medium · INV-0003's second build has no recorded header provenance.** The conclusion says a GCC 16.2.0 build matched all 16 rows. On this host that build reads UAPI 7.2.0 headers from the Nix store, not the Debian 6.12.122 headers whose hashes the document lists. The `/usr/include/...` paths do not exist here.

```text
daee7c0791e7b8766c5db9fb20a55b4b8be3fd4e40d6c55977bafd396c164ea8  linux/kvm.h
3cb456b89ca7ba816638275628a463b803d30f4f974a9331cf4f99f4a64abd91  asm/kvm.h
```

Agreement across two header versions is better evidence than the document claims. It is also a different experiment from the stated hypothesis of "compatible exported headers". P00 and P02 say to pin exported headers and should say how on a host without `/usr/include`.

**E3 · Medium · The probe does not cover what P05 and P07 consume, and INV-0003 never answers its own question.** The question is which layouts and requests P02 should reproduce. The document gives a five-field sample. INV-0001 asks for `KVM_SET_TSS_ADDR` and the probe was not extended. I added the missing rows and ran them once:

```text
kvm_run immediate_exit=1
kvm_run io.direction=32 io.size=33 io.port=34 io.count=36 io.data_offset=40
kvm_run mmio.phys_addr=32 mmio.data=40 mmio.len=48 mmio.is_write=52
kvm_sregs cs=0
kvm_regs rflags=136
KVM_SET_TSS_ADDR=0xae47
KVM_SET_IDENTITY_MAP_ADDR=0x4008ae48
KVM_CAP_USER_MEMORY=3 KVM_CAP_NR_VCPUS=9 KVM_CAP_IMMEDIATE_EXIT=136
KVM_EXIT_IO=2 KVM_EXIT_HLT=5 KVM_EXIT_MMIO=6
```

One compiler, one header set. Treat these as a starting list for P02, not as verified constants.

**E4 · Medium · The dependency table has no demonstrated enforcement.** INV-0001's trial found that a workspace check passed with the helper call before the dependency was declared. DESIGN-0002's whole dependency table and its "No KVM or device dependency" rules rest on the build rejecting undeclared imports. P00 only checks the opposite case, a declared dependency that is missing. No experiment owns "a forbidden import fails".

**E5 · Medium · The Clang requirement contradicts the trial.** IMPL-0001 requires "compatible Clang" for ordinary jobs and has P00 capture `clang --version`. The workspace trial built, tested and ran both profiles with no `clang` on PATH, and both C measurements used GCC. Either Blood does not need a host Clang or it carries its own. The C compiler for the oracle is not specified anywhere.

**E6 · Medium · The PR's own `check` job fails and nothing in CI runs Docz.** The changelog job reports `CHANGELOG.md is stale` because the two commits are not in it. The PR description lists its verification and omits this. Strict validation ran only locally. This document adds a third commit to the same gap.

**E7 · Low · Source and compiler revisions differ.** The standard library was read at `bf8a1b9c` and the installed compiler is `ecd70744`. Both investigations say so. Only the atomics claim was checked against both.

### Design

**G1 · Medium · Three documents name three owners for backing memory.** DESIGN-0001 says "the memory package owns mappings". DESIGN-0002 gives `vmm_sys` "owned fds, mappings". The fallback in DESIGN-0002 moves the slot call "and its lease owner" into `kvm`, which depends only on `kvm_bindings` and `vmm_sys` and so cannot hold a `vm_memory` region. INV-0002 concludes the lifetime must be enforced "at the machine boundary". The slot lease is the central safety property of the design and its owner is not settled.

**G2 · Medium · Several contracts have no package.** DESIGN-0001 specifies `Bus`, the exit dispatcher and `StopHandle`. DESIGN-0002 has no bus or device-routing package, and `vm_superio` starts with no dependencies. The x86 setup that IMPL-0002 assigns to "the machine team" (CPU mode, CPUID policy, interrupts, timers) has no home either, because `machine` is described as slot leases, worker lifecycle and teardown.

**G3 · Medium · The execution state diagram omits transitions the tests require.** There is no edge from Ready to Stopped, yet P08 requests a stop before entry. There is no retry edge for `EINTR`, yet the handling table has one. Draining reaches Stopped without the re-entry the prose says completion needs. Running reaches Stopped on "halt", while the table says a halt is terminal only for the smoke guest.

**G4 · Medium · The stop path leans on the mechanism least likely to work in pure Blood.** The design's primary path is a handler that sets `immediate_exit`. The alternative it mentions in passing, a signal kept blocked outside `KVM_RUN` and unblocked with `KVM_SET_SIGNAL_MASK`, makes `KVM_RUN` return `EINTR` without a handler doing any work. That would remove the signal-safety question from P08. This is my suggestion from the KVM API and needs checking against the kernel documentation before it is adopted.

**G5 · Low · Template sections carry almost nothing.** DESIGN-0001 has one goal, one non-goal, a one-sentence data model, a one-sentence testing strategy and one open question. DESIGN-0002 is the same. The three investigation environment tables hold one placeholder row each with the real values in prose. The sections satisfy strict validation without doing their job. The documents themselves raise more open questions than they list: the generator's implementation language, handler safety, dependency enforcement, the Clang requirement and the mapping owner.

**G6 · Low · The bounds rule admits the end address.** `delta <= length` followed by `size <= length - delta` accepts `gpa == base + length` with size zero and yields a host address one past the region. Use `delta < length` or reject zero-size access.

### Plans

**P1 · Medium · Three numbering schemes overlap.** "Phase 0" in IMPL-0001 contains Phases 1–3. IMPL-0002 has its own Phases 1–3, which contain "roadmap phases" 0–6, plus review units 01–11. Roadmap phase "1 • Foundation" and review unit "01 • Foundation" are different things. "Phase 2" has three meanings across two files.

**P2 · Low · The split left dangling references.** IMPL-0002's roadmap row says "Experiments above" and they now live in IMPL-0001. RFC-0001 links a "decision matrix" in IMPL-0001, where the table sits under "Testing Plan" and no heading carries that name. INV-0002 asks for "fake-host expectations for P05 and P07", which are the two experiments that need real KVM.

**P3 · Low · Investigation status and conclusions drift.** INV-0003's hypothesis is confirmed and the document is still Open. INV-0002 asks which upstream interfaces justify the package boundaries, and its conclusion discusses the exit parser and slot lifetime instead. Its recommendation is a reading list.

**P4 · Low · Defects INV-0001 found remain visible to readers.** The README rewritten in this PR still declares Apache-2.0 with no LICENSE file. `CONTRIBUTING.md` is published through `api.additional_docs` and recommends `just lint`, while `just --list` still fails at line 62. `wiki.auto_update` is on with no `mkdocs.yml`. The PR defers tooling, which is reasonable, but the licence line is content this PR wrote. Separately, `docs/evidence/` will sit under a published docs directory, so every evidence file becomes public by default.

<!--docz:findings:end-->

<!--docz:conclusion:start-->
## Conclusion

**Answer:** No, not as written.

The hypothesis held. The documents are structurally clean and their checkable facts are accurate, with one exception. The defects are in the decisions.

Three things should block acceptance of RFC-0001. The pure-Blood rule reverses the source proposal without recording the reversal or its cost (A2, D1). The effort no longer has a stop condition (D2). The host claim that shapes the hardware plan is wrong for this workstation (E1).

The design and plan findings are fixable inside the existing documents. None of them calls for a different architecture.

<!--docz:conclusion:end-->

<!--docz:recommendation:start-->
## Recommendation

1. Record the pure-Blood rule as a decision. Restore pure Blood to the RFC's alternatives as the chosen row with its cost stated, add the stall to the risk table and write the ADR once the RFC is accepted. (A2, D1)
2. Give the RFC a bounded ask and an exit: what is approved now, and what number or duration of BLOCKED gates triggers a review of the rule. (D2)
3. Correct the `/dev/kvm` statements in INV-0001, the index and the PR description. Then run P05 on this host early, as the single-developer order in IMPL-0002 already suggests. (E1)
4. Add a superseded notice to the archive, either one line at the top of `archive/ingest/README.md` or a disposition table in INV-0001 built from the A2 table. Decide whether byte-exact preservation outranks working links. (A1, A2)
5. Settle one owner for backing memory and the slot lease, and place `Bus`, the dispatcher, `StopHandle` and x86 setup in the package table. (G1, G2)
6. Extend P00 with a forbidden-import test and resolve the Clang requirement. Extend the INV-0003 probe to the E3 rows and record the header set for every build. (E2, E3, E4, E5)
7. Evaluate the blocked-signal stop path before P08 commits to a Blood signal handler. (G4)
8. Decide whether P07 runs as a spike or through packages, and say what a failure means in each case. (D3)
9. Renumber so "phase" means one thing, then fix the dangling references and the state diagram. (P1, P2, G3)
10. Regenerate `CHANGELOG.md` before merging and add `docz validate --strict` to CI. (E6)

Items 1–3 are for the RFC author before acceptance. The rest can follow in this PR or the next.

### Follow-up: RFC-0001 reframed

After this review the author set the RFC's role: it states what the repository is attempting and makes no wrapper choice. RFC-0001 now describes a Blood implementation of rust-vmm, treats the pure-Blood question as exploration and sends each Rust or C wrapper to an ADR tracked against upstream Blood. That resolves D1 and the RFC half of A2, and it answers D2 with a classification outcome in place of a stop rule. D4 is addressed by the new risk table.

The other documents still carry the earlier ban and now contradict the RFC:

| Document | Statement to revisit |
| --- | --- |
| README | "All package and example code will be Blood" |
| DESIGN-0001 | "Block unverified shapes", with no route to a recorded wrapper |
| DESIGN-0002 | The check that fails on "foreign sources, prebuilt helpers", and a layout with no place for wrapper code |
| IMPL-0001 | "A result obtained through a project-maintained foreign helper cannot satisfy a gate". The result vocabulary and evidence record have no wrapper or ADR field |
| IMPL-0002 | "Build the guest using public packages with no foreign helper code" |
| PR description | "All runtime code stays in Blood" |

Recommendation 1 becomes: align these six with the RFC. Recommendation 2 is superseded.

### Follow-up: tracker and restructure

[INV-0005](0005-classify-each-package-as-pure-blood-or-wrapped.md) now tracks each package and capability as pure Blood or wrapped. The two designs and two plans were rewritten so each template section holds matching content, and they now agree with the RFC. The table in the previous follow-up is resolved except for the PR description.

| Finding | State |
| --- | --- |
| D1, D2, D4 | Addressed in RFC-0001 |
| A2 | The active documents agree again. The archive still carries no superseded notice |
| E4 | P00 gains an undeclared-import case. DESIGN-0002 lists enforcement as an open question |
| E5 | IMPL-0001 asks for a C compiler and records that the Clang need is unconfirmed |
| G1 | DESIGN-0001 proposes one split and lists the conflict as an open question |
| G2, G4 | Listed as open questions in the designs. Not decided |
| G3, G6 | Fixed in DESIGN-0001 |
| G5 | Fixed. Goals, data models, testing and open questions carry real content |
| P1 | One scheme: phases 0–6, with Phase 0 split into 0a, 0b and 0c |
| P2 | Fixed in the RFC and IMPL-0002. The INV-0002 wording remains |
| A1, D3, E1, E2, E3, E6, E7, P3, P4 | Open |

IMPL-0001 also gains a fourth result value, PASS_WITH_WRAPPER, to match the RFC's "continue with a recorded wrapper" row.

### Follow-up: remaining findings

A third pass closed what could be closed without a decision from the author.

| Finding | State |
| --- | --- |
| A1, A2 | INV-0001 now carries a disposition table and says the archive is superseded where the two disagree. The archive itself stays byte for byte, so its 14 links stay broken by design |
| E1 | Corrected in INV-0001 and the PR description. A C probe opened `/dev/kvm` on this host and read API version 12, `KVM_CAP_IMMEDIATE_EXIT` 1, 16 vCPUs and a 12,288-byte run mapping |
| E2, E3 | INV-0003 records the second header set and the extra rows |
| E6 | `CHANGELOG.md` regenerated. Adding `docz validate --strict` to CI is still open |
| G4 | Closed. P08 proved the blocked-signal path in Blood, and [ADR-0002](../adr/0002-stop-a-running-vcpu-with-a-blocked-signal-and-the-kvm-signal.md) makes it the stop path |
| P2 | The INV-0002 wording is fixed |
| P3 | INV-0002 now answers its question. INV-0002 and INV-0003 are Concluded |
| E7 | Accepted. The skew is inherent until the compiler is pinned in P00 |

Four items need the author:

- **D3:** whether P07 runs as a spike or through the packages, and what a failure means in each case.
- **G1, G2:** the owner of backing memory, and the packages for `Bus`, the dispatcher, `StopHandle` and x86 setup.
- **P4:** the missing LICENSE file, the broken `just` recipes that CONTRIBUTING recommends, and whether `docs/evidence/` should be published.
- **E6:** a CI job for Docz validation.

### Follow-up: author decisions

The author decided the remaining design questions on 2026-12-24.

| Finding | Decision |
| --- | --- |
| D3 | P07 runs twice. Phase 0 runs it as a spike that calls libc directly. Phase 1 reruns it through the packages. Spikes are kept as upgrade reproducers. IMPL-0001 has the table that reads the two results |
| G1 | `vmm_sys` owns the mapping primitive, `vm_memory` the region and `machine` the lease. If P04 shows Blood cannot restrict the slot call, `kvm` holds the lease on the `vmm_sys` mapping |
| G2 | A new `vm_device` package holds the bus. The exit dispatcher and `StopHandle` live in `machine`. x86_64 setup is a module inside `machine` |
| P4 | `docs/evidence/` is published. The README no longer names a licence, because the project will probably be multi-licensed |

Still open: the `just` recipes that CONTRIBUTING recommends, and a CI job for Docz validation.

### Follow-up: tooling

The last two items are closed. The `just` recipes work again, `just lint` includes `docz validate --strict`, and CI runs it. E4 is also answered: P00 confirmed the compiler does not enforce declared dependencies, and `tools/depcheck` now does. E5 is answered too: Blood 0.0.21 builds with no `clang` on PATH.

<!--docz:recommendation:end-->

<!--docz:references:start-->
## References

[RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [IMPL-0002](../impl/0002-delivery-roadmap.md) · [INV-0001](0001-prepare-blood-vmm-for-phase-0.md) · [INV-0002](0002-evaluate-blood-and-rust-vmm-precedents.md) · [INV-0003](0003-measure-the-linux-x8664-kvm-abi.md)

- [Archived originals](../../archive/ingest/README.md), outside the published docs tree
- [Linux KVM API](https://docs.kernel.org/virt/kvm/api.html), for `KVM_SET_SIGNAL_MASK`, `immediate_exit` and `KVM_SET_TSS_ADDR`

<!--docz:references:end-->
