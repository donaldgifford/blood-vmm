# P00 • Toolchain and two-runner baseline

Run `./run.sh`. It needs `blood` 0.0.21, a C compiler and `jq`.

`ws/` is a two-member workspace: `app` prints a string it gets from `helper`.
The runner copies it twice, builds each copy from an empty compiler database,
and expects the same test counts, output and binary hash from both, in the
development and release profiles.

Negative controls:

- A dependency named `missing` must fail `blood check`.
- An inverted assertion must fail `blood test`.
- A use of `helper` with no declared dependency must fail
  `tools/depcheck/depcheck.sh`. `blood check` accepts it, and the runner
  prints that as information.
- `app` copied out of the workspace must fail to find `helper`.
