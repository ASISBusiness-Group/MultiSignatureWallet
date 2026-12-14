# ASISBUSINESS Master Safe - Four-Procedure Audit Pack

**Target repository:** ASISBusiness-Group/MultiSignatureWallet  
**Review branch:** audit/four-procedure-master-safe  
**Target policy:** Ethereum master Safe, 12 owner addresses, threshold 7  
**Deployment:** Prohibited during this audit preparation  
**Status:** CANDIDATE IMPLEMENTED; 23 AUTOMATED TESTS PASS; FULL AUDIT AND INDEPENDENT REVIEW PENDING

## Purpose

This package defines four auditable procedures for deciding whether this repository's wallet implementation is suitable for further evaluation as the basis of an ASISBUSINESS master-wallet system.

It does not certify the existing contract, prove any deployed Safe configuration, or authorize deployment. The 7-of-12 policy is a target acceptance requirement, not a claim that the current Yul wallet already enforces it.

## Four mandatory procedures

1. [Cryptographic integrity and replay protection](PROCEDURE-01-EIP712-REPLAY.md)
2. [Signer authorization and threshold invariants](PROCEDURE-02-SIGNER-AUTHORIZATION.md)
3. [Execution authority and delegatecall safety](PROCEDURE-03-EXECUTION-SECURITY.md)
4. [Storage layout and helper compatibility](PROCEDURE-04-STORAGE-INTEGRITY.md)

## Repository baseline observations

The source review of the existing `master` branch identified these matters for formal testing:

- The main Yul implementation uses a precomputed EIP-712 domain separator. Its source comments describe a domain containing name, version and chain ID, but the runtime does not dynamically derive a domain that includes the verifying wallet address.
- The main implementation stores the threshold at `address()`, the nonce at `address() + 1`, and owner markers at signer-address storage keys.
- The constructor loop shown in the main Yul source does not visibly enforce the full set of required invariants: nonzero owners, uniqueness, threshold greater than zero, and threshold no greater than the number of unique owners.
- Execution uses `delegatecall` to the supplied destination. This is a high-impact authority boundary and requires an explicit policy and adversarial tests.
- `MultiSignatureWalletHelpers.sol` assumes a different storage convention (slot 1 for threshold and signer-address slots for weights). The main Yul implementation and the EIP-712 shim have different layouts. Compatibility must not be assumed.
- The README describes the wallet as experimental and unaudited.
- The existing package uses an old `testeth` test setup and Solidity 0.5-era dependencies. A maintained, reproducible test harness and pinned compiler/toolchain are required before test results can be relied upon.

These are source-review observations, not a completed exploit assessment. Every finding must be confirmed or closed with reproducible evidence.

## Required evidence for each procedure

Each procedure must produce:
- exact source commit SHA and file hashes;
- compiler version, build settings and dependency lockfile;
- test command and unedited test output;
- positive, negative, boundary and adversarial test cases;
- failing-case reproduction and remediation reference;
- independent reviewer identity and dated review record;
- evidence artifact hashes and a signed final disposition.

## Gate rule

The master-wallet readiness gate is conjunctive:

`P1 = PASS AND P2 = PASS AND P3 = PASS AND P4 = PASS`

A missing test, inconclusive result, unsupported assumption, unreviewed critical/high finding, or missing evidence is **NOT PASS**. No deployment is permitted by this package.

## Out of scope

- No private keys, seed phrases or recovery phrases.
- No signing or broadcasting transactions.
- No deployment, upgrade or contract interaction.
- No changes to `master`.
- No claim that any owner address has been identity-verified.
- No claim that the existing GoddessJDSSK Safe is suitable as a master Safe until its live on-chain state is independently verified.

## Execution order

1. Freeze and hash the baseline source.
2. Establish a reproducible compiler and test environment.
3. Execute Procedures 1-4 against the actual candidate implementation.
4. Remediate findings and rerun all affected tests.
5. Obtain independent review.
6. Publish an evidence-backed gate decision.
7. Seek separate explicit authorization before any deployment activity.
