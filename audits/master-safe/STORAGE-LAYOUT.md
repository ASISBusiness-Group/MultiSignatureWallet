# ASISMasterSafe Storage Layout Evidence

**Source:** `src/ASISMasterSafe.sol`  
**Compiler:** Solidity 0.8.24  
**Build profile:** optimizer enabled, 200 runs, via-IR enabled, Paris EVM  
**Evidence run:** GitHub Actions run 49246725872  
**Status:** BUILD-REPORTED LAYOUT; independent bytecode/storage review pending

The CI command `forge inspect ASISMasterSafe storage-layout` reported:

| Variable | Type | Slot | Offset | Bytes |
|---|---|---:|---:|---:|
| `_owners` | `address[12]` | 0 | 0 | 384 |
| `_isOwner` | `mapping(address => bool)` | 12 | 0 | 32 |
| `nonce` | `uint256` | 13 | 0 | 32 |
| `_entered` | `bool` | 14 | 0 | 1 |

Constants do not occupy storage slots.

## Compatibility conclusion

- The candidate does not import, inherit or link `MultiSignatureWalletHelpers.sol`.
- The historical Yul main implementation, EIP-712 shim and legacy helper have differing storage conventions and are not compatible by assumption.
- No helper or delegatecall mutation surface is included in this candidate.
- Any future helper, upgrade, proxy, module or delegatecall feature requires a new compatibility review and full regression run.

This output is compiler/build evidence, not proof of deployed storage or independent formal verification.
