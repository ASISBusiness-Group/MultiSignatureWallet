# Procedure 01 - Cryptographic Integrity and Replay Protection

**Objective:** Prove that a transaction signature is valid only for the intended wallet, chain, nonce and exact transaction payload.

**Risk addressed:** Cross-chain replay, cross-wallet replay, nonce reuse, ambiguous encoding, malformed signatures and signature malleability.

## 1. Scope

Review every signing and hashing path used by:
- `MultiSignatureWallet.yul`
- `MultiSignatureWallet_EIP712Shim.yul`
- `MultiSignatureWallet_EthSign.yul`
- `scripts/wallet-signed-type-data.js`
- `scripts/hash-creation.js`
- `scripts/hash-creation-2.js`
- any production signing client or relayer added to the candidate.

Do not treat the EthSign variant as equivalent to EIP-712. Test it separately if it remains supported.

## 2. Required properties

1. The EIP-712 domain must bind the chain ID and verifying contract address. Name and version must be explicit and stable.
2. The signed struct must bind nonce, destination, value if applicable, gas limit if applicable, calldata hash, and every other field that can change execution semantics.
3. Hash construction in the contract and signing client must be byte-for-byte equivalent.
4. Each wallet must maintain an independent monotonic nonce.
5. A successful execution must consume the nonce exactly once. A reverted execution must follow the documented atomicity policy.
6. Signatures must be validated with strict encoding and canonical ECDSA rules, including valid `v`, nonzero `r/s`, and low-`s` enforcement where applicable.
7. Recovered signers must be unique and satisfy the required signer authorization policy.
8. A signature intended for one chain or wallet must not authorize execution on another.

## 3. Test procedure

| ID | Test | Expected result |
|---|---|---|
| P1-T01 | Valid typed-data signature for the candidate wallet and chain | Accepted |
| P1-T02 | Same signature submitted to a second wallet with identical nonce | Rejected |
| P1-T03 | Same signature submitted on a different chain ID | Rejected |
| P1-T04 | Reuse a signature after successful execution | Rejected |
| P1-T05 | Modify destination only | Rejected |
| P1-T06 | Modify calldata only | Rejected |
| P1-T07 | Modify value or gas limit where those fields are supported | Rejected |
| P1-T08 | Change nonce by one | Rejected |
| P1-T09 | Invalid `v`, zero `r`, zero `s`, high-`s`, truncated and oversized signatures | Rejected safely |
| P1-T10 | Signature array with duplicate recovered signer | Rejected |
| P1-T11 | Compare on-chain digest with independently implemented reference digest | Exact match |
| P1-T12 | Verify nonce behavior when downstream execution reverts | Matches documented atomicity; no partial state change |

## 4. Independent oracle

Implement the reference digest independently from the production signing module. Use a maintained EIP-712 implementation and a separately written test oracle. Do not copy the production hash function into the test and call that independent verification.

Capture:
- domain separator;
- struct hash;
- final digest;
- chain ID;
- verifying contract;
- nonce;
- destination and payload hash;
- signer address recovered by the independent oracle.

## 5. Required remediation criteria

Do not approve until the candidate binds chain ID and verifying contract in the actual domain, all signed execution fields are bound, nonce behavior is proven, and all negative replay tests pass.

A hard-coded mainnet domain separator is not sufficient for a multi-chain system. The current source must be changed or conclusively shown to derive equivalent safe domain separation at runtime.

## 6. Evidence

Store raw test output, source commit SHA, compiler metadata, reference digest vectors, failing reproductions and remediation commit references under the audit evidence directory.

**Disposition:** NOT RUN.  
**Approval:** WITHHELD pending reproducible test results and independent review.
