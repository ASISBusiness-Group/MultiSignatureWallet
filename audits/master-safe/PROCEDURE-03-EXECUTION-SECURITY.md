# Procedure 03 - Execution Authority and Delegatecall Safety

**Objective:** Prove that an authorized transaction cannot cause unintended state changes, bypass governance, or transfer control through an unsafe execution target.

**Risk addressed:** Arbitrary delegatecall, storage corruption, unauthorized value movement, reentrancy, gas griefing and hidden execution paths.

## 1. Source baseline observation

The main Yul runtime invokes `delegatecall` using a destination supplied in transaction calldata. Delegatecall executes foreign code in the wallet's storage context. This is a critical authority boundary.

A 7-of-12 signature threshold does not by itself make arbitrary delegatecall safe. The policy must explicitly define whether the wallet supports:
- ordinary external calls;
- delegatecall to a tightly controlled allowlist;
- delegatecall only to audited modules;
- no delegatecall at all.

The decision must be reflected in code, tests, user-facing transaction previews and governance documentation.

## 2. Required properties

1. No unapproved caller can execute or alter wallet state.
2. The signed digest binds the exact target, operation type, value, gas limit and calldata.
3. Delegatecall is disabled by default unless an explicit, reviewed allowlist policy exists.
4. If delegatecall is supported, target code identity must be pinned or otherwise governed; mutable proxy implementations must be accounted for.
5. Critical storage slots cannot be overwritten by untrusted target code.
6. Reentrancy and callback behavior must not bypass nonce, signer or execution controls.
7. Execution failure must revert all relevant state changes atomically.
8. Events and receipts must permit independent reconstruction of the authorized operation.

## 3. Test procedure

| ID | Test | Expected result |
|---|---|---|
| P3-T01 | Execute approved benign operation with seven distinct valid owners | Succeeds |
| P3-T02 | Execute with six approvals | Rejected |
| P3-T03 | Submit unsigned or altered operation | Rejected |
| P3-T04 | Delegatecall to an unapproved target | Rejected under the selected policy |
| P3-T05 | Approved target attempts to overwrite nonce/threshold/owner storage | Rejected or proven impossible by isolated architecture |
| P3-T06 | Target attempts to change owner set or threshold | Rejected |
| P3-T07 | Reentrant target attempts nested execution | Rejected or safely serialized |
| P3-T08 | Target reverts after partial state writes | Entire operation reverts atomically |
| P3-T09 | Target returns malformed or very large data | No unsafe state transition |
| P3-T10 | Gas exhaustion and boundary gas values | Safe failure; no authorization bypass |
| P3-T11 | Destination, operation type or calldata modified after signing | Signature invalid |
| P3-T12 | Test every fallback/receive/unknown-selector path | No privileged behavior exposed |
| P3-T13 | Test token/native asset transfer semantics and value accounting | Matches explicit policy |
| P3-T14 | Test pause/emergency response and recovery path | Only authorized recovery action succeeds |

## 4. Adversarial fixtures

Create isolated test-only targets that:
- write to known wallet storage slots;
- attempt to change owner authorization state;
- reenter the wallet;
- revert after state writes;
- consume nearly all forwarded gas;
- return malformed data;
- attempt to call privileged functions.

Never use production wallets, real funds or production keys for adversarial testing.

## 5. Required remediation criteria

Before approval, the project must choose and document its execution model. If arbitrary delegatecall remains, the risk must be treated as a critical design decision and independently assessed. Prefer a narrow, explicit operation model with allowlisted modules and verifiable code identity, or disable delegatecall.

**Disposition:** NOT RUN.  
**Approval:** WITHHELD pending adversarial tests and independent review.
