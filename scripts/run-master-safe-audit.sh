#!/usr/bin/env bash
set -euo pipefail

echo "ASISBUSINESS MASTER SAFE - FOUR PROCEDURE AUDIT"
echo "Deployment is disabled. Tests use a local ephemeral EVM only."

command -v forge >/dev/null 2>&1 || {
  echo "ERROR: Foundry (forge) is required." >&2
  exit 127
}

forge --version
if ! forge fmt --check; then
  echo "WARNING: formatting differences detected; build and tests will still run."
fi
forge build --sizes
forge inspect ASISMasterSafe storage-layout
forge test --match-contract ASISMasterSafeTest -vvv

echo "P1-P4 TEST COMMANDS COMPLETED."
echo "This is automated regression evidence, NOT an independent security audit."
