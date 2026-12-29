# P07 • First real guest

Run `./run.sh`. It needs `blood` 0.0.26, a C compiler, the Linux UAPI headers
and read-write access to `/dev/kvm`. Without KVM it reports BLOCKED.

`reference.c` and the Blood program in
[`../p06/ws/guest`](../p06/ws/guest/) do the same thing:

1. Create a VM, reserve the TSS pages, register 64 KiB of zeroed RAM at
   guest physical zero and create one vCPU.
2. Map the run page at the length the kernel reports. Keep the reset state
   except for a zero CS base and selector. Set RIP to `0x1000`.
3. Run `B0 42 E6 E9 F4`: load `0x42`, write it to port `0xe9`, halt.
4. Expect a port output exit, then a halt.
5. Tear down: run page and vCPU, slot, VM, RAM, KVM.

The Blood program calls libc directly and decodes each exit with the P06
parser over the real run page. `run.sh` compares the two traces 100 times in
each profile, with five seconds allowed per run. A reference built with a
different payload byte must not match.

The Blood program holds descriptors as plain numbers and does not release
them when a step fails. P04 covers owners and P11 covers failure paths.
