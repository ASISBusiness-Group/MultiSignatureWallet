# Procedure 04 - Storage Integrity and Helper Compatibility

**Objective:** Prove that every implementation, helper, signing component and deployment artifact agrees on the wallet's storage layout and cannot corrupt authorization state.

**Risk addressed:** Slot collision, incorrect nonce reads, threshold corruption, owner-map mismatch, helper misuse and implementation drift.

## 1. Source baseline observations

The repository contains multiple related implementations with different storage conventions.

The main `MultiSignatureWallet.yul` source documents:
- `address()`: required-signature threshold;
- `address() + 1`: nonce;
- signer address as a storage key: owner marker.

The EIP-712 shim documents:
- slot 0: nonce;
- slot 1: required-signature threshold;
- signer address as a storage key: signer weight.

The Solidity helper `MultiSignatureWalletHelpers.sol` writes:
- slot 1 for required signatures;
- signer-address slots for weights;
- no matching update to the main implementation's `address()` threshold convention.

These layouts are not interchangeable. A helper must never be attached to a runtime unless exact slot compatibility has been demonstrated from compiled bytecode and tests.

## 2. Required properties

1. Publish one canonical storage-layout specification for each supported implementation.
2. Every helper must identify the exact implementation/version it supports.
3. Slot ownership and types must be documented and tested.
4. Nonce, threshold and owner state must not overlap.
5. Storage writes must be restricted to authorized, validated operations.
6. Upgrade or delegatecall paths must not reinterpret existing storage.
7. Constructor and runtime memory layouts must be tested against actual compiler output.
8. Any storage-layout change must trigger a full regression suite and independent review.

## 3. Test procedure

| ID | Test | Expected result |
|---|---|---|
| P4-T01 | Snapshot all relevant storage slots after initialization | Matches canonical layout |
| P4-T02 | Read nonce before and after successful execution | Correct monotonic increment |
| P4-T03 | Read threshold and owner markers | Exact expected values |
| P4-T04 | Apply each helper operation to its declared supported implementation | Correct fields change only |
| P4-T05 | Attempt to apply main-layout helper to shim and vice versa | Rejected or impossible by explicit version guard |
| P4-T06 | Change signer weight/add/remove signer where supported | No unintended slot mutation |
| P4-T07 | Fuzz storage-adjacent addresses and reserved slots | No collision or unauthorized write |
| P4-T08 | Compare Yul source assumptions with deployed runtime bytecode | Exact documented correspondence |
| P4-T09 | Verify compiler version, optimizer and bytecode reproducibility | Reproducible artifact |
| P4-T10 | Exercise delegatecall storage writes using adversarial fixture | Protected state remains intact or operation is blocked |
| P4-T11 | Run regression tests after any layout change | All prior invariants remain true |
| P4-T12 | Compare signing client, helper ABI and runtime calldata layout | Exact agreement |

## 4. Required artifacts

- Canonical storage-layout document per implementation.
- Compiler and build configuration.
- Runtime and creation bytecode hashes.
- ABI and calldata encoding specification.
- Storage snapshots from isolated tests.
- Helper-to-implementation compatibility matrix.
- Regression output and source commit references.

## 5. Required remediation criteria

Do not approve until the main implementation and every supported helper agree on one explicitly versioned storage contract. Remove, isolate or version-gate incompatible helpers. No production helper should be callable against an implementation for which storage compatibility is unproven.

**Disposition:** NOT RUN.  
**Approval:** WITHHELD pending storage snapshots, compatibility tests and independent review.
