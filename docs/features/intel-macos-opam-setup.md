# Intel macOS Opam setup

Created: 2026-12-21
Last updated: 2026-12-21
Status: Implemented; hosted validation pending
Issue: [PR #67](https://github.com/jderochervlk/rescript-lint/pull/67)

## Purpose and usage

The [native package workflow](../../.github/workflows/npm.yml) runs
[`setup-intel-macos.sh`](../../scripts/ci/setup-intel-macos.sh) from the
trusted control checkout only on `darwin-x64`. The other targets retain
`ocaml/setup-ocaml` and its [failure observer](opam-discovery-diagnostics.md).
The workflow uses the same compiler version for both paths.

The Intel runner builds Homebrew packages from source. Installing Darcs and
Mercurial as part of `setup-ocaml` failed while linking Python and running
pip, even though neither VCS is needed to build this repository.

## Design and boundaries

The script downloads the official x86-64 macOS Opam release, checks its
SHA-256 and verifies its detached signature against the Opam team's primary
key fingerprint in an isolated keyring. Only then does it make Opam executable
and expose it to subsequent steps. To update, verify the new release and
adjust the version and digest together; check any signing key change
independently against the [upstream release](https://github.com/ocaml/opam/releases).

Intel jobs use a fresh runner-local Opam root and a local switch rather than
the action cache. The bootstrap pins the source checkout's project and leaves
dependency installation, native tests, source rebuild and package verification
to the common steps. No staging or publication permissions are needed.

## Validation

On Linux x64, `bash -n scripts/ci/setup-intel-macos.sh` passed. A harness
ran the script with the real macOS download and a recording stand-in for the
Opam commands. A corrupted binary, invalid signature and unexpected fingerprint
each failed before PATH was exported. `node --test scripts/ci/opam-discovery.test.mjs test/npm/alpha-staging-workflow.test.mjs`
passed 14 tests. `make check` passed after `opam exec -- dune clean` removed
stale typed artifacts from a branch change. `opam exec -- dune build --profile release @install`,
`npm run prepare:licenses`, `npm test` (111 passing), `npm run test:rebuild`,
`npm run pack:native` and `npm run test:package` all passed locally. Only
the hosted Intel job can validate execution of the macOS binary and the
full runner environment. See [PR checks](https://github.com/jderochervlk/rescript-lint/pull/67/checks).

## Historical planning record

Original plan, created and last updated 2026-12-21. The following describes
intent before implementation, not the current validation status.

````markdown
# Set up Opam on Intel macOS without Homebrew VCS clients

Created: 2026-12-21
Last updated: 2026-12-21
Status: Planned
Issue: [PR #67](https://github.com/jderochervlk/rescript-lint/pull/67)
Feature documentation: pending

## Problem and intended outcome

Both [PR #67](https://github.com/jderochervlk/rescript-lint/actions/runs/50666965912/job/156342256428)
and [main](https://github.com/jderochervlk/rescript-lint/actions/runs/50563699487/job/156019833461)
failed before compiling project code. On `macos-15-intel`, `setup-ocaml`
verified Opam, then ran `brew install darcs mercurial`. Homebrew failed to
link Python 3.15 and could not find pip, including after its retry. Restore
the required `darwin-x64` build without making optional VCS clients a gate.

## Scope and non-goals

Change only the Intel macOS setup path of the shared package workflow.
Keep all five targets, OCaml 5.5.0, sandboxing, signature verification,
permissions, release controls, dependency installation and package gates.
Do not skip failed checks, alter Homebrew files or change the React fix.

## Approach and decisions

The pinned action provides no flag to omit Homebrew on hosted macOS.
Use the same official Opam 2.6.1 Intel binary with a pinned digest and
verify its signature against the same release-team fingerprint. Use a fresh
local switch on this target, trading action cache reuse for avoiding the
broken package install. This repository uses HTTPS and Git, not Darcs or Hg.

## Implementation steps

- [ ] Select the direct bootstrap only for `darwin-x64`; keep the existing
  action and its discovery observer for the other four targets.
- [ ] Verify the artifact before execution; initialize a bare root, create
  the local switch, pin the project and share the remaining job steps.
- [ ] Document maintenance, checks and the hosted result.

## Validation

Verify the actual signed asset, test failure before execution on invalid
input, check the workflow routing, run `make check` and local npm gates,
then check the hosted matrix on the updated PR. Linux checks cannot verify
the Intel macOS executable or its runner.

## Open questions and remaining work

Retire the exception when the upstream action supports setup without those
clients on hosted Intel macOS. No merge or release is part of this change.
````
