# Procedure 02 - Signer Authorization and Threshold Invariants

**Objective:** Prove that only the configured unique owner set can authorize execution and that the candidate enforces the ASISBUSINESS target policy of exactly 12 owners and a threshold of 7.

**Risk addressed:** Unauthorized signer acceptance, duplicate owners, invalid thresholds, zero-address owner, incorrect signature counting and configuration drift.

## 1. Required master policy

- Owner count: exactly 12 unique addresses.
- Threshold: exactly 7.
- Every owner address: nonzero, valid 20-byte EVM address.
- Duplicate owner addresses: prohibited.
- Owner ordering: deterministic for storage/configuration and signature processing.
- Signer identities: separately verified by an approved process. Address validity does not establish human identity or key control.

The existing GoddessJDSSK owner list is only a configuration source. It must be compared with independently verified on-chain state before reuse. Do not copy owner values into production constructor arguments until the owner register has been reviewed and approved.

## 2. Constructor and state invariants

The constructor or initialization path must reject:
- zero owners;
- fewer or more than 12 owners for this master-wallet policy;
- duplicate owner addresses;
- zero address;
- threshold zero;
- threshold greater than owner count;
- threshold other than 7 for the ASISBUSINESS master policy;
- malformed or truncated constructor data;
- initialization more than once.

If the implementation is intended to be a generic multisig library, keep generic constructor validation separate from the ASISBUSINESS policy gate. The master-wallet release gate must still enforce exactly 12/7.

## 3. Test procedure

| ID | Test | Expected result |
|---|---|---|
| P2-T01 | Initialize with 12 unique nonzero owners and threshold 7 | Accepted |
| P2-T02 | Initialize with 11 owners | Rejected by master policy |
| P2-T03 | Initialize with 13 owners | Rejected by master policy |
| P2-T04 | Duplicate one owner address | Rejected |
| P2-T05 | Include zero address | Rejected |
| P2-T06 | Threshold 0 | Rejected |
| P2-T07 | Threshold 1 or 6 | Rejected by master policy |
| P2-T08 | Threshold 8 or 13 | Rejected |
| P2-T09 | Six valid owner signatures | Execution rejected |
| P2-T10 | Seven valid distinct owner signatures | Authorization passes, subject to P3 |
| P2-T11 | One non-owner plus six owners | Rejected |
| P2-T12 | Repeat one owner's signature to reach seven entries | Rejected |
| P2-T13 | Reorder signatures into required canonical order | Valid set accepted; invalid ordering rejected |
| P2-T14 | Attempt unauthorized owner add/remove/threshold change | Rejected |
| P2-T15 | Attempt reinitialization | Rejected |

## 4. Signer evidence

For each of the 12 owner addresses, retain:
- address in checksum form;
- address normalized for comparison;
- independent signature challenge result;
- verification method and timestamp;
- approval record linking the owner to the governance register;
- confirmation that no private key or recovery phrase was collected.

A signature challenge proves control of an address at the time of the challenge; it does not by itself establish the signer's legal identity.

## 5. Required remediation criteria

All invalid constructor states must fail closed. The implementation must not silently collapse duplicate owners, count duplicate signatures, or allow a threshold outside the policy. Administrative changes to owners or threshold must be separately authorized and evented.

**Disposition:** NOT RUN.  
**Approval:** WITHHELD pending exact 12/7 tests, signer evidence and independent review.
