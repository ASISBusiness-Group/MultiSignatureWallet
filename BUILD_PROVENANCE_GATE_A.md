# Gate A — Reproducible Build and Artifact Provenance

**Review date:** 2026-11-28  
**Target branch:** `security/harden-main-yul-baseline`  
**Reviewed source:** `MultiSignatureWallet.yul`  
**Baseline reference:** `7c0acdf26a5be900e4b59e3ee1436e19356793e8`  
**Current branch head at review start:** `3eee03cbaa227bb413130fe80f82ad13f642cf17`

## 1. Gate A disposition

**STATUS: BLOCKED — REPRODUCIBLE BUILD NOT ESTABLISHED.**

This document records the next build-provenance gate and the evidence required to close it. No compiler was invoked, no bytecode was generated, and no runtime or deployment test was performed during this review. This is a repository-level inspection and a reproducible-build specification, not a build report.

The primary Yul source was not modified. The existing embedded-bytecode tests were not treated as evidence that the checked-in Yul source compiles to the deployed artifact.

## 2. Repository evidence observed

| Item | Observation | Evidence status |
|---|---|---|
| Primary source | `MultiSignatureWallet.yul` exists on the target branch. | OBSERVED |
| Package compiler dependency | `package.json` declares `solc: ^0.5.8`. A caret range is not an immutable compiler identity. | OBSERVED |
| Test command | `npm test` maps to `testeth ./tests/`; it does not declare a Yul compilation step. | OBSERVED |
| Package entry point | `package.json` declares `scripts/build.js` as `main`; that path was not found in the target branch (GitHub contents lookup returned 404). | OBSERVED |
| Workflow | `.github/workflows/main.yml` contains one newline and no workflow definition. | OBSERVED |
| Test artifact | `tests/test.Basics.sol` and `tests/test.Draft.sol` embed bytecode directly in Solidity assembly. | OBSERVED |
| Constructor boundary | Existing tests place constructor arguments at memory offset 1311, which is 1000 + 311. | OBSERVED |
| Draft artifact boundary | The previous static review recorded a 312-byte prefix in the Draft Yul source, while the Draft test embeds the legacy 311-byte artifact. | OBSERVED IN PRIOR REVIEW; RECONFIRM BEFORE USING |
| Compiler binary identity | No exact compiler executable, binary digest, build provenance, or verified release artifact is recorded in the repository evidence inspected. | NOT ESTABLISHED |
| Optimizer/EVM settings | No authoritative build command or settings manifest ties the current source to the embedded bytecode. | NOT ESTABLISHED |

The package dependency is a lead for investigation, not proof that the deployed artifact was produced by that compiler. In particular, a JavaScript package dependency must not be silently equated with a native `solc` executable.

## 3. Historical compiler candidate — not a provenance conclusion

Solidity 0.5.8 documentation describes stand-alone Yul compilation through the `--strict-assembly` command-line mode and warns that Yul bytecode generation was experimental and limited to untyped Yul with the EVM 1.0 target. The repository's npm dependency declaration makes 0.5.8 a candidate worth testing, but it does **not** establish that this was the compiler used for the published bytecode.

Before any candidate is accepted, record all of the following:

- Exact compiler distribution and version string.
- Whether the executable is native `solc` or a JavaScript wrapper such as `solcjs`.
- SHA-256 of the exact compiler executable or immutable compiler package artifact.
- Operating system, architecture, and relevant runtime versions.
- Exact input source blob SHA and source-file SHA-256.
- Exact command line or Standard JSON input.
- Optimizer enabled/disabled state, optimizer runs, Yul optimizer settings/sequence, EVM target, and metadata settings.
- Raw compiler stdout, stderr, exit status, and output bytecode.
- SHA-256 of every output artifact and a manifest binding all records to one run identifier.

No compiler flags should be guessed from the README's byte count or the package manifest.

## 4. Required Gate A procedure

### A1 — Freeze the source inputs

1. Record the checked-out commit SHA and confirm it is the intended branch head.
2. Record the Git blob SHA and SHA-256 of `MultiSignatureWallet.yul`.
3. Record hashes for every source file and build input used by the compiler.
4. Preserve the unmodified baseline source separately from any later security rewrite.

### A2 — Identify and pin the compiler

1. Inventory the exact compiler distribution available to the build environment.
2. Establish whether the package lock resolves a JavaScript compiler package and whether a native compiler is separately installed.
3. Capture the compiler's own version output and executable/package digest.
4. Do not use a version range as the compiler pin.
5. If the historical compiler cannot be established, label the first successful build a **new reproducible build**, not a reproduction of the historical artifact.

### A3 — Reproduce the artifact

1. Compile the frozen primary Yul source with an explicit, recorded EVM target and explicit optimizer settings.
2. Save raw compiler input, output, logs, and exit status.
3. Extract creation bytecode and runtime bytecode as distinct artifacts.
4. Record their byte lengths and SHA-256 hashes.
5. Compare generated output against the README's published bytecode and the embedded test bytecode. Report exact equality or a byte-level diff; do not rely on the claimed 311-byte size alone.
6. If outputs differ, investigate metadata, compiler version, optimizer settings, constructor/runtime boundary, and source drift. Do not alter source merely to force a match.

### A4 — Validate the constructor boundary

The existing tests encode a 311-byte constructor-prefix assumption through the offset 1311 from base memory offset 1000. Validate the boundary from the generated creation bytecode itself.

Required evidence:
- Generated creation bytecode length and exact runtime-code offset.
- Independent byte-level extraction of the runtime portion.
- Constructor argument encoding and decoded values for one-signer and two-signer fixtures.
- Proof that argument bytes begin exactly where the generated constructor expects them.
- Negative tests for truncated, malformed, and non-canonical constructor input.

Do not carry the 311-byte assumption into the Draft implementation without independently proving its own boundary.

### A5 — Link tests to generated artifacts

1. Replace hand-maintained embedded bytecode in the test path with bytecode generated by the pinned build step.
2. Make the test fail if the generated artifact is missing or stale.
3. Make the test fail if the source hash, compiler hash, settings, or artifact hash differs from the checked-in manifest.
4. Ensure the primary and Draft implementations each compile from their own source and each test deploys its corresponding generated artifact.
5. Keep build and test outputs attached to the same run identifier.

### A6 — Add executable CI only after the build is deterministic

The current workflow file is empty. Add a real workflow only after the compiler and build invocation are pinned. CI must:
- use a pinned runner/toolchain or immutable container image;
- verify compiler identity before compiling;
- compile both intended source targets;
- compare generated artifacts to committed manifests;
- run tests against generated artifacts;
- reject stale embedded artifacts and untracked build outputs;
- upload logs, compiler input, outputs, and hashes as build artifacts.

## 5. Gate A acceptance criteria

Gate A may move from **BLOCKED** to **PASS** only when all are present and independently reproducible:

- [ ] Exact source commit and source blob digest.
- [ ] Exact compiler identity and compiler binary/package SHA-256.
- [ ] Complete compiler invocation/settings, including EVM target and optimizer state.
- [ ] Raw compiler input/output, stdout/stderr, and exit status.
- [ ] Generated creation and runtime bytecode with hashes.
- [ ] Exact comparison against published and embedded artifacts, including explanation of any mismatch.
- [ ] Constructor boundary and constructor-argument tests tied to generated output.
- [ ] Tests deploy generated artifacts, not copied legacy bytecode.
- [ ] CI executes the same pinned build and test path.
- [ ] A clean rerun reproduces the same artifact hashes.

A successful compilation alone does not close the security findings in the four-protocol audit.

## 6. Evidence vocabulary

- **OBSERVED:** directly inspected in repository contents or commit metadata.
- **PROGRAM OUTPUT:** captured output from an actual compiler or test invocation.
- **VERIFIED:** independently checked evidence bound to the exact source commit and run.
- **NOT PERFORMED:** no execution or validation was conducted.
- **PENDING EVIDENCE:** required artifact has not been supplied or generated.
- **PRODUCTION WITHHELD:** no production approval is implied by this gate.

## 7. Current conclusion

Gate A remains **BLOCKED**. The repository inspection confirms that the current project metadata and tests do not establish a reproducible build from the checked-in primary Yul source. The next valid status change requires a compiler-bound build record and generated artifacts, not another narrative assertion.

**Production authorization: WITHHELD.**
