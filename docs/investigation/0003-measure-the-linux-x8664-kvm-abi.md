---
id: INV-0003
title: "Measure the Linux x86_64 KVM ABI"
status: Concluded
author: Donald Gifford
created: 2026-12-24
---

<!-- markdownlint-disable-file MD025 MD041 -->

# INV-0003: Measure the Linux x86_64 KVM ABI

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Question](#question)
- [Hypothesis](#hypothesis)
- [Context](#context)
- [Approach](#approach)
- [Environment](#environment)
- [Findings](#findings)
  - [Rows the first guest also needs](#rows-the-first-guest-also-needs)
  - [Guest fixture cross-check](#guest-fixture-cross-check)
- [Conclusion](#conclusion)
- [Recommendation](#recommendation)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:question:start-->
## Question

Which x86_64 layouts and requests should P02 reproduce?

<!--docz:question:end-->

<!--docz:hypothesis:start-->
## Hypothesis

Two native C builds with compatible exported headers should agree on these fields.

<!--docz:hypothesis:end-->

<!--docz:context:start-->
## Context

**Triggered by:** [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md)

Keep this probe in the verification suite. The package build consumes checked-in Blood declarations and never links the probe. The original measurement predates the local setup review in [INV-0001](../investigation/0001-prepare-blood-vmm-for-phase-0.md).

<!--docz:context:end-->

<!--docz:approach:start-->
## Approach

Save this block as `probe.c` and run `cc -std=c11 -Wall -Wextra -Werror probe.c -o probe && ./probe`. The probe needs only headers and a native C compiler.

```c
#include <linux/kvm.h>
#include <stddef.h>
#include <stdio.h>
#define L(T,F) printf(#T " size=%zu align=%zu " #F "=%zu\n", sizeof(struct T), _Alignof(struct T), offsetof(struct T,F))
#define R(X) printf(#X "=%#lx\n",(unsigned long)(X))
int main(void) {
    L(kvm_userspace_memory_region,userspace_addr);
    L(kvm_regs,rip);
    L(kvm_sregs,cr0);
    L(kvm_run,exit_reason);
    L(kvm_run,io.data_offset);
    R(KVM_GET_API_VERSION); R(KVM_CREATE_VM); R(KVM_CREATE_VCPU);
    R(KVM_GET_VCPU_MMAP_SIZE); R(KVM_SET_USER_MEMORY_REGION);
    R(KVM_GET_REGS); R(KVM_SET_REGS); R(KVM_GET_SREGS); R(KVM_SET_SREGS);
    R(KVM_CHECK_EXTENSION); R(KVM_RUN);
}
```

<!--docz:approach:end-->

<!--docz:environment:start-->
## Environment

| Component | Version / Value |
| --- | --- |
| Target | Linux x86_64 UAPI |

**Measured** with Debian GCC 14.2.0 and installed Linux UAPI headers reporting 6.12.122 in `linux/version.h`. This is a header version. It says nothing about the running kernel or available KVM extensions. Both Blood and `/dev/kvm` were absent from the original measurement environment.

**Repeated** on 2026-12-24 with GCC 16.2.0 and Linux UAPI headers reporting 7.2.0, taken from the glibc 2.44 development output in the Nix store. This host has no `/usr/include`. The two builds therefore used different header versions.

<!--docz:environment:end-->

<!--docz:findings:start-->
## Findings

```text
kvm_userspace_memory_region size=32 align=8 userspace_addr=24
kvm_regs size=144 align=8 rip=128
kvm_sregs size=312 align=8 cr0=224
kvm_run size=2352 align=8 exit_reason=8
kvm_run size=2352 align=8 io.data_offset=40
KVM_GET_API_VERSION=0xae00
KVM_CREATE_VM=0xae01
KVM_CREATE_VCPU=0xae41
KVM_GET_VCPU_MMAP_SIZE=0xae04
KVM_SET_USER_MEMORY_REGION=0x4020ae46
KVM_GET_REGS=0x8090ae81
KVM_SET_REGS=0x4090ae82
KVM_GET_SREGS=0x8138ae83
KVM_SET_SREGS=0x4138ae84
KVM_CHECK_EXTENSION=0xae03
KVM_RUN=0xae80
```

Input SHA-256 values for the two primary headers follow. For the real generator, pin the complete transitive header set.

```text
91a4e5c3d23a86900df80c0b3b837a1e18ce38aeca2a50ca86b313c1a8c32640  /usr/include/linux/kvm.h
e812e5d92a9fde76872400a07be9c2f24b8337406c48df6469aa9a0e6fc1cada  /usr/include/x86_64-linux-gnu/asm/kvm.h
```

The second build read these headers.

```text
daee7c0791e7b8766c5db9fb20a55b4b8be3fd4e40d6c55977bafd396c164ea8  linux/kvm.h
3cb456b89ca7ba816638275628a463b803d30f4f974a9331cf4f99f4a64abd91  asm/kvm.h
```

### Rows the first guest also needs

The probe above samples five fields. P05 and P07 consume more. These rows were added with the same `L` and `R` macros and run once on the second build only.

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

One compiler and one header set produced these. They are the starting list for P02, not verified constants.

### Guest fixture cross-check

The original review disassembled the proposed P07 instruction bytes with `objdump -D -b binary -mi8086 guest.bin`. The decoded instructions were:

```text
0: b0 42    mov $0x42,%al
2: e6 e9    out %al,$0xe9
4: f4       hlt
```

This confirms the intended 16-bit instruction encoding only. Observing the actual exit sequence requires P07.

<!--docz:findings:end-->

<!--docz:conclusion:start-->
## Conclusion

**Answer:** Yes. The two builds agree on every sampled row.

A second build with GCC 16.2.0 and UAPI 7.2.0 headers matched all five layout and eleven request rows from the 6.12.122 build. The hypothesis holds across two compilers and two header versions.

P02 should reproduce the sixteen original rows plus the rows listed under "Rows the first guest also needs". Blood round trips and a pinned transitive header set remain open and belong to P02.

<!--docz:conclusion:end-->

<!--docz:recommendation:start-->
## Recommendation

Compare against a fresh C build using the same target and headers as Blood. Key layout rows by structure **and field** so the two run rows survive parsing. Reject missing, duplicate or extra keys and compare integer values numerically. Extend to every consumed field and additional request. Include an intentional mismatch test.

The observed 2,352 bytes describe this C structure. Always query the live mapping size with `KVM_GET_VCPU_MMAP_SIZE`. The field at byte 40 contains an offset to the I/O payload. Byte 40 itself is not the payload location.

<!--docz:recommendation:end-->

<!--docz:references:start-->
## References

[IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [INV-0002](../investigation/0002-evaluate-blood-and-rust-vmm-precedents.md)

<!--docz:references:end-->
