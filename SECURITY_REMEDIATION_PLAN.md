# Security Remediation Plan: Primary Yul Wallet

## Scope and release gate

This workstream hardens `MultiSignatureWallet.yul` as the primary implementation. The existing `master` branch is not modified. Work is isolated on `security/harden-main-yul-baseline`.

The repository README describes the wallet as experimental and unaudited. This plan does not change that status. No production deployment, key use, transaction signing, or asset movement is authorized by this document.

## Baseline inspected

Repository: `ASISBusiness-Group/MultiSignatureWallet`  
Default branch: `master`  
Primary source: `MultiSignatureWallet.yul`  
Related source reviewed: `Reference.sol`, `MultiSignatureWalletHelpers.sol`, `MultiSignatureWallet_EIP712Shim.yul`, `MultiSignatureWallet_EthSign.yul`, `scripts/wallet-signed-type-data.js`, `scripts/hash-creation.js`, `tests/test.Basics.sol`, `tests/config.js`, `package.json`.

Relevant observed blob identifiers at inspection:
- `README.md`: `a990074b5ffea02c10b76dae46edd60c90421842`
- `MultiSignatureWallet.yul`: `0f1ec7559ca782a6dda527a1d845db999bfe9f79`
- `MultiSignatureWallet_EIP712Shim.yul`: `d4c94f66602988827597b645ef9d4d3ba62357a7`
- `MultiSignatureWallet_EthSign.yul`: `abd1f69960376e706611de3fd9169141c19d690b`
- `MultiSignatureWalletHelpers.sol`: `7bcd58694193fca1201d98a383750f2fb857d926`
- `scripts/wallet-signed-type-data.js`: `1ff127a9b36a559c700b61328873b4fdc8464a58`
- `scripts/hash-creation.js`: `10762d36e7b9110ea464bf48d881e5dcabb25dd5`
- `tests/config.js`: `a623ba9e22e18ec0a61ba9284d1f19e671316bbd`
- `tests/test.Basics.sol`: `de562602c51b4849cd38fab0c5d7a1601279c059`

Base commit observed for `master`: `7c0acdf26a5be900e4b59e3ee1436e19356793e8` (2023-04-30).\n\nThe main Yul source documents this storage layout:
- `address()`: required signature threshold
- `address() + 1`: transaction nonce
- signer address: signer-address authorization mapping

The main Yul source constructs a fixed EIP-712 digest using a constant domain separator. Its documented domain is `EIP712Domain(string name,string version,uint256 chainId)` with chain ID 1. The main signed `Execute` structure contains nonce, destination, gas limit, and data; it does not include the wallet's verifying-contract address.

## Source-level findings requiring remediation

### F-001 — Cross-wallet signature replay protection is incomplete
**Severity: High — source-level finding; exploitability must be demonstrated in tests.**

The primary `MultiSignatureWallet.yul` digest does not bind the signed message to `address()` (the wallet contract address). Two deployments using the same domain, nonce, and transaction fields may therefore accept the same signature set if their signer configuration overlaps.

**Required correction:** use an EIP-712 domain that binds both the actual chain ID and the verifying wallet address, and make the off-chain signing helper produce exactly the same digest. The typed-data domain and type hashes must be independently calculated and checked against test vectors.

### F-002 — Chain domain is hard-coded to Ethereum mainnet
**Severity: High — source-level finding.**

The primary implementation embeds a fixed domain separator documented for chain ID 1. This does not dynamically bind signatures to the chain where the wallet executes.

**Required correction:** bind the digest to the deployment chain ID. If the chosen Yul compiler/EVM target cannot safely obtain `chainid()`, fail closed or use an explicitly documented immutable deployment parameter. Do not silently accept a caller-supplied chain ID.

### F-003 — Constructor invariants are not enforced
**Severity: High — source-level finding.**

The constructor stores the supplied threshold and signer mapping but does not visibly reject a zero threshold, a threshold greater than the number of unique valid signers, zero-address signers, or duplicate signers.

A zero threshold is especially important: the runtime signature loop is bounded by the stored threshold. If the threshold is zero, the loop can be skipped.

**Required correction:** reject invalid constructor arguments and verify the threshold is within `1..uniqueSignerCount`. The exact rule for duplicate signers and zero addresses must be enforced before deployment.

### F-004 — Delegatecall is a powerful authorization boundary
**Severity: High impact design risk; not automatically a defect.**

The primary wallet intentionally executes signed destination code using `delegatecall`. This gives the destination code access to the wallet's storage context. The signer threshold is therefore also the approval boundary for arbitrary wallet-context code.

**Required correction:** document this explicitly, add adversarial tests for storage-slot clobbering and unauthorized calls, and decide whether the production design requires a target allowlist or a narrower call model. Do not claim a target allowlist exists unless implemented.

### F-005 — Helper storage layout is not compatible with the primary Yul wallet
**Severity: High integration risk.**

`MultiSignatureWalletHelpers.sol` writes threshold to slot 1 and signer weights to slots keyed by signer address. The primary `MultiSignatureWallet.yul` documents threshold at `address()` and nonce at `address() + 1`. The helper's slot assumptions align more closely with the weighted shim, not the primary wallet.

**Required correction:** do not use this helper with the primary Yul implementation. Either remove it from the primary deployment path or create a separately reviewed helper with an explicitly matched storage layout and authorization checks.

### F-006 — Signature canonicalization and input bounds need explicit tests
**Severity: Medium — verification gap.**

The primary implementation relies on `ecrecover`, recovered-address ordering, and calldata-derived memory offsets. The current visible test source does not establish comprehensive malformed-input, high-s, invalid-v, truncated-array, or oversized-calldata behavior.

**Required correction:** add negative tests for malformed signatures, duplicate/out-of-order signers, invalid recovery values, truncated calldata, incorrect signature counts, and boundary-sized dynamic data. Enforce canonical low-s signatures if required by the chosen signature policy.

## Important distinction about existing helper scripts

`scripts/hash-creation.js` includes a `verifyingContract` field in a separate Execute type-hash experiment. That script is not the primary signing implementation. `scripts/wallet-signed-type-data.js` still describes the older domain without a verifying-contract field. The production-facing off-chain signing format must be unified with the primary contract's final format.

## Implementation sequence

1. Pin the exact base commit and compiler/EVM versions.
2. Add a reproducible build and test harness for the existing primary Yul artifact before changing its bytecode.
3. Add failing regression tests for F-001 through F-006.
4. Implement the smallest source changes that satisfy the tests while preserving the documented ABI where feasible.
5. Update the typed-data signing helper and publish fixed test vectors.
6. Rebuild bytecode and compare deployment/runtime byte lengths and gas costs; size optimization is subordinate to correctness.
7. Run all tests, static checks, and independent review. Record exact commands, tool versions, commit SHA, exit codes, and logs.
8. Keep production authorization withheld until all required gates pass.

## Required regression test matrix

| ID | Test | Expected result |
|---|---|---|
| T-001 | Correct threshold and authorized signers | Execution succeeds |
| T-002 | Threshold is zero at deployment | Deployment reverts |
| T-003 | Threshold exceeds unique signer count | Deployment reverts |
| T-004 | Zero address signer | Deployment reverts |
| T-005 | Duplicate signer in constructor | Deployment reverts |
| T-006 | Same signature submitted to a second wallet | Rejected |
| T-007 | Signature from another chain domain | Rejected |
| T-008 | Wrong nonce | Rejected |
| T-009 | Duplicate signer signature | Rejected |
| T-010 | Signers supplied out of required order | Rejected |
| T-011 | Invalid `v/r/s` or malformed signature | Rejected |
| T-012 | High-s signature under canonical policy | Rejected |
| T-013 | Truncated or malformed dynamic calldata | Rejected without unintended execution |
| T-014 | Unauthorized caller submits insufficient signatures | Rejected |
| T-015 | Authorized delegatecall attempts to overwrite wallet control slots | Behavior matches explicit policy; no silent authorization bypass |
| T-016 | Delegatecall target reverts | Entire operation, including nonce update, reverts |
| T-017 | Successful execution | Nonce increments exactly once |
| T-018 | Replayed transaction | Rejected |

## Evidence labels

- **OBSERVED:** directly present in fetched source or repository metadata.
- **INFERRED:** follows from source-level control flow but needs a test to establish runtime behavior.
- **VERIFIED:** demonstrated by a reproducible test or independent verification artifact tied to a commit.
- **NOT PERFORMED:** build, runtime tests, fuzzing, formal verification, deployment, and independent audit until corresponding evidence is attached.

## Release gate

Production authorization remains **WITHHELD**. This branch is a remediation workstream, not an audit certificate or deployment approval.
