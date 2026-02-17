# PermitDAO

Land-use authorization infrastructure with oracle-verified compliance and multi-stage permit approval workflows, built on the Stacks blockchain using the Clarity smart contract language.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Project Structure](#project-structure)
- [Installation](#installation)
- [Usage Examples](#usage-examples)
- [Contract Functions](#contract-functions)
  - [DAO Administration](#dao-administration)
  - [Oracle Administration](#oracle-administration)
  - [Permit Lifecycle](#permit-lifecycle)
  - [Read-Only Functions](#read-only-functions)
- [Permit Stages](#permit-stages)
- [Error Codes](#error-codes)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)
- [License](#license)

---

## Overview

PermitDAO is a decentralized permit management system designed for land-use authorization. It brings transparency, auditability, and trustless governance to the traditionally opaque process of land-use permitting by combining:

- **Oracle-verified compliance** - Registered oracles submit cryptographically-anchored compliance reports with on-chain scores.
- **DAO-governed approvals** - A quorum-based voting mechanism ensures no single party can unilaterally approve or reject a permit.
- **On-chain audit trail** - Every stage transition is recorded immutably, providing a full lineage of each permit's history.
- **Automatic expiry** - Approved permits carry a block-height-based expiration enforced at the protocol level.

Permit applicants progress through a well-defined lifecycle: `SUBMITTED` → `COMPLIANCE_REVIEW` → `DAO_REVIEW` → `APPROVED` (or `REJECTED` / `REVOKED`).

---

## Features

- **Multi-Stage Permit Workflow** - Structured approval pipeline with six discrete stages, enforcing sequential progression and preventing out-of-order transitions.
- **Oracle Compliance Verification** - Registered oracles submit scored compliance reports (0-100 scale) with a linked off-chain document hash, ensuring tamper-evident evidence anchoring.
- **DAO Voting with Quorum Enforcement** - DAO members cast approve/reject votes per permit; finalization requires approval votes exceeding 51% of the total DAO membership, not merely of votes cast.
- **Non-Compliant Fast-Track Rejection** - Permits that fail oracle compliance can be rejected directly by any DAO member without requiring a full voting round.
- **Permit Revocation** - Approved permits can be revoked by the contract owner or any DAO member, providing a governance escape hatch for post-approval violations.
- **Immutable Audit Trail** - Each permit stores up to 10 stage-transition events on-chain, recording the block height and actor responsible for each transition.
- **Block-Height Expiry** - Approved permits expire after 52,560 blocks (approximately one year at the 10-minute Stacks block target), enforced by the `is-permit-active` read-only function.
- **Duplicate Vote Prevention** - Both oracle reports and DAO votes are tracked individually, preventing any oracle or member from submitting multiple entries per permit.
- **Principal-Based Role Management** - Contract owner, DAO members, and oracles are tracked as Stacks principals, enabling fine-grained access control without external tokens.

---

## Technical Specifications

| Property | Value |
|---|---|
| Blockchain | Stacks |
| Smart Contract Language | Clarity 3 |
| Epoch | Latest |
| Contract Name | `PermitDAO` |
| Approval Quorum | 51% of total DAO member count |
| Permit Duration | 52,560 blocks (~1 year at ~10 min/block) |
| Compliance Score Range | 0-100 (uint) |
| Max Audit History Entries | 10 per permit |
| Land Parcel ID Max Length | 64 ASCII characters |
| Land Use Type Max Length | 32 ASCII characters |
| Description Max Length | 256 ASCII characters |
| Report Hash Format | 32-byte buffer (SHA-256 or Keccak-256) |
| Development Framework | Clarinet |
| Test Framework | Vitest + Clarinet JS SDK |

---

## Project Structure

```
PermitDAO/
├── README.md
└── PermitDAO_contract/
    ├── Clarinet.toml              # Project configuration
    ├── package.json               # Node.js dependencies for testing
    ├── vitest.config.js           # Vitest configuration
    ├── tsconfig.json              # TypeScript configuration
    ├── contracts/
    │   └── PermitDAO.clar         # Main smart contract
    ├── tests/
    │   └── PermitDAO.test.ts      # Test suite
    └── settings/
        ├── Devnet.toml            # Local development network config
        ├── Testnet.toml           # Stacks Testnet deployment config
        └── Mainnet.toml           # Stacks Mainnet deployment config
```

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org/) v18 or later
- [npm](https://www.npmjs.com/) or compatible package manager

### Install Clarinet

```bash
# macOS via Homebrew
brew install clarinet

# Or via the install script
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-macos-x64.tar.gz | tar xz
```

### Clone the Repository

```bash
git clone <repository-url>
cd PermitDAO/PermitDAO_contract
```

### Install Node Dependencies

```bash
npm install
```

### Verify Setup

```bash
clarinet check
```

A successful check will validate the contract syntax and print the contract summary without errors.

---

## Usage Examples

The examples below use the Clarinet console. Launch it with:

```bash
cd PermitDAO_contract
clarinet console
```

### 1. Add a DAO Member (Contract Owner Only)

```clarity
(contract-call? .PermitDAO add-dao-member 'ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5)
```

### 2. Register an Oracle (Contract Owner Only)

```clarity
(contract-call? .PermitDAO register-oracle 'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG)
```

### 3. Submit a Permit Application

```clarity
(contract-call? .PermitDAO submit-permit
  "PARCEL-001-ZONE-A"
  "Commercial"
  "Construction of a mixed-use commercial building on lot 4B.")
```

Returns `(ok u1)` where `u1` is the assigned permit ID.

### 4. Submit a Compliance Report (Oracle Only)

```clarity
;; Switch to oracle principal before calling
(contract-call? .PermitDAO submit-compliance-report
  u1                                              ;; permit-id
  u85                                             ;; compliance score (0-100)
  true                                            ;; compliant assessment
  0x3a5b9c2d1e4f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2e3f4a5b6c7d8e9f0a1b)  ;; report hash
```

### 5. Advance to DAO Review

```clarity
;; Can be called by anyone once compliance is confirmed
(contract-call? .PermitDAO advance-to-dao-review u1)
```

### 6. Cast a DAO Vote

```clarity
;; Switch to DAO member principal before calling
(contract-call? .PermitDAO cast-vote u1 true)   ;; true = approve, false = reject
```

### 7. Finalize a Permit

```clarity
;; Called by a DAO member to resolve votes once quorum conditions are checkable
(contract-call? .PermitDAO finalize-permit u1)
```

Returns `(ok u4)` for APPROVED or `(ok u5)` for REJECTED.

### 8. Query Permit Details

```clarity
(contract-call? .PermitDAO get-permit u1)
(contract-call? .PermitDAO get-permit-stage u1)
(contract-call? .PermitDAO is-permit-active u1)
(contract-call? .PermitDAO get-permit-history u1)
(contract-call? .PermitDAO get-vote-tally u1)
```

### 9. Revoke an Approved Permit

```clarity
;; Contract owner or any DAO member
(contract-call? .PermitDAO revoke-permit u1)
```

### Running Tests

```bash
npm test
```

Or with watch mode:

```bash
npm run test:watch
```

---

## Contract Functions

### DAO Administration

#### `add-dao-member`

```clarity
(define-public (add-dao-member (member principal)) (response bool uint))
```

Registers a new DAO member. Only callable by the contract owner. Fails if the address is already a member (`ERR-DAO-MEMBER-EXISTS`).

| Parameter | Type | Description |
|---|---|---|
| `member` | `principal` | Stacks address to add as a DAO member |

---

#### `remove-dao-member`

```clarity
(define-public (remove-dao-member (member principal)) (response bool uint))
```

Deactivates an existing DAO member. Only callable by the contract owner. The member's record is retained with `active: false`, and the member count is decremented.

| Parameter | Type | Description |
|---|---|---|
| `member` | `principal` | Stacks address of the member to remove |

---

### Oracle Administration

#### `register-oracle`

```clarity
(define-public (register-oracle (oracle principal)) (response bool uint))
```

Registers a new trusted oracle. Only callable by the contract owner. Fails if the oracle address is already registered (`ERR-ALREADY-EXISTS`).

| Parameter | Type | Description |
|---|---|---|
| `oracle` | `principal` | Stacks address to register as an oracle |

---

#### `deactivate-oracle`

```clarity
(define-public (deactivate-oracle (oracle principal)) (response bool uint))
```

Deactivates a registered oracle. Only callable by the contract owner. The oracle record is retained with `active: false`.

| Parameter | Type | Description |
|---|---|---|
| `oracle` | `principal` | Stacks address of the oracle to deactivate |

---

### Permit Lifecycle

#### `submit-permit`

```clarity
(define-public (submit-permit
    (land-parcel-id (string-ascii 64))
    (land-use-type  (string-ascii 32))
    (description    (string-ascii 256)))
  (response uint uint))
```

Submits a new permit application. Anyone can call this function. Assigns a unique sequential permit ID and initializes the permit in `STAGE-SUBMITTED`. Validates that `land-parcel-id` and `land-use-type` are non-empty.

| Parameter | Type | Description |
|---|---|---|
| `land-parcel-id` | `(string-ascii 64)` | Identifier for the land parcel (e.g., APN, GIS reference) |
| `land-use-type` | `(string-ascii 32)` | Classification of intended use (e.g., "Residential", "Commercial") |
| `description` | `(string-ascii 256)` | Human-readable description of the permit application |

Returns `(ok <permit-id>)` on success.

---

#### `submit-compliance-report`

```clarity
(define-public (submit-compliance-report
    (permit-id   uint)
    (score       uint)
    (compliant   bool)
    (report-hash (buff 32)))
  (response bool uint))
```

Submits an oracle compliance evaluation for a permit. Callable only by registered and active oracles. Requires the permit to be in `STAGE-SUBMITTED`. Each oracle may submit exactly one report per permit. The permit advances to `STAGE-COMPLIANCE-REVIEW` upon success.

| Parameter | Type | Description |
|---|---|---|
| `permit-id` | `uint` | The target permit ID |
| `score` | `uint` | Compliance score from 0 to 100 |
| `compliant` | `bool` | Oracle's binary compliance determination |
| `report-hash` | `(buff 32)` | SHA-256 or Keccak-256 hash of the off-chain compliance document |

---

#### `advance-to-dao-review`

```clarity
(define-public (advance-to-dao-review (permit-id uint)) (response bool uint))
```

Moves a compliant permit from `STAGE-COMPLIANCE-REVIEW` to `STAGE-DAO-REVIEW`. Callable by any principal. Fails if the permit is not compliant (`ERR-NOT-COMPLIANT`) or not in the correct stage.

| Parameter | Type | Description |
|---|---|---|
| `permit-id` | `uint` | The target permit ID |

---

#### `reject-non-compliant`

```clarity
(define-public (reject-non-compliant (permit-id uint)) (response bool uint))
```

Directly rejects a permit that failed oracle compliance. Callable only by DAO members. Requires the permit to be in `STAGE-COMPLIANCE-REVIEW` with `compliant: false`. Moves the permit to `STAGE-REJECTED`.

| Parameter | Type | Description |
|---|---|---|
| `permit-id` | `uint` | The target permit ID |

---

#### `cast-vote`

```clarity
(define-public (cast-vote (permit-id uint) (approve bool)) (response bool uint))
```

Casts a DAO governance vote on a permit in `STAGE-DAO-REVIEW`. Callable only by active DAO members. Each member may vote exactly once per permit. The vote tally is updated atomically.

| Parameter | Type | Description |
|---|---|---|
| `permit-id` | `uint` | The target permit ID |
| `approve` | `bool` | `true` to approve, `false` to reject |

---

#### `finalize-permit`

```clarity
(define-public (finalize-permit (permit-id uint)) (response uint uint))
```

Resolves a permit's DAO review based on accumulated votes. Callable only by DAO members. Requires at least one vote to have been cast. The approval condition is:

```
approve-votes * 100 >= total-dao-member-count * 51
```

If the condition is met, the permit advances to `STAGE-APPROVED` with an `approved-at` block height and an `expires-at` set 52,560 blocks in the future. Otherwise, it transitions to `STAGE-REJECTED`.

| Parameter | Type | Description |
|---|---|---|
| `permit-id` | `uint` | The target permit ID |

Returns `(ok u4)` for APPROVED or `(ok u5)` for REJECTED.

---

#### `revoke-permit`

```clarity
(define-public (revoke-permit (permit-id uint)) (response bool uint))
```

Revokes an approved permit. Callable by the contract owner or any active DAO member. Requires the permit to be in `STAGE-APPROVED`. Sets `revoked: true` and advances the stage to `STAGE-REVOKED`.

| Parameter | Type | Description |
|---|---|---|
| `permit-id` | `uint` | The target permit ID |

---

### Read-Only Functions

#### `get-permit`

```clarity
(define-read-only (get-permit (permit-id uint)) (optional { ... }))
```

Returns the full permit record or `none` if it does not exist.

---

#### `get-permit-stage`

```clarity
(define-read-only (get-permit-stage (permit-id uint)) (optional uint))
```

Returns the current stage of a permit as a `uint`, or `none`.

---

#### `is-permit-active`

```clarity
(define-read-only (is-permit-active (permit-id uint)) bool)
```

Returns `true` only if the permit is in `STAGE-APPROVED`, has not been revoked, and the current block height is strictly less than `expires-at`.

---

#### `get-compliance-report`

```clarity
(define-read-only (get-compliance-report (permit-id uint) (oracle principal))
  (optional { score: uint, compliant: bool, report-hash: (buff 32), reported-at: uint }))
```

Returns the compliance report submitted by a specific oracle for a specific permit.

---

#### `get-vote-tally`

```clarity
(define-read-only (get-vote-tally (permit-id uint))
  (optional { approve-count: uint, reject-count: uint }))
```

Returns the current vote counts for a permit in DAO review.

---

#### `get-member-vote`

```clarity
(define-read-only (get-member-vote (permit-id uint) (voter principal))
  (optional { approve: bool, voted-at: uint }))
```

Returns the vote cast by a specific DAO member for a specific permit, or `none` if they have not voted.

---

#### `get-permit-history`

```clarity
(define-read-only (get-permit-history (permit-id uint))
  (list 10 { stage: uint, at-block: uint, actor: principal }))
```

Returns the ordered list of stage-transition events for a permit. Each entry includes the stage reached, the block height of the transition, and the principal that triggered it.

---

#### `get-dao-member`

```clarity
(define-read-only (get-dao-member (member principal))
  (optional { joined-at: uint, active: bool }))
```

Returns the registration record for a DAO member.

---

#### `get-oracle`

```clarity
(define-read-only (get-oracle (oracle principal))
  (optional { registered-at: uint, active: bool }))
```

Returns the registration record for an oracle.

---

#### `get-permit-count`

```clarity
(define-read-only (get-permit-count) uint)
```

Returns the total number of permit applications ever submitted (equal to the highest permit ID issued).

---

#### `get-dao-member-count`

```clarity
(define-read-only (get-dao-member-count) uint)
```

Returns the current number of active DAO members. This value is used in quorum calculations.

---

#### `get-oracle-count`

```clarity
(define-read-only (get-oracle-count) uint)
```

Returns the current number of active registered oracles.

---

#### `check-dao-member`

```clarity
(define-read-only (check-dao-member (addr principal)) bool)
```

Returns `true` if the address is an active DAO member.

---

#### `check-oracle`

```clarity
(define-read-only (check-oracle (addr principal)) bool)
```

Returns `true` if the address is a registered and active oracle.

---

## Permit Stages

Permits progress through the following stages, identified by integer constants:

| Stage ID | Constant | Description |
|---|---|---|
| `u1` | `STAGE-SUBMITTED` | Application submitted, awaiting oracle compliance review |
| `u2` | `STAGE-COMPLIANCE-REVIEW` | Oracle report received; pending advancement to DAO or rejection |
| `u3` | `STAGE-DAO-REVIEW` | DAO members actively voting on the permit |
| `u4` | `STAGE-APPROVED` | Permit approved; active for duration of `expires-at` block |
| `u5` | `STAGE-REJECTED` | Permit denied via oracle failure or DAO vote |
| `u6` | `STAGE-REVOKED` | Previously approved permit revoked by governance |

### Stage Transition Diagram

```
                   submit-permit
                        |
                        v
                  [STAGE-SUBMITTED]
                        |
          submit-compliance-report (oracle)
                        |
               [STAGE-COMPLIANCE-REVIEW]
               /                        \
    (compliant=true)              (compliant=false)
    advance-to-dao-review         reject-non-compliant
              |                           |
       [STAGE-DAO-REVIEW]         [STAGE-REJECTED]
              |
       finalize-permit
       /             \
 (quorum met)    (quorum not met)
      |                |
[STAGE-APPROVED] [STAGE-REJECTED]
      |
 revoke-permit
      |
[STAGE-REVOKED]
```

---

## Error Codes

| Code | Constant | Trigger Condition |
|---|---|---|
| `u100` | `ERR-NOT-AUTHORIZED` | Caller lacks required role (owner, DAO member, oracle) |
| `u101` | `ERR-ALREADY-EXISTS` | Registering an oracle that is already registered |
| `u102` | `ERR-NOT-FOUND` | Permit ID, DAO member, or vote tally does not exist |
| `u103` | `ERR-INVALID-STAGE` | Function called on a permit in the wrong stage |
| `u104` | `ERR-ORACLE-NOT-REGISTERED` | Caller is not an active registered oracle |
| `u105` | `ERR-ALREADY-VOTED` | Oracle or DAO member has already submitted for this permit |
| `u106` | `ERR-QUORUM-NOT-MET` | No DAO members or no votes cast when finalizing |
| `u107` | `ERR-INVALID-PARAMS` | Empty string parameters or score out of range |
| `u108` | `ERR-PERMIT-EXPIRED` | Reserved for expired permit checks |
| `u109` | `ERR-NOT-COMPLIANT` | Attempting to advance a non-compliant permit to DAO review |
| `u110` | `ERR-DAO-MEMBER-EXISTS` | Adding a principal that is already a DAO member |

---

## Deployment Guide

### Local Development (Devnet)

1. Start the local Clarinet development environment:

```bash
cd PermitDAO_contract
clarinet integrate
```

This launches a local Stacks node, Bitcoin node, and Stacks API using Docker.

2. Deploy the contract to devnet:

```bash
clarinet deployments apply --devnet
```

3. Interact via the Clarinet console:

```bash
clarinet console
```

The deployer account (`ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM`) is automatically the contract owner.

### Testnet Deployment

1. Fund a Stacks testnet account using the [Stacks Testnet Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Configure your deployer key in `settings/Testnet.toml`.

3. Deploy:

```bash
clarinet deployments apply --testnet
```

4. Verify the deployment on [Hiro Explorer (Testnet)](https://explorer.hiro.so/?chain=testnet).

### Mainnet Deployment

1. Ensure the deployer wallet holds sufficient STX for transaction fees.

2. Audit the contract thoroughly before mainnet deployment. See [Security Notes](#security-notes).

3. Deploy:

```bash
clarinet deployments apply --mainnet
```

4. Verify the deployment on [Hiro Explorer](https://explorer.hiro.so/).

5. After deployment, immediately perform initial governance setup:
   - Register at least one trusted oracle via `register-oracle`.
   - Add initial DAO members via `add-dao-member`.
   - Verify membership and oracle status using the read-only functions before accepting permit applications.

### Post-Deployment Initialization Checklist

- [ ] Verify contract owner address matches the intended deployer
- [ ] Register at least one oracle
- [ ] Add initial DAO members (minimum recommended: 3 for meaningful quorum)
- [ ] Confirm `get-dao-member-count` and `get-oracle-count` return expected values
- [ ] Submit and walk through a test permit application end-to-end on testnet before mainnet

---

## Security Notes

### Contract Ownership

The contract owner is set immutably to the `tx-sender` at deployment time via the constant `CONTRACT-OWNER`. There is no ownership transfer mechanism. The deployer wallet's private key must be secured with the highest care, as it controls DAO membership and oracle registration.

### Quorum Calculation

The approval quorum is calculated against the **total active DAO member count** at the time `finalize-permit` is called, not against the number of votes cast. This means that if DAO membership changes between vote casting and finalization, the quorum threshold shifts accordingly. Governance processes should account for this dynamic.

### Oracle Trust Model

Oracles are fully trusted by the contract once registered. A compromised oracle can submit a false compliance score or set `compliant: true` on a non-compliant parcel. The `report-hash` field anchors an off-chain document, but the contract does not verify its contents on-chain. Oracle registration must be governed carefully, and off-chain processes for validating oracle behavior should be maintained.

### Permit Audit Trail Limitation

The on-chain audit trail stores a maximum of 10 stage-transition events per permit (`as-max-len?` enforced). Permits with more than 10 transitions (an edge case given the linear stage model) would cause a `unwrap-panic` in `record-history`. Under normal workflows this limit is not reached.

### No Upgrade Mechanism

This contract contains no proxy or upgrade pattern. Any bug fixes or feature additions require redeploying a new contract. Governance must plan for migration of permit state if an upgrade is needed.

### Integer Overflow Protection

Clarity's native runtime panics on integer overflow, providing protection against arithmetic wrap-around vulnerabilities without explicit guards.

### Replay Protection

All function calls are protected by Stacks' native transaction nonce mechanism. Duplicate transactions referencing the same permit ID and caller are prevented at the blockchain layer.

### Access Control Summary

| Function | Allowed Callers |
|---|---|
| `add-dao-member` | Contract owner only |
| `remove-dao-member` | Contract owner only |
| `register-oracle` | Contract owner only |
| `deactivate-oracle` | Contract owner only |
| `submit-permit` | Any principal |
| `submit-compliance-report` | Active registered oracles only |
| `advance-to-dao-review` | Any principal |
| `reject-non-compliant` | Active DAO members only |
| `cast-vote` | Active DAO members only |
| `finalize-permit` | Active DAO members only |
| `revoke-permit` | Contract owner or active DAO members |
| All read-only functions | Any principal |

---

## License

This project is provided as-is. Review the repository for license terms before production use.
