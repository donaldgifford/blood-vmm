# ABI baseline • Local Linux x86_64 measurements

[Index](../README.md) · [P02 acceptance](04-phase-zero.md)

**Measured** with Debian GCC 14.2.0 and installed Linux UAPI headers reporting 6.12.122 in `linux/version.h`. This is a header version. It says nothing about the running kernel or available KVM extensions. Both Blood and `/dev/kvm` were absent from this workspace.

## Reproduce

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

## Observed stdout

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

## Use in P02

Compare against a fresh C build using the same target and headers as Blood. Key layout rows by structure **and field** so the two run rows survive parsing. Reject missing, duplicate or extra keys and compare integer values numerically. Extend to every consumed field and additional request. Include an intentional mismatch test.

The observed 2,352 bytes describe this C structure. Always query the live mapping size with `KVM_GET_VCPU_MMAP_SIZE`. The field at byte 40 contains an offset to the I/O payload. Byte 40 itself is not the payload location.

## Guest fixture cross-check

I also disassembled the proposed P07 instruction bytes with `objdump -D -b binary -mi8086 guest.bin`. The decoded instructions were:

```text
0: b0 42    mov $0x42,%al
2: e6 e9    out %al,$0xe9
4: f4       hlt
```

This confirms the intended 16-bit instruction encoding only. Observing the actual exit sequence requires P07.
