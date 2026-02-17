# ForkGov

Network upgrade protocol with BIP-style governance and community consensus validation primitives.

ForkGov enables on-chain proposal creation, signaling, and community consensus validation for network upgrade decisions, modeled after the Bitcoin Improvement Proposal (BIP) process. Stakeholders can submit upgrade proposals, cast weighted votes, delegate voting power, and finalize outcomes once quorum and super-majority thresholds are met.

---

## Table of Contents

- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage Examples](#usage-examples)
- [Contract Functions](#contract-functions)
  - [Admin Functions](#admin-functions)
  - [Proposal Functions](#proposal-functions)
  - [Delegation Functions](#delegation-functions)
  - [Voting Functions](#voting-functions)
  - [Finalization Functions](#finalization-functions)
  - [Read-Only Functions](#read-only-functions)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)

---

## Features

- **BIP-style Proposal Workflow** - Proposals follow a structured lifecycle: Draft -> Active -> Succeeded/Defeated -> Executed, mirroring the Bitcoin Improvement Proposal process.
- **Weighted Voting** - Each registered voter is assigned a numeric voting weight (up to 1,000,000 units), enabling stake-proportional signaling without requiring token transfers.
- **Vote Delegation** - Voters may delegate their voting weight to another registered principal. Delegation is tracked on-chain, loop-detection prevents circular delegation, and the delegator's weight is automatically forwarded.
- **Revocable Delegation** - Delegations can be revoked at any time, restoring the voter to self-voting mode before the next proposal they participate in.
- **Three-Signal Voting** - Voters signal FOR, AGAINST, or ABSTAIN. Abstain votes count toward quorum without affecting the for/against ratio.
- **Configurable Governance Parameters** - Voting period (in Stacks blocks), quorum threshold (basis points), and approval threshold (basis points) are all runtime-adjustable by the admin.
- **Quorum and Super-Majority Checks** - Finalization enforces two independent conditions: total participating weight must meet the quorum threshold, and the for-vote share must meet the approval threshold.
- **On-Chain Consensus Preview** - The `check-consensus` read-only function allows off-chain tooling to preview current vote tallies and consensus status without triggering state changes.
- **Role-Based Access Control** - Three roles (ADMIN, PROPOSER, VOTER) gate access to administrative, proposal, and voting operations.
- **Off-Chain Document Anchoring** - Proposals store a 32-byte hash (SHA-256 or Keccak) of the full specification document, linking on-chain governance to off-chain BIP documents.
- **Double-Vote Prevention** - Each principal may cast at most one vote per proposal; attempts to vote twice are rejected with `ERR-ALREADY-VOTED`.
- **Permissionless Finalization** - Any caller may invoke `finalize-proposal` once the voting window has closed, avoiding reliance on a privileged finalization key.

---

## Technical Specifications

| Parameter | Value |
|---|---|
| Blockchain | Stacks |
| Smart Contract Language | Clarity 3 |
| Epoch | Latest |
| Default Voting Period | 1,440 blocks (~10 days at 144 blocks/day) |
| Default Quorum Threshold | 200 basis points (20.0% of total voting supply) |
| Default Approval Threshold | 667 basis points (66.7% super-majority) |
| Maximum Voting Weight | 1,000,000 units per voter |
| Threshold Denomination | Basis points out of 1,000 |
| Proposal ID Type | Auto-incrementing unsigned integer (nonce) |
| Description Anchoring | 32-byte buffer (SHA-256 or Keccak hash) |
| Test Framework | Vitest + Clarinet JS SDK |
| Clarinet SDK Version | ^3.6.0 |

### Proposal Status Codes

| Code | Constant | Description |
|---|---|---|
| `u0` | `STATUS-DRAFT` | Newly created, not yet open for voting |
| `u1` | `STATUS-ACTIVE` | Open for signaling within the voting window |
| `u2` | `STATUS-SUCCEEDED` | Passed both quorum and super-majority |
| `u3` | `STATUS-DEFEATED` | Failed quorum, super-majority, or was cancelled |
| `u4` | `STATUS-EXECUTED` | Finalized and marked executed by the admin |

### Vote Signal Codes

| Code | Constant | Description |
|---|---|---|
| `u1` | `SIGNAL-FOR` | Approval of the proposed upgrade |
| `u2` | `SIGNAL-AGAINST` | Rejection of the proposed upgrade |
| `u3` | `SIGNAL-ABSTAIN` | Participation without directional signal |

### Role Codes

| Code | Constant | Description |
|---|---|---|
| `u1` | `ROLE-ADMIN` | Full administrative access |
| `u2` | `ROLE-PROPOSER` | Permission to submit proposals |
| `u3` | `ROLE-VOTER` | Permission to cast votes and delegate |

### Error Codes

| Code | Constant | Trigger Condition |
|---|---|---|
| `u100` | `ERR-NOT-AUTHORIZED` | Caller lacks required role or admin rights |
| `u101` | `ERR-PROPOSAL-NOT-FOUND` | No proposal exists with the given ID |
| `u102` | `ERR-INVALID-STATUS` | Operation not permitted in the current proposal status |
| `u103` | `ERR-VOTING-CLOSED` | Voting window has not started or has already ended |
| `u104` | `ERR-ALREADY-VOTED` | Caller has already cast a vote on this proposal |
| `u105` | `ERR-INVALID-SIGNAL` | Signal value is not FOR, AGAINST, or ABSTAIN |
| `u106` | `ERR-QUORUM-NOT-MET` | Total participating weight is below the quorum threshold |
| `u107` | `ERR-BELOW-THRESHOLD` | For-vote share is below the approval threshold |
| `u108` | `ERR-DELEGATION-LOOP` | Delegation would create a two-party circular loop |
| `u109` | `ERR-INVALID-WEIGHT` | Weight value is out of the permitted range |
| `u110` | `ERR-PROPOSAL-STILL-ACTIVE` | Finalization attempted before the voting period has ended |
| `u111` | `ERR-ALREADY-EXECUTED` | Proposal has already been marked as executed |
| `u112` | `ERR-ZERO-WEIGHT` | Attempted registration or vote with a weight of zero |
| `u113` | `ERR-SELF-DELEGATE` | Voter attempted to delegate to themselves |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- Node.js v18 or later
- npm v9 or later

### Clone and Install

```bash
git clone <repository-url>
cd ForkGov/ForkGov_contract
npm install
```

### Verify Contract Syntax

```bash
clarinet check
```

### Run Tests

```bash
npm test
```

### Run Tests with Coverage and Cost Report

```bash
npm run test:report
```

### Watch Mode (re-runs on file change)

```bash
npm run test:watch
```

---

## Usage Examples

The following examples use the [Stacks.js](https://github.com/hirosystems/stacks.js) library and assume the contract has been deployed at `ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM.ForkGov`.

### 1. Register a Voter (Admin)

```typescript
import { makeContractCall, uintCV, principalCV, broadcastTransaction } from "@stacks/transactions";

const tx = await makeContractCall({
  contractAddress: "ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM",
  contractName: "ForkGov",
  functionName: "register-voter",
  functionArgs: [
    principalCV("SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7"), // voter
    uintCV(500000),                                               // weight
  ],
  senderKey: ADMIN_PRIVATE_KEY,
  network,
});
await broadcastTransaction({ transaction: tx, network });
```

### 2. Submit a Proposal

```typescript
import { makeContractCall, stringAsciiCV, bufferCV } from "@stacks/transactions";
import { createHash } from "crypto";

const docHash = createHash("sha256").update(bipDocumentText).digest();

const tx = await makeContractCall({
  contractAddress: "ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM",
  contractName: "ForkGov",
  functionName: "submit-proposal",
  functionArgs: [
    stringAsciiCV("BIP-042"),
    stringAsciiCV("Enable Clarity 4 opcodes on mainnet"),
    bufferCV(docHash),
  ],
  senderKey: PROPOSER_PRIVATE_KEY,
  network,
});
```

### 3. Cast a Vote

```typescript
import { makeContractCall, uintCV } from "@stacks/transactions";

// SIGNAL-FOR = u1, SIGNAL-AGAINST = u2, SIGNAL-ABSTAIN = u3
const tx = await makeContractCall({
  contractAddress: "ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM",
  contractName: "ForkGov",
  functionName: "cast-vote",
  functionArgs: [
    uintCV(1),  // proposal-id
    uintCV(1),  // SIGNAL-FOR
  ],
  senderKey: VOTER_PRIVATE_KEY,
  network,
});
```

### 4. Delegate Voting Power

```typescript
import { makeContractCall, principalCV } from "@stacks/transactions";

const tx = await makeContractCall({
  contractAddress: "ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM",
  contractName: "ForkGov",
  functionName: "delegate-vote",
  functionArgs: [
    principalCV("SP3FGQ8Z7JY9BWYZ5WM53E0M9FK7TGNQ01ZZFBBS"), // delegatee
  ],
  senderKey: VOTER_PRIVATE_KEY,
  network,
});
```

### 5. Finalize a Proposal (after voting window)

```typescript
import { makeContractCall, uintCV } from "@stacks/transactions";

const tx = await makeContractCall({
  contractAddress: "ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM",
  contractName: "ForkGov",
  functionName: "finalize-proposal",
  functionArgs: [uintCV(1)],
  senderKey: ANY_PRIVATE_KEY, // permissionless
  network,
});
```

### 6. Check Consensus Status (Read-Only)

```typescript
import { callReadOnlyFunction, uintCV, cvToJSON } from "@stacks/transactions";

const result = await callReadOnlyFunction({
  contractAddress: "ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM",
  contractName: "ForkGov",
  functionName: "check-consensus",
  functionArgs: [uintCV(1)],
  senderAddress: "SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7",
  network,
});
console.log(cvToJSON(result));
// {
//   "proposal-id": 1,
//   "votes-for": 750000,
//   "votes-against": 150000,
//   "votes-abstain": 50000,
//   "total-votes-cast": 950000,
//   "required-quorum": 200000,
//   "quorum-met": true,
//   "majority-met": true,
//   "consensus-reached": true
// }
```

---

## Contract Functions

### Admin Functions

#### `set-admin`

Transfers contract administration rights to a new principal.

```clarity
(define-public (set-admin (new-admin principal)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `new-admin` | `principal` | The Stacks address that will assume admin rights |

- **Access**: Current admin only
- **Returns**: `(ok true)` on success
- **Errors**: `ERR-NOT-AUTHORIZED` (u100)

---

#### `set-role`

Assigns or revokes a named role for any principal.

```clarity
(define-public (set-role (target principal) (role uint) (active bool)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `target` | `principal` | The address to assign or revoke the role for |
| `role` | `uint` | Role code: `u1` (ADMIN), `u2` (PROPOSER), `u3` (VOTER) |
| `active` | `bool` | `true` to grant, `false` to revoke |

- **Access**: Admin only
- **Returns**: `(ok true)` on success
- **Errors**: `ERR-NOT-AUTHORIZED` (u100)

---

#### `set-voting-period`

Updates the number of Stacks blocks a proposal remains open for voting.

```clarity
(define-public (set-voting-period (blocks uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `blocks` | `uint` | Voting window length in blocks (must be greater than zero) |

- **Access**: Admin only
- **Returns**: `(ok true)` on success
- **Errors**: `ERR-NOT-AUTHORIZED` (u100), `ERR-INVALID-WEIGHT` (u109)
- **Note**: Changes apply to proposals submitted after the update; existing proposals are unaffected.

---

#### `set-quorum-threshold`

Updates the minimum participating weight required for a valid vote, expressed in basis points out of 1,000.

```clarity
(define-public (set-quorum-threshold (bps uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `bps` | `uint` | Basis points (1-1000). Example: `200` = 20% |

- **Access**: Admin only
- **Returns**: `(ok true)` on success
- **Errors**: `ERR-NOT-AUTHORIZED` (u100), `ERR-INVALID-WEIGHT` (u109)

---

#### `set-approval-threshold`

Updates the minimum for-vote share required for a proposal to succeed, expressed in basis points out of 1,000.

```clarity
(define-public (set-approval-threshold (bps uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `bps` | `uint` | Basis points (1-1000). Example: `667` = 66.7% |

- **Access**: Admin only
- **Returns**: `(ok true)` on success
- **Errors**: `ERR-NOT-AUTHORIZED` (u100), `ERR-INVALID-WEIGHT` (u109)

---

#### `register-voter`

Registers a principal as a voter and assigns their base voting weight. Can also be called again to update the weight of an existing voter.

```clarity
(define-public (register-voter (voter principal) (weight uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `voter` | `principal` | Address to register |
| `weight` | `uint` | Base voting weight (1 to 1,000,000) |

- **Access**: Admin only
- **Returns**: `(ok true)` on success
- **Errors**: `ERR-NOT-AUTHORIZED` (u100), `ERR-ZERO-WEIGHT` (u112), `ERR-INVALID-WEIGHT` (u109)
- **Note**: Re-registering an existing voter adjusts `total-voting-supply` to reflect the weight delta.

---

### Proposal Functions

#### `submit-proposal`

Creates a new BIP-style upgrade proposal. The proposal enters ACTIVE status immediately with a voting window starting at the next block.

```clarity
(define-public (submit-proposal
    (bip-number (string-ascii 16))
    (title (string-ascii 128))
    (description-hash (buff 32))
  ) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `bip-number` | `(string-ascii 16)` | BIP identifier string, e.g. `"BIP-042"` |
| `title` | `(string-ascii 128)` | Short human-readable title |
| `description-hash` | `(buff 32)` | SHA-256 hash of the full off-chain specification document |

- **Access**: Admin or PROPOSER role
- **Returns**: `(ok uint)` where `uint` is the assigned proposal ID
- **Errors**: `ERR-NOT-AUTHORIZED` (u100)

---

#### `cancel-proposal`

Cancels an active proposal by moving it to the DEFEATED status.

```clarity
(define-public (cancel-proposal (proposal-id uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to cancel |

- **Access**: Admin or the original proposer
- **Returns**: `(ok true)` on success
- **Errors**: `ERR-NOT-AUTHORIZED` (u100), `ERR-PROPOSAL-NOT-FOUND` (u101), `ERR-INVALID-STATUS` (u102)

---

### Delegation Functions

#### `delegate-vote`

Delegates the caller's voting weight to another registered principal. If the caller had a previous delegation, it is automatically revoked before the new one is set.

```clarity
(define-public (delegate-vote (to principal)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `to` | `principal` | Address of the intended delegatee |

- **Access**: Registered voters only
- **Returns**: `(ok true)` on success
- **Errors**: `ERR-NOT-AUTHORIZED` (u100), `ERR-SELF-DELEGATE` (u113), `ERR-DELEGATION-LOOP` (u108)
- **Note**: Only one level of direct loop detection is performed (A->B where B->A). Multi-hop loops are not checked.

---

#### `revoke-delegation`

Removes an existing delegation, returning the voter to self-voting mode.

```clarity
(define-public (revoke-delegation) ...)
```

- **Access**: Registered voters only
- **Returns**: `(ok true)` on success (also returns `(ok true)` if no delegation was active)
- **Errors**: `ERR-NOT-AUTHORIZED` (u100)

---

### Voting Functions

#### `cast-vote`

Casts a weighted vote signal on an active proposal.

```clarity
(define-public (cast-vote (proposal-id uint) (signal uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to vote on |
| `signal` | `uint` | `u1` (FOR), `u2` (AGAINST), or `u3` (ABSTAIN) |

- **Access**: Any principal with an effective weight greater than zero
- **Returns**: `(ok true)` on success
- **Errors**: `ERR-PROPOSAL-NOT-FOUND` (u101), `ERR-VOTING-CLOSED` (u103), `ERR-ALREADY-VOTED` (u104), `ERR-INVALID-SIGNAL` (u105), `ERR-ZERO-WEIGHT` (u112)
- **Weight Calculation**: Effective weight = caller's base weight + weight delegated to caller by others. If the caller has delegated their own weight away, effective weight is zero.

---

### Finalization Functions

#### `finalize-proposal`

Evaluates a proposal after its voting window closes and transitions it to either SUCCEEDED or DEFEATED.

```clarity
(define-public (finalize-proposal (proposal-id uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to finalize |

- **Access**: Permissionless (any caller)
- **Returns**: `(ok true)` if consensus was reached, `(ok false)` if the proposal was defeated
- **Errors**: `ERR-PROPOSAL-NOT-FOUND` (u101), `ERR-INVALID-STATUS` (u102), `ERR-PROPOSAL-STILL-ACTIVE` (u110)
- **Consensus Logic**:
  - Quorum check: `total-votes-cast >= (total-voting-supply * quorum-threshold / 1000)`
  - Approval check: `votes-for * 1000 >= total-votes-cast * approval-threshold`
  - Both conditions must be true for a SUCCEEDED outcome.

---

#### `execute-proposal`

Marks a SUCCEEDED proposal as EXECUTED. Intended to record that the off-chain or protocol-level action has been carried out.

```clarity
(define-public (execute-proposal (proposal-id uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to execute |

- **Access**: Admin only
- **Returns**: `(ok true)` on success
- **Errors**: `ERR-NOT-AUTHORIZED` (u100), `ERR-PROPOSAL-NOT-FOUND` (u101), `ERR-INVALID-STATUS` (u102)

---

### Read-Only Functions

#### `get-proposal`

Returns the full proposal record for a given ID.

```clarity
(define-read-only (get-proposal (proposal-id uint)) ...)
```

**Returns**: `(optional { proposer, bip-number, title, description-hash, start-block, end-block, status, votes-for, votes-against, votes-abstain, total-votes-cast })`

---

#### `get-vote`

Returns the vote record for a specific voter on a specific proposal.

```clarity
(define-read-only (get-vote (proposal-id uint) (voter principal)) ...)
```

**Returns**: `(optional { signal, weight-used, block-cast })`

---

#### `get-voter`

Returns the voter registry entry for a principal.

```clarity
(define-read-only (get-voter (voter principal)) ...)
```

**Returns**: `(optional { weight, delegate, role })`

---

#### `get-voting-weight`

Returns the effective voting weight for a principal, accounting for delegations.

```clarity
(define-read-only (get-voting-weight (voter principal)) ...)
```

**Returns**: `(ok uint)` where `uint` is the effective weight

---

#### `get-received-delegation`

Returns the total weight that has been delegated to a principal by other voters.

```clarity
(define-read-only (get-received-delegation (delegatee principal)) ...)
```

**Returns**: `uint` (defaults to `u0` if no delegations have been received)

---

#### `get-governance-params`

Returns all current governance parameters and contract state in a single call.

```clarity
(define-read-only (get-governance-params) ...)
```

**Returns**:
```
{
  voting-period: uint,
  quorum-threshold: uint,
  approval-threshold: uint,
  total-supply: uint,
  proposal-count: uint,
  admin: principal
}
```

---

#### `check-consensus`

Computes the current consensus status of a proposal without modifying state. Useful for dashboards and off-chain tooling.

```clarity
(define-read-only (check-consensus (proposal-id uint)) ...)
```

**Returns** `(ok { proposal-id, status, votes-for, votes-against, votes-abstain, total-votes-cast, required-quorum, quorum-met, majority-met, consensus-reached })` or `ERR-PROPOSAL-NOT-FOUND`.

---

#### `is-registered-voter`

Returns `true` if a principal is present in the voter registry.

```clarity
(define-read-only (is-registered-voter (voter principal)) ...)
```

**Returns**: `bool`

---

#### `check-role`

Returns `true` if a principal holds a given role.

```clarity
(define-read-only (check-role (target principal) (role uint)) ...)
```

**Returns**: `bool`

---

## Deployment Guide

### 1. Configure the Project

Review `ForkGov_contract/Clarinet.toml`. The contract is pre-configured with:

```toml
[contracts.ForkGov]
path = 'contracts/ForkGov.clar'
clarity_version = 3
epoch = 'latest'
```

### 2. Local Deployment via Clarinet Console

Start an interactive Clarinet session for manual testing:

```bash
cd ForkGov_contract
clarinet console
```

Inside the console, the deployer address (`tx-sender`) automatically becomes the contract admin.

### 3. Deploy to Stacks Testnet

```bash
clarinet deployments generate --testnet
clarinet deployments apply -p deployments/testnet.plan.yaml
```

### 4. Deploy to Stacks Mainnet

```bash
clarinet deployments generate --mainnet
clarinet deployments apply -p deployments/mainnet.plan.yaml
```

### 5. Post-Deployment Setup

After deployment, perform the following setup steps via contract calls from the admin address:

1. **Register initial voters** with their respective voting weights using `register-voter`.
2. **Assign PROPOSER roles** to authorized proposers using `set-role`.
3. **Verify governance parameters** with `get-governance-params` and adjust if needed using `set-voting-period`, `set-quorum-threshold`, and `set-approval-threshold`.
4. **Verify total voting supply** by calling `get-governance-params` after all voters are registered.

### 6. Typical Governance Workflow

```
Admin registers voters
        |
Proposer calls submit-proposal
        |
Voters call cast-vote (or delegate-vote to a representative)
        |
After end-block: anyone calls finalize-proposal
        |
If SUCCEEDED: Admin calls execute-proposal to record execution
```

---

## Security Notes

### Admin Key Management

The `contract-admin` variable controls the most privileged operations in the contract: voter registration, parameter updates, role assignments, and proposal execution. The admin key should be held in cold storage or a multi-signature wallet. Use `set-admin` to transfer control to a multisig contract after initial setup.

### Delegation Loop Detection

The contract detects and rejects direct two-party delegation loops (A delegates to B where B already delegates to A). It does not detect loops of length three or more. In practice, the admin should vet delegation chains and voter registration to prevent deep delegation graphs.

### Weight Boundaries

Voting weights are bounded between `u1` and `u1,000,000`. Re-registering a voter correctly adjusts the `total-voting-supply` to prevent inflation or deflation of the quorum denominator. Ensure voter re-registration is performed carefully in production.

### Integer Arithmetic

All arithmetic uses unsigned integers. The finalization check uses the expression `votes-for * 1000 >= total-votes-cast * approval-threshold` to avoid integer division truncation. Overflow is not possible in practice given the `MAX-VOTING-WEIGHT` cap of `u1,000,000` and a realistic voter count.

### Proposal Hash Integrity

The `description-hash` field is a 32-byte buffer committing the proposal to an off-chain document. The contract does not verify the hash against any oracle. It is the responsibility of participants and frontends to verify that the on-chain hash matches the document being presented before casting votes.

### Single-Level Delegation

When a voter delegates their weight to a delegatee, only the base weight of the delegating voter is forwarded. Delegations are not transitive: if A delegates to B and B delegates to C, B's effective weight (including A's delegation) does not automatically flow to C. Each voter's effective weight is calculated as their own base weight plus any weight directly delegated to them.

### No Token Lock-Up

ForkGov is a signaling and consensus validation layer; it does not lock or transfer STX or any fungible token. Voting weight is an abstract quantity maintained in an admin-controlled registry. Economic enforcement of governance outcomes must be implemented at the protocol or application layer.

### Clarinet Static Analysis

The project is configured with Clarinet's `check_checker` analysis pass. While `strict`, `trusted_sender`, and `trusted_caller` flags are disabled by default, enabling stricter analysis before mainnet deployment is recommended to surface any additional access-control warnings.
