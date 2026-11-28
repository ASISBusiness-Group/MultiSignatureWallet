# Four-Protocol Pre-Production Security Audit

## Audit identity and limits

- Repository: `ASISBusiness-Group/MultiSignatureWallet`
- Audit target: `MultiSignatureWallet.yul` only, as the canonical primary implementation
- Branch: `security/harden-main-yul-baseline`
- Baseline source blob: `0f1ec7559ca782a6dda527a1d845db999bfe9f79`
- Baseline commit: `7c0acdf26a5be900e4b59e3ee1436e19356793e8`
- Review type: static source and repository-configuration inspection
- Audit status: PRELIMINARY / STATIC ONLY

This is not an independent smart-contract audit, runtime test report, formal verification, or production certification. No contract bytecode was compiled, deployed, fuzzed, or executed as part of this review. Findings below are source-level observations or verification gaps unless explicitly stated otherwise.

## Executive decision

**Production authorization: WITHHELD.**

Four protocol areas were reviewed:

1. Cryptographic signing and replay protection.
2. Signer authorization and constructor invariants.
3. Execution authority and storage integrity.
4. Build provenance, test linkage, and release evidence.

The primary source has a critical zero-threshold authorization bypass path, incomplete EIP-712 replay separation, and an unguarded storage-key collision condition. These issues must be resolved and tested before any production consideration. The present build/test arrangement also does not prove that the checked-in Yul source is what the existing tests execute.

## Protocol 1 — Cryptographic signing and replay protection

### Scope inspected
- EIP-712 domain separator and Execute type hash in `MultiSignatureWallet.yul`.
- Nonce inclusion in the signed struct.
- Off-chain typed-data helper and hash-generation script.
- Signature recovery and signer ordering.

### Findings

**P1-F01 — Wallet address is absent from the signing domain (HIGH).**

The primary source uses a fixed domain separator for `EIP712Domain(string name,string version,uint256 chainId)`. The signed Execute struct contains nonce, destination, gas limit, and data, but does not bind the signature to the wallet address. Two wallets with overlapping signer sets, matching nonce, and matching transaction fields may therefore accept the same signature set.

**Recommendation:** use a canonical EIP-712 domain that includes `chainId` and `verifyingContract` (the wallet address). Make the contract and off-chain helper use the exact same domain and type definitions. Add a two-wallet replay regression test.

**P1-F02 — Chain ID is fixed to 1 (HIGH).**

The current domain constant is documented as chain ID 1. It does not dynamically bind the signature to the execution chain.

**Recommendation:** obtain the chain ID from the EVM using a compiler/runtime combination that supports the required opcode, or use a carefully specified immutable deployment-time domain value. Never accept a freely caller-supplied chain ID. Add cross-chain digest rejection tests.

**P1-F03 — Off-chain signing formats are not canonical (HIGH integration risk).**

`scripts/wallet-signed-type-data.js` still uses the older domain without `verifyingContract`. `scripts/hash-creation.js` adds `verifyingContract` to the Execute struct while leaving the domain type without it. Neither is a complete, authoritative replacement for the current protocol.

**Recommendation:** define one versioned typed-data schema, publish fixed test vectors (domain separator, struct hash, final digest, recovered signer), and independently verify vectors against at least two implementations. Do not add a fallback accepting both old and new digest formats. Treat the new digest as a protocol migration and deploy a new wallet instance or use an explicit version boundary.

**P1-F04 — Signature canonicalization is not established (MEDIUM).**

The source calls `ecrecover` and checks recovered-address ordering. Static inspection does not establish explicit low-`s` enforcement, strict `v` handling, or a comprehensive malformed-signature policy.

**Recommendation:** specify accepted `v/r/s` values; enforce low-`s` if canonical signatures are required; test invalid `v`, zero/out-of-range `r/s`, high-`s`, failed recovery, duplicate signers, and out-of-order signers.

### Protocol 1 exit criteria
- [ ] Wallet-specific domain separation implemented.
- [ ] Actual chain binding implemented and documented.
- [ ] One authoritative signing schema used by contract and client.
- [ ] Fixed independent digest test vectors pass.
- [ ] Cross-wallet and cross-chain replay tests reject.
- [ ] Malformed and non-canonical signature tests pass.

**Status: FAIL / NOT REMEDIATED / RUNTIME TESTS NOT PERFORMED.**

## Protocol 2 — Signer authorization and constructor invariants

### Scope inspected
- Constructor argument copying and signer registration loop.
- Threshold storage at `address()`.
- Runtime signature-validation loop bounded by stored threshold.
- Signer membership check using `sload(recoveredAddress)`.
- Storage-key assignment for each signer.

### Findings

**P2-F01 — Zero-threshold constructor path bypasses signature validation (CRITICAL).**

The constructor stores the supplied threshold without a visible nonzero check. Runtime validation loops while `i < sload(address())`. With a zero threshold, the loop is skipped and control continues to nonce update and `delegatecall`. This is a direct source-level control-flow finding; runtime reproduction remains required.

**Recommendation:** constructor must revert unless `threshold >= 1` and `threshold <= unique valid signer count`. Add a deployment-revert test for zero threshold and for threshold greater than the number of unique signers.

**P2-F02 — Signer address and reserved storage-slot collisions are not rejected (HIGH).**

The primary implementation stores threshold at storage slot `address()`, nonce at `address() + 1`, and signer membership at a slot equal to the signer address. The constructor does not visibly reject a signer whose address numerically equals either reserved slot. Such an entry can overwrite the threshold or nonce storage value.

**Recommendation:** explicitly reject every signer address equal to zero, `address()`, or `address() + 1` (and reject duplicates). Consider replacing raw address-derived storage slots with a namespaced mapping scheme in a reviewed redesign. Add tests using predicted deployment addresses or a harness that can force the relevant collision conditions.

**P2-F03 — Invalid and duplicate signer sets are not rejected (HIGH).**

The constructor loop writes signer address to its own storage key but does not visibly enforce nonzero addresses, uniqueness, or threshold/count consistency. Duplicate entries overwrite the same slot and do not create additional unique signers. A threshold larger than the unique signer count can make the wallet unable to execute.

**Recommendation:** validate the entire signer list before finalizing storage. Reject zero addresses and duplicates; enforce the threshold against the unique signer count. Malformed constructor encoding must revert rather than produce a partially configured wallet.

**P2-F04 — Authorization boundary needs stronger negative tests (MEDIUM).**

The runtime relies on recovered-address membership and strictly increasing recovered addresses to reject unauthorized and duplicate signers. The current visible tests cover basic one- and two-signer flows and some invalid nonce/account cases, but do not establish the full adversarial matrix.

**Recommendation:** add tests for unauthorized signers, repeated signer, reversed ordering, too few signatures, extra signatures, malformed dynamic offsets, truncated calldata, and invalid recovery output.

### Protocol 2 exit criteria
- [ ] Zero threshold rejected.
- [ ] Threshold above unique signer count rejected.
- [ ] Zero, duplicate, and reserved-slot-collision signers rejected.
- [ ] Malformed constructor data rejected.
- [ ] Unauthorized, duplicate, and unordered approvals rejected.
- [ ] Deployment and execution invariants covered by runtime tests.

**Status: FAIL / CRITICAL SOURCE-LEVEL FINDING / NOT REMEDIATED.**

## Protocol 3 — Execution authority and storage integrity

### Scope inspected
- Runtime destination and gas extraction.
- `delegatecall` execution.
- Nonce update before execution.
- Primary storage layout.
- Solidity helper and weighted shim storage assumptions.

### Findings

**P3-F01 — Arbitrary delegatecall gives target code wallet storage authority (HIGH IMPACT DESIGN RISK).**

The primary implementation intentionally invokes `delegatecall` to the signed destination. Target code executes in the wallet's storage context and can write wallet storage, including threshold, nonce, and signer slots. This is not a sandbox.

**Recommendation:** make an explicit architecture decision:
- retain arbitrary delegatecall only if signers are intended to authorize arbitrary code execution in wallet context, with clear operational warnings and adversarial tests; or
- replace it with a narrower call model or a reviewed target/selector allowlist, with its own threat model and tests.

A target allowlist is not currently evidenced and must not be claimed as implemented.

**P3-F02 — Delegatecall can overwrite authorization and replay state (HIGH).**

Because execution is performed in the wallet's context, a destination can deliberately modify the slots used for threshold, nonce, and signer membership. A valid signer quorum may therefore authorize code that changes future authorization state.

**Recommendation:** add adversarial contracts that attempt to overwrite each protected slot, reduce threshold, alter nonce, and replace signer membership. Decide whether those operations are intended governance capabilities. If not, enforce storage protection by changing the execution architecture; documentation alone is not a mitigation.

**P3-F03 — Helper and shim storage layouts are incompatible with the primary implementation (HIGH integration risk).**

The primary source uses threshold at `address()` and nonce at `address()+1`. The weighted shim uses nonce at slot 0 and threshold at slot 1. `MultiSignatureWalletHelpers.sol` writes threshold to slot 1 and signer weights to address-keyed slots. These components must not be mixed with the primary Yul wallet.

**Recommendation:** remove the helper from the primary deployment path or build a separately versioned helper with an explicitly matched storage interface. Add storage-layout assertions and integration tests. Do not retrofit the weighted helper into the primary implementation without a separate review.

**P3-F04 — Nonce rollback and failure atomicity need explicit tests (MEDIUM).**

The source increments nonce before the delegatecall and reverts if delegatecall fails. EVM transaction reversion should roll back state changes, but the intended behavior must be confirmed in the actual target VM/compiler build.

**Recommendation:** test successful execution increments nonce exactly once; failed delegatecall leaves nonce and all wallet state unchanged; reentrant or nested execution cannot bypass the nonce/signature rules.

### Protocol 3 exit criteria
- [ ] Delegatecall policy formally selected and documented.
- [ ] Storage-clobbering adversarial tests pass.
- [ ] Unauthorized execution and selector/target policy tests pass.
- [ ] Helper/shim incompatibility removed from deployment path or separately validated.
- [ ] Nonce increment/rollback and reentrancy behavior tested.

**Status: FAIL / DESIGN DECISION AND RUNTIME EVIDENCE REQUIRED.**

## Protocol 4 — Build provenance, test linkage, and release evidence

### Scope inspected
- `package.json`, `package-lock.json`, existing Solidity test harness.
- Embedded wallet bytecode in `tests/test.Basics.sol`.
- Repository workflow paths and code-search results.
- Source and test artifact identifiers.

### Findings

**P4-F01 — Existing tests deploy embedded bytecode, not automatically the Yul source (HIGH verification gap).**

`tests/test.Basics.sol` contains a hard-coded bytecode sequence in `mstore` calls and deploys that sequence using `create`. No observed build step regenerates it from `MultiSignatureWallet.yul`. A passing legacy test run would not, by itself, prove that the current Yul source was compiled or tested.

**Recommendation:** create a deterministic source-to-bytecode build step. Generate the bytecode consumed by tests from the primary Yul source and add a CI stale-artifact check that fails if embedded bytecode differs from the compiler output.

**P4-F02 — Compiler/build invocation for standalone Yul is not established (HIGH verification gap).**

The root `package.json` declares `solc: ^0.5.8` and `testeth: ^0.1.4`. The lockfile exists and pins direct `solc 0.5.8` and `testeth 0.1.4`; the locked `testeth` dependency tree also includes `solc 0.5.3` and `ethereumjs-vm 2.5.1`. This corrects any earlier implication that no lockfile exists. However, the package scripts still declare only `testeth ./tests/`; no verified command compiles the standalone Yul source into the bytecode used by the tests.

**Recommendation:** identify the exact Yul-capable compiler version, binary digest, EVM target, and command-line invocation. Pin them explicitly. Demonstrate a clean reproducible build from the pinned base source and record compiler output and hashes.

**P4-F03 — Legacy test environment is old and incomplete as a production verification stack (HIGH verification gap).**

The lockfile pins an old test stack, including `testeth 0.1.4`, nested `solc 0.5.3`, and `ethereumjs-vm 2.5.1`. The existing tests import testeth helper contracts. The package manifest does not declare a complete Yul build pipeline or a maintained CI workflow for the primary source.

**Recommendation:** retain the legacy suite only as a compatibility suite if it can be reproduced. Add a maintained test harness that compiles the exact Yul source, executes the resulting bytecode in a pinned EVM, and runs the new security regression tests. Pin Node, compiler, EVM, and dependency versions; capture exact commands, exit codes, logs, and artifacts.

**P4-F04 — No workflow evidence was found in the inspected paths/searches (HIGH release-control gap).**

The expected workflow paths `.github/workflows/security.yml` and `.github/workflows/ci.yml` were not found. Repository code searches for workflow/build references returned no results. This is limited to the paths and searches inspected; it is not proof that no workflow exists anywhere.

**Recommendation:** inspect the complete repository tree, then add CI jobs for deterministic Yul compilation, source/bytecode equality, unit and adversarial tests, static analysis, and artifact retention. Require branch protection and independent approval before merge.

### Protocol 4 exit criteria
- [ ] Exact Yul compiler and EVM target pinned.
- [ ] Clean deterministic build succeeds.
- [ ] Generated bytecode is provably derived from the primary Yul source.
- [ ] Existing test harness consumes generated bytecode, not a stale constant.
- [ ] Security regression and adversarial tests pass.
- [ ] CI evidence is bound to the exact commit and retained.
- [ ] Independent review and release approvals are recorded.

**Status: FAIL / BUILD PROVENANCE NOT ESTABLISHED / TESTS NOT RUN.**

## Consolidated recommendation register

| Priority | Finding | Required action | Gate |
|---|---|---|---|
| P0 | P2-F01 zero-threshold bypass | Reject zero threshold and test deployment revert | Must close before any runtime release candidate |
| P0 | P2-F02 reserved storage-slot collision | Reject signer collision with threshold/nonce slots or redesign storage | Must close before any runtime release candidate |
| P1 | P1-F01 wallet replay | Add verifying-contract domain separation | Must close |
| P1 | P1-F02 chain replay | Bind actual chain ID | Must close |
| P1 | P2-F03 signer set validation | Validate nonzero, unique signers and threshold bounds | Must close |
| P1 | P3-F01/P3-F02 delegatecall authority | Select safer execution policy and prove storage protections | Must close |
| P1 | P3-F03 storage incompatibility | Separate or redesign helper/shim integration | Must close |
| P1 | P4-F01/P4-F02 build provenance | Build exact Yul source and prove test linkage | Must close |
| P1 | P1-F03 typed-data mismatch | One canonical schema and independent test vectors | Must close |
| P1 | P4-F03/P4-F04 CI and test evidence | Reproducible maintained CI and commit-bound artifacts | Must close |
| P2 | P1-F04 signature canonicalization | Strict signature policy and negative tests | Must close |
| P2 | P3-F04 nonce atomicity | Runtime failure/rollback/reentrancy tests | Must close |

## Required pre-production sequence

1. Freeze and hash the exact source commit.
2. Establish and pin the Yul compiler, EVM target, and reproducible build.
3. Add failing regression tests for every P0/P1 finding before changing runtime code.
4. Implement constructor and storage-slot validation.
5. Implement the versioned EIP-712 domain and canonical off-chain signing schema.
6. Decide and implement the delegatecall policy.
7. Regenerate test bytecode from the primary source and prove source-to-test linkage.
8. Run unit, negative, adversarial, fuzz, and invariant tests; preserve commit-bound evidence.
9. Obtain independent smart-contract security review.
10. Only after all gates pass, conduct a separate deployment-readiness review. A passing test suite alone is not production authorization.

## Evidence and status register

| Item | Status |
|---|---|
| Repository and primary source identity | VERIFIED from GitHub metadata/content |
| Baseline source blob | OBSERVED: `0f1ec7559ca782a6dda527a1d845db999bfe9f79` |
| EIP-712 domain and type fields | OBSERVED |
| Zero-threshold bypass control flow | SOURCE-LEVEL CRITICAL FINDING |
| Reserved-slot collision path | SOURCE-LEVEL HIGH FINDING |
| Delegatecall storage authority | OBSERVED DESIGN PROPERTY |
| Helper/shim storage mismatch | OBSERVED |
| Package lockfile and exact dependency versions | OBSERVED |
| Standalone Yul compiler invocation | NOT ESTABLISHED |
| Source-to-bytecode reproducibility | NOT ESTABLISHED |
| Existing test linkage to current Yul source | NOT ESTABLISHED |
| Runtime tests | NOT PERFORMED |
| Fuzzing / invariant testing | NOT PERFORMED |
| Formal verification | NOT PERFORMED |
| Independent audit | NOT PERFORMED |
| Deployment | NOT PERFORMED |
| Production authorization | WITHHELD |

**Final audit disposition: DO NOT DEPLOY.** This preliminary four-protocol review identifies remediation requirements. It does not certify the wallet as secure.


## Re-review addendum — 2026-11-28

### Re-review identity and evidence boundary

- Reviewed branch: security/harden-main-yul-baseline.
- Re-review starting head: f5ce382f8db35674bee537293b36db6994278bdb.
- Primary source: MultiSignatureWallet.yul.
- Primary source blob SHA remains 0f1ec7559ca782a6dda527a1d845db999bfe9f79.
- Review method: GitHub repository tree and source/document inspection. No compiler, EVM, deployment, fuzzing, or formal-verification execution was performed.

This addendum corrects and extends the earlier static review. It does not change the runtime source or upgrade the assurance level.

### Confirmed re-review observations

**P3-F05 — Runtime calldata and dynamic-offset bounds are not explicitly validated (HIGH verification priority).**

The runtime copies calldata to memory and then reads fixed memory positions for the bytes length, dynamic-data offset, and signature offset. It calculates the signature location from the supplied offset and iterates according to the stored threshold. The reviewed source does not visibly establish all of the following before those reads:

- minimum calldata length for the fixed ABI head;
- canonical and aligned dynamic offsets;
- dynamic offsets remaining within the actual calldata;
- declared byte lengths fitting within the calldata without arithmetic overflow;
- signature-array length being sufficient for the configured threshold;
- non-overlap and ordering of the dynamic regions.

CALLDATACOPY does not itself prove that the requested bytes existed in calldata; bytes beyond the available input are zero-filled in memory. This is therefore a concrete input-validation gap. It is not represented as a demonstrated exploit because no EVM execution or adversarial runtime test was performed.

**Required action:** implement checked ABI decoding or equivalent explicit bounds checks only after Gate A; add the expanded EX tests in the implementation gate; require malformed inputs to revert before hashing, signature recovery, storage mutation, or delegatecall.

**P4-F06 — Existing tests deploy embedded legacy bytecode, not bytecode built from the Yul source (HIGH).**

The README publishes creation bytecode beginning 0x386101376000396000.... Its initial opcodes encode CODESIZE; PUSH2 0x0137; PUSH1 0; CODECOPY, corroborating the 311-byte constructor prefix assumption for that published artifact.

The Factory in tests/test.Basics.sol manually writes the same bytecode into memory with a sequence of mstore operations and deploys it using create. Constructor arguments are written beginning at memory offset 1311, which is 1000 + 311. tests/test.Draft.sol also embeds that same 311-byte artifact, while MultiSignatureWallet_Draft.yul declares a 312-byte prefix and a different weighted storage/signature design.

This confirms that the existing test harness is not a source-to-bytecode build pipeline for either current Yul source. The Basic tests exercise a manually maintained legacy artifact; the Draft tests do not establish that the Draft Yul source is being compiled and tested.

**Required action:** replace the embedded literals with creation bytecode generated from the exact Yul source and pinned compiler configuration. Keep a stale-artifact test that fails whenever source or compiler settings change without regenerating the bytecode.

**P4-F07 — No executable GitHub Actions workflow was found (HIGH release-process gap).**

The recursive repository tree contains .github/workflows/main.yml, but the file contains only a newline. No other workflow definition was present in the inspected workflow directory, and the commit workflow-run query returned no runs. The accurate finding is therefore not that the workflow directory is absent; it exists but contains an empty workflow file.

**Required action:** add a real CI workflow after the build command and compiler provenance are established. It must fail closed on compiler identity drift, build mismatch, stale embedded bytecode, and failed tests.

**P4-F08 — Package entry-point declaration does not resolve to a tracked file (LOW).**

package.json declares scripts/build.js as its main entry, but the recursive tree contains no scripts/build.js. The declared test script invokes testeth ./tests/; it does not compile MultiSignatureWallet.yul. This is a packaging inconsistency and further evidence that the manifest does not define the required Yul build pipeline. It is not, by itself, proof that the test command cannot run.

**Required action:** either add and verify the intended entry-point file or correct the manifest after determining the package's supported use. Do not invent a build script before compiler provenance is established.

**P4-F09 — Generated bundler cache is tracked (LOW repository-hygiene issue).**

The repository tree contains a large .cache/ directory. The current .gitignore excludes node_modules but not .cache/. Sampled cache entries contain generated dependency metadata and local build paths. A complete secret scan of every cache artifact was not performed, so no repository-wide clean-secret conclusion is made here.

**Required action:** ignore future .cache/ output and separately review whether the already tracked cache files should be removed. Do not bulk-delete them as part of this audit update.

### Additional precision on earlier findings

- The README's published bytecode and the test harness corroborate the historical 311-byte prefix, but do not prove that the checked-in Yul source was compiled into that exact bytecode by a known compiler.
- The npm lockfile pins the direct npm solc package at 0.5.8 and testeth at 0.1.4; the testeth dependency tree includes a nested solc 0.5.3. This does not identify the historical native compiler executable, its hash, optimizer settings, or EVM target.
- The earlier zero-threshold finding remains CRITICAL at source level: the constructor visibly stores the supplied threshold without a nonzero check, and the runtime signature loop is bounded by that stored value. Runtime exploit reproduction remains NOT PERFORMED.
- The helper/shim variants use different storage conventions and must remain separate from the primary implementation unless a compatibility redesign is independently specified and tested.
- The low-s item remains a signature-canonicalization policy requirement; high-s acceptance alone is not asserted here to be an authorization bypass.

### Updated protocol decision

| Protocol | Re-review decision |
|---|---|
| 1 — Cryptographic signing and replay protection | FAIL / NOT REMEDIATED |
| 2 — Signer authorization and constructor invariants | FAIL / CRITICAL SOURCE-LEVEL PATH |
| 3 — Execution authority and storage integrity | FAIL / CALLDATA VALIDATION GAP ADDED |
| 4 — Build provenance, test linkage, and release evidence | FAIL / EMBEDDED BYTECODE AND EMPTY CI CONFIRMED |

**Release decision remains unchanged: PRODUCTION AUTHORIZATION WITHHELD.** No runtime code was changed by this re-review.
