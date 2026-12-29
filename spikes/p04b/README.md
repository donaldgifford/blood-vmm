# P04b • Ownership across packages

Run `./run.sh`. It needs `blood` 0.0.26 and `jq`. It makes no system calls.

P04 ended with the VM owning its RAM, because a lease held apart from its VM
could be misused. This spike asks whether Blood's borrowing can keep the
owners apart safely. `ws/` has three packages: `kvm` exports the owners,
`mem` adds guest addressing without `kvm` depending on it, and `app` is the
caller.

| Variant | Who owns the RAM | How the tie is enforced |
| --- | --- | --- |
| A1 | The caller | A `Slot` borrows its VM and its RAM |
| A2 | The caller | A `Pin` borrows its RAM. After a failed removal it can end only with proof the VM is closed |
| B | The VM | The VM lends a view, and `mem` wraps it |
| C | A layer, for one `provide` | Code underneath calls a service and never holds the guest |
| C2 | A layer | The layer holds RAM, VM and a pin that borrows both |
| D | The caller | A worker thread borrows a sealed span inside the mapping |
| E | A layer | One reservation borrows the whole RAM range. Slots inside it are plugged while the machine runs |

`refused/` holds one misuse per file. `run.sh` appends each to the `app`
package and expects the diagnostic listed in the script.

The owners here are stand-ins. `Ram` holds two numbers and maps nothing, and
a `Vm` is a number. P03 covers real mappings and P04 covers the host ledger.
