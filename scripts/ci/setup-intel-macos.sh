#!/usr/bin/env bash
set -euo pipefail

# Keep the same Opam release signer as ocaml/setup-ocaml. Verify the pinned
# binary before putting it on PATH; never import keys into the runner's keyring.
version=2.6.1
digest=c5bb19c813ae9a4317b5ff2845ba52a51c96648c08faa0ecc14900fb61b198c7
signer=92C526AE50DF39470EB2911BED4CF1CA67CBAA92
url="https://github.com/ocaml/opam/releases/download/$version/opam-$version-x86_64-macos"
tools=$(mktemp -d "$RUNNER_TEMP/opam-tools.XXXXXXXX")
(
  cd "$tools"
  curl -fsSL --retry 3 "$url" -o opam
  printf '%s  opam\n' "$digest" | shasum -a 256 -c -
  curl -fsSL --retry 3 "$url.sig" -o opam.sig
  curl -fsSL --retry 3 https://opam.ocaml.org/opam-dev-pubkey.pgp -o opam-dev.pgp
  mkdir -m 700 gnupg
  gpg --homedir ./gnupg --batch --import opam-dev.pgp
  gpg --homedir ./gnupg --batch --status-fd 1 --verify opam.sig opam |
    awk -v signer="$signer" '$2 == "VALIDSIG" && $NF == signer { valid = 1 } END { exit !valid }'
  chmod +x opam
)

export PATH="$tools:$PATH"
export OPAMROOT="$RUNNER_TEMP/opam-root" OPAMYES=1 OPAMEXTERNALSOLVER=builtin-0install
echo "$tools" >> "$GITHUB_PATH"
printf 'OPAMROOT=%s\nOPAMYES=1\nOPAMEXTERNALSOLVER=%s\n' "$OPAMROOT" "$OPAMEXTERNALSOLVER" >> "$GITHUB_ENV"
opam init --bare --no-setup default https://opam.ocaml.org
opam switch create . --packages="ocaml-base-compiler.$OCAML_COMPILER" --no-install
opam pin add --no-action rescript_linter.dev .
test "$(opam exec -- ocamlc -version)" = "$OCAML_COMPILER"
opam config report
