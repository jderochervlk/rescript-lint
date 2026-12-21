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
