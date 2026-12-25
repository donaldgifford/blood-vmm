# P05 • Live KVM control path

Run `./run.sh`. It needs `blood` 0.0.21 and a C compiler with Linux UAPI
headers. Without a readable and writable `/dev/kvm` it runs the two error
cases and reports BLOCKED.

`lib.blood` opens `/dev/kvm` with close-on-exec, reads the API version, three
capabilities and the run mapping size, and creates a VM. `reference.c` does
the same in C. The runner requires identical output from C, Blood
development and Blood release.

Two cases from IMPL-0001 are not covered yet: simulated access denial and a
synthetic wrong API version. Both need the scripted host from P04.
