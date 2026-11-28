# Implementation Gate and Expanded Security Test Specification

## Purpose

This document converts the preliminary four-protocol audit into an ordered engineering plan. It does not claim that the proposed changes have been implemented or tested.

Target: `MultiSignatureWallet.yul` on branch `security/harden-main-yul-baseline`.

Baseline:
- Commit: `7c0acdf26a5be900e4b59e3ee1436e19356793e8`
- Primary Yul blob: `0f1ec7559ca782a6dda527a1d845db999bfe9f79`
- Existing audit: `FOUR_PROTOCOL_PREPRODUCTION_AUDIT.md`

## New finding from the implementation-readiness pass

### P4-F05 — Hard-coded constructor code offset (HIGH build-provenance risk)

The primary Yul constructor uses:

```yul
codecopy(0, 311, codesize())
```

The literal `311` is a compiler-output/layout assumption: constructor arguments are expected to begin at byte offset 311 in the creation code. A compiler version, optimizer setting, source edit, or object-layout change that changes the generated creation-code prefix can cause the constructor to copy the wrong bytes and decode the wrong threshold/signer array.

This is a source-level build-coupling observation. It has not been demonstrated with a second compiler output.

**Required remediation:**
1. Recover the exact historical compiler binary and settings if possible.
2. Compile the unchanged baseline and compare the result to the repository's published 311-byte bytecode and the constructor's expected argument boundary.
3. Add a build assertion that the constructor argument boundary equals the expected offset for the exact compiled artifact.
4. Prefer a robust object-layout-derived offset (for example, a named data/object offset) if the source can be safely redesigned without changing semantics unexpectedly.
5. Make any offset change part of a tested bytecode migration, not a cosmetic edit.

Do not simply replace `311` with a guessed constant.

## Compiler discovery: evidence and decision

The repository's `package-lock.json` pins the direct npm `solc` package at 0.5.8 and `testeth` at 0.1.4. The `testeth` dependency tree includes a nested `solc` 0.5.3 and `ethereumjs-vm` 2.5.1. This does not prove which compiler binary originally produced the published bytecode.

The official Solidity 0.5.8 documentation confirms that standalone Yul/object notation is supported through the native command-line compiler's `--strict-assembly` mode. It also warns that Yul was actively developing and that bytecode generation was implemented for the EVM 1.0 target. This establishes a plausible historical compiler family, not the exact compiler/settings for this repository.

The compiler's own 0.5.16 known-bugs page lists Yul optimizer issues for specific optimizer/loop conditions. The current primary source contains no `break` or `continue` statements, so that specific issue is not presently shown to match this source. Nevertheless, compiler version, optimizer enabled/disabled state, optimizer sequence, and EVM target must be recorded and tested rather than assumed.

**Build decision:** do not select a new compiler by convenience. Establish a baseline reproduction first. Only after that should a separately reviewed compiler upgrade be considered.

## Build pipeline acceptance contract

A build pipeline is accepted only when all of the following are captured:

1. Native compiler executable identity and version output.
2. SHA-256 of the compiler executable or verified release artifact.
3. Exact compiler arguments and optimizer settings.
4. Explicit EVM target.
5. Source commit SHA and source blob SHA.
6. Creation bytecode and runtime bytecode as separate artifacts.
7. Byte lengths and SHA-256 hashes of both bytecode artifacts.
8. Constructor-argument boundary assertion for the hard-coded `311` assumption.
9. A reproducible second build with byte-for-byte identical output.
10. A test harness that deploys the generated creation bytecode, not a manually maintained stale literal.

The npm `solc` package and the native `solc` executable must not be treated as interchangeable without an observed compatibility check. A package lockfile pins package dependencies; it does not by itself pin a native compiler binary or establish source-to-bytecode provenance.

## Expanded regression test specification

Every test below must run against bytecode freshly generated from the exact Yul source under test. The harness must record test ID, commit SHA, compiler identity, deployed bytecode hash, command, exit code, and raw log.

### Constructor and signer-set invariants

| Test ID | Scenario | Required result |
|---|---|---|
| CT-001 | Threshold is zero | Deployment reverts |
| CT-002 | Threshold is greater than unique signer count | Deployment reverts |
| CT-003 | Empty signer list | Deployment reverts |
| CT-004 | Zero-address signer | Deployment reverts |
| CT-005 | Duplicate signer address | Deployment reverts |
| CT-006 | Signer equals the wallet's own address | Deployment reverts |
| CT-007 | Signer equals wallet address plus one | Deployment reverts |
| CT-008 | Malformed constructor array offset | Deployment reverts |
| CT-009 | Truncated constructor arguments | Deployment reverts |
| CT-010 | Valid threshold and unique signer list | Deployment succeeds and storage matches the declared policy |

### Signature and EIP-712 integrity

| Test ID | Scenario | Required result |
|---|---|---|
| SG-001 | Valid threshold-sized signer set | Execution authorized |
| SG-002 | One fewer valid signatures than threshold | Revert |
| SG-003 | One unauthorized signer | Revert |
| SG-004 | Duplicate recovered signer | Revert |
| SG-005 | Signers submitted out of ascending address order | Revert |
| SG-006 | Invalid `v` | Revert |
| SG-007 | Zero or out-of-range `r` | Revert |
| SG-008 | Zero or out-of-range `s` | Revert |
| SG-009 | High-`s` signature | Revert if low-`s` is adopted as the canonical policy |
| SG-010 | Signature replayed against a second wallet | Revert |
| SG-011 | Signature replayed on a different chain ID | Revert |
| SG-012 | Signature with stale nonce | Revert |
| SG-013 | Off-chain and on-chain digest vectors | Exact digest equality |
| SG-014 | Legacy digest presented to upgraded implementation | Revert; no legacy fallback |

### Calldata and execution integrity

| Test ID | Scenario | Required result |
|---|---|---|
| EX-001 | Calldata shorter than the fixed ABI head | Revert without unintended execution |
| EX-002 | Malformed bytes offset | Revert |
| EX-003 | Malformed signatures offset | Revert |
| EX-004 | Truncated dynamic bytes body | Revert |
| EX-005 | Truncated signature words | Revert |
| EX-006 | Signature offset overlaps unrelated calldata | Revert unless the exact canonical ABI layout is satisfied |
| EX-007 | Very large declared bytes length with insufficient calldata | Revert |
| EX-008 | Valid transaction and successful delegatecall | Nonce increments exactly once |
| EX-009 | Delegatecall target reverts | Entire transaction reverts and nonce remains unchanged |
| EX-010 | Delegatecall target attempts to overwrite threshold slot | Behavior matches explicitly approved execution policy |
| EX-011 | Delegatecall target attempts to overwrite nonce slot | Behavior matches explicitly approved execution policy |
| EX-012 | Delegatecall target attempts to overwrite signer slots | Behavior matches explicitly approved execution policy |
| EX-013 | Delegatecall target attempts nested/reentrant execution | No authorization or nonce bypass |
| EX-014 | Target returns data or no data | Wallet behavior is deterministic and documented |

### Cross-component and release integrity

| Test ID | Scenario | Required result |
|---|---|---|
| CI-001 | Build from clean checkout | Succeeds with pinned toolchain |
| CI-002 | Repeat build | Byte-for-byte identical artifacts |
| CI-003 | Change source without regenerating test artifact | CI fails |
| CI-004 | Change compiler or optimizer setting | Build identity changes and review gate triggers |
| CI-005 | Deploy generated creation bytecode | Deployed runtime hash equals build manifest |
| CI-006 | Primary implementation linked with weighted helper | Rejected unless a separately reviewed compatibility layer exists |
| CI-007 | Artifact/log commit binding | Every result names the exact source commit and run identifier |

## Required engineering order

### Gate A — Establish provenance
- Freeze baseline source.
- Recover or identify historical native compiler and settings.
- Reproduce the published creation/runtime bytecode or document the mismatch.
- Prove the `311` constructor boundary.
- Make the test harness deploy freshly compiled output.

**No runtime contract changes before Gate A is accepted.**

### Gate B — Add tests before fixes
- Implement the constructor, signature, calldata, replay, delegatecall, and storage tests above.
- Demonstrate that tests fail against the baseline where a defect is expected.
- Keep all test outcomes tied to the baseline commit and generated bytecode hash.

### Gate C — Implement minimal security changes
- Constructor validation and reserved-slot rejection.
- Wallet and chain domain separation.
- Canonical signature handling.
- Explicit execution authority policy.
- Storage/helper separation.
- ABI and calldata bounds checks.

Each change must be a small, separately reviewable commit with an accompanying regression test.

### Gate D — Independent verification
- Unit and adversarial runtime tests.
- Fuzzing of constructor and calldata decoders.
- Invariant/property tests for threshold, signer membership, nonce, and execution.
- Static analysis suitable for low-level EVM code.
- Independent smart-contract security review.
- Bytecode-level review of the deployed artifact.

## Release decision

No gate has been executed by adding this specification.

- Compiler identified exactly: NOT ESTABLISHED
- Baseline bytecode reproduced: NOT PERFORMED
- Constructor offset validated: NOT PERFORMED
- New tests implemented: NOT PERFORMED
- Runtime tests: NOT PERFORMED
- Fuzzing: NOT PERFORMED
- Independent audit: NOT PERFORMED
- Production authorization: WITHHELD

**Recommendation:** Gate A is the immediate next step. Do not change the wallet's execution logic until the build can prove which bytecode is actually being tested.


## Re-review additions — 2026-11-28

The repository re-review added the following acceptance requirements. These are specifications only; none has been executed.

### Additional calldata tests

| Test ID | Scenario | Required result |
|---|---|---|
| EX-015 | Calldata shorter than the complete fixed ABI head | Revert before any hash, storage write, or delegatecall |
| EX-016 | Dynamic bytes offset is unaligned, overlaps the head, or exceeds calldata | Revert |
| EX-017 | Declared bytes length exceeds remaining calldata or causes checked-arithmetic overflow | Revert |
| EX-018 | Signature offset is malformed or outside calldata | Revert |
| EX-019 | Signature array contains fewer than threshold × 3 signature words | Revert |
| EX-020 | Dynamic bytes and signatures regions overlap or use non-canonical ordering | Revert |
| EX-021 | Zero-threshold deployment followed by arbitrary nonempty calldata | Deployment must reject the threshold; execution must never reach delegatecall without the required quorum |

### Additional build and repository-integrity tests

| Test ID | Scenario | Required result |
|---|---|---|
| CI-008 | Compile the exact MultiSignatureWallet.yul source and deploy that generated creation bytecode in tests | Test artifact source commit and blob SHA match the compiled source |
| CI-009 | Modify Yul source without regenerating test bytecode | CI fails |
| CI-010 | Compare MultiSignatureWallet_Draft.yul with the artifact used by tests/test.Draft.sol | CI fails on source/artifact mismatch |
| CI-011 | Workflow file is empty or required workflow is absent | Release gate fails |
| CI-012 | Package manifest main target does not exist | Packaging check fails or manifest is corrected |
| CI-013 | Build cache appears as a newly tracked artifact | Repository hygiene check flags it |

### Gate A evidence update

The README bytecode prefix and the tests/test.Basics.sol factory corroborate the 311-byte prefix and show that tests deploy an embedded artifact. They do not establish source-to-bytecode provenance. The draft test also embeds the legacy primary artifact while the Draft Yul source has a different 312-byte/weighted design.

The recursive tree contains an empty .github/workflows/main.yml; no executable workflow definition was found in the workflow directory. The package manifest's main target, scripts/build.js, is absent from the tracked tree. The direct npm solc package is locked at 0.5.8, while testeth has a nested solc 0.5.3; neither fact identifies the native compiler binary used for the historical artifact.

The .cache/ directory is tracked and is not excluded by the current .gitignore. Ignore future cache output and separately review tracked cache cleanup; do not delete it as an incidental audit change.

**Gate A remains OPEN.** No compiler invocation, bytecode reproduction, offset validation, or runtime test was performed in this re-review.
