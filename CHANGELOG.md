# Changelog

All notable changes to this project are documented here. The format is
based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and
this project adheres to [Semantic Versioning](https://semver.org/).

## [unreleased]

### Features

- *(spikes)* Add P00 toolchain baseline and a dependency checker
- *(spikes)* Add P01 FFI shapes and P05 live KVM probe with evidence
- *(spikes)* Add P02 UAPI layout comparison
- *(spikes)* Add P03 mapping lifetime and P04 ownership spikes
- *(spikes)* Add P04b ownership variants across packages
- *(spikes)* Add run-time slots over reserved RAM to P04b
- *(spikes)* Add P06 exit parser and P07 first real guest
- *(spikes)* Add P08 worker thread and guest cancellation
- *(spikes)* Add P11 lifecycle and fault injection with owners
- *(pkg)* Add vmm_sys and kvm_bindings with a package gate
- *(pkg)* Add kvm and vm_memory
- *(pkg)* Add vm_device, machine and the guest example
- *(spikes)* Add P12 for a vCPU that lasts across pause
- *(machine)* Pause and resume a vCPU through a control value
- *(pkg)* Add vm_allocator with a board layout example
- *(spikes)* Add P13 to compare allocator structures
- *(pkg)* Add vm_superio with a serial port and a reset controller
- *(tools)* Generate kvm_bindings from the kernel headers
- *(spikes)* Add P14 to boot the pinned Linux kernel from C
- *(kvm)* Add the requests a Linux boot needs
- *(linux_loader)* Plan a kernel load and build its boot inputs
- *(kvm)* Return how many registers set_msrs set
- *(machine)* Start a vCPU in 64-bit long mode

### Bug Fixes

- *(kvm)* Make a vCPU borrow its VM
- *(spikes)* Explain mapping growth in P12 under load

### Documentation

- Investigate Phase 0 setup and migrate the initial plans to Docz
- Require pure Blood packages and plan blood-vmm as a library
- Review the initial documentation set adversarially
- Reframe RFC-0001 as a Blood implementation of rust-vmm
- Add a package tracker and restructure the designs and plans
- Close the review findings that need no decision
- Record the spike, ownership and package home decisions
- Record P02, P03 and P04 results and update the tracker
- *(design)* Move slot RAM ownership into the kvm VM owner
- Record P04b and propose ADR-0001 for guest RAM ownership
- Accept ADR-0001 and rewrite memory ownership in the designs
- Record P06 and P07 and mark C06 and kvm as Pure
- Record P08 and mark C07, C08 and machine as Pure
- Record P11 and note its refinements to ADR-0001
- *(adr)* Propose ADR-0002 for the vCPU stop path
- *(adr)* Accept ADR-0002 for the vCPU stop path
- *(design)* Apply ADR-0002 and number the open questions
- Record PKG-01 for vmm_sys and kvm_bindings
- Record PKG-02 for kvm and vm_memory
- Record PKG-03 and close Phase 1
- Record P12 and propose ADR-0003
- Accept ADR-0003 and record the worker lifecycle
- Record vm_allocator as Pure
- Record P13 and its result for vm_allocator
- Record the audit against rust-vmm and its fixes
- Record vm_superio as Pure
- Track what vm_superio leaves for later phases
- Compare BloodVM and Bloodboxer with blood-vmm
- Record the bindings generator and the Phase 3 kernel choice
- Record P14 and the three Phase 3 tasks it completes
- Bring INV-0006 up to date with PKG-08 and P14
- Record the boot requests in PKG-09
- Record linux_loader in PKG-10
- Check the KVM_SET_FPU finding against kernel source
- Amend RFC-0001 to name the consumers the packages serve
- Make Cloud Hypervisor a full target in RFC-0001
- Record the x86_64 long mode setup as PKG-11

### Performance

- *(pkg)* Sort bus and memory lookups and stop allocating per exit

### Miscellaneous Tasks

- Repair the just recipes and lint docs in CI
- Add CLAUDE.md, Blood skills and a Blood check and lint gate
- Move the toolchain to Blood 0.0.26
- *(mise)* Bump docz to 2.10.0
- Move the toolchain to Blood 0.0.29
- *(tests)* Plant defects in parallel against the tests that reach them
- *(blood)* Move the toolchain to Blood 0.0.30

