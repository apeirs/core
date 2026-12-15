#!/usr/bin/env bash
# Use an isolated Linux host with no attached hardware. No external RPC endpoint.
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export PYTHONDONTWRITEBYTECODE=1
python3 "$src/verify.py"
python3 "$src/test_gate.py"
python3 "$src/test_guard.py"
cd "$work"
core=bitcoin-29.0-x86_64-linux-gnu.tar.gz
obtain() {
  if [[ -n ${AEGIS_CACHE:-} ]]; then
    cp "$AEGIS_CACHE/$1" "$1"
  else
    curl -fsSL --proto '=https' --proto-redir '=https' --retry 2 -o "$1" "$2"
  fi
  echo "$3  $1" | sha256sum -c -
}
obtain "$core" "https://bitcoincore.org/bin/bitcoin-core-29.0/$core" a681e4f6ce524c338a105f214613605bac6c33d58c31dc5135bbc02bc458bb6c
obtain T2.10.0 https://data.trezor.io/dev/firmware/releases/emulators-new/T2T1/trezor-emu-core-T2T1-v2.10.0 abe661791ad467b534c645e2d0508ee0b83c22012ce286cfdfb3005b8113e27a
tar -xzf "$core" bitcoin-29.0/bin/bitcoind bitcoin-29.0/bin/bitcoin-cli
chmod 700 T2.10.0
export EMULATOR="$work/T2.10.0" PATH="$work/bitcoin-29.0/bin:$PATH" HOME="$work"
python3 "$src/run.py"
if [[ -n ${AEGIS_OUTPUT:-} ]]; then
  (set -C; cat capture.json > "$AEGIS_OUTPUT")
fi
