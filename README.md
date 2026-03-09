# EvictionVault (Hardened Version)

This repository contains a hardened implementation of the `EvictionVault` contract compared to the original monolithic version you shared.

The current system is split into:
- `EvictionVault` (core vault + multisig flow)
- `AccessControl` (owner/admin role management)
- `TimelockController` (delayed execution controller)
- `MerkleProofLib` (local merkle proof processing)

## Current Architecture

### 1. `EvictionVault`
Main user-facing contract:
- Accepts ETH deposits via `receive()` and `deposit()`
- Tracks per-user balances in `balances`
- Handles user `withdraw` and merkle-based `claim`
- Manages multisig transaction submission/confirmation/execution
- Integrates timelock scheduling and execution via `TimelockController`
- Exposes pause/unpause controls

### 2. `AccessControl`
Role system used by `EvictionVault` and `TimelockController`:
- `OWNER_ROLE`
- `ADMIN_ROLE`
- `PAUSER_ROLE` (defined but not currently used directly by `EvictionVault`)

`initialOwner` receives `OWNER_ROLE` and `ADMIN_ROLE` at deployment.

### 3. `TimelockController`
Tracks scheduled operations:
- `schedule(target, value, data) -> operationId`
- `execute(operationId)` after delay
- `cancel(operationId)`

Authorized callers are:
- the vault (`VAULT`)
- accounts with `ADMIN_ROLE`

## Original vs Current: Security Fix Matrix

| Area | Original Code | Current Code |
|---|---|---|
| `setMerkleRoot` access | Callable by anyone | Restricted by `onlyOwner` (`OWNER_ROLE`) |
| Emergency drain | `emergencyWithdrawAll()` publicly drained full balance | Function removed |
| Pause authority | Any multisig owner (`isOwner`) could pause/unpause | Restricted to owner role via `AccessControl` |
| `receive()` accounting | Used `tx.origin` | Uses `msg.sender` |
| ETH transfer primitive | `withdraw` and `claim` used `.transfer()` | Switched to low-level `.call{value: ...}("")` with success checks |
| Timelock usage | Manual `executionTime`, controller not integrated | Real controller scheduling/execution integrated with operation IDs |
| Timelock bypass (`threshold == 1`) | Could execute immediately (default `executionTime == 0`) | Submission auto-schedules timelock when confirmations already meet threshold |
| Non-existent tx confirmation | Could confirm default/uninitialized tx IDs | `confirmTransaction`/`executeTransaction` now require tx existence |
| Signature helper | `verifySignature` used `MerkleProof.recover` (invalid for OZ MerkleProof) | Removed from current interface/implementation |
| Unused anti-replay map | `usedHashes` present but unused | Removed |

## Multisig + Timelock Flow (Current)

1. Multisig owner calls `submitTransaction(to, value, data)`.
2. Tx is stored with one confirmation from submitter.
3. If confirmations already satisfy threshold (e.g. threshold = 1), vault schedules timelock immediately.
4. Other multisig owners call `confirmTransaction(txId)` until threshold is reached.
5. On threshold hit, vault schedules a timelock operation that calls back into `executeScheduledTransaction(txId)`.
6. Anyone may call `executeTransaction(txId)` once delay has elapsed.
7. `TimelockController.execute(operationId)` triggers vault callback.
8. Vault validates tx state, marks `executed = true`, then performs final external call with value/data.

This guarantees delayed execution while keeping ETH movement in the vault contract (not the timelock contract).

## Access Model

### Owner-gated (role-based)
- `setMerkleRoot`
- `pause`
- `unpause`

### Multisig-owner-gated
- `submitTransaction`
- `confirmTransaction`

### Timelock-only callback
- `executeScheduledTransaction` can only be called by `TimelockController`.

### Permissionless trigger
- `executeTransaction` can be called by any address after confirmations + timelock conditions are met.

## State and Storage Notes

- `totalVaultValue` tracks accounting value, updated on deposit/withdraw/claim.
- Merkle claims are one-time per address via `claimed[address]`.
- Multisig tx now stores `timelockOperationId` for linkage with `TimelockController`.
- `executionTime` is set when operation is scheduled and is used as a pre-check before timelock execution.

## Test Coverage (Current)

`test/EvictionVault.t.sol` covers:
- Merkle root ownership restrictions
- Pause/unpause owner restrictions
- Multisig transaction submission
- Pause blocking withdrawals
- Timelock-enforced execution
- `threshold == 1` still requiring timelock delay

Run tests:

```bash
forge test --offline
```

## File Map

- `src/EvictionVault.sol`: main vault and multisig logic
- `src/access/AccessControl.sol`: role/ownership management
- `src/timelock/TimelockController.sol`: operation scheduling and delayed execution
- `src/access/MerkleProofLib.sol`: merkle proof processing
- `src/interfaces/IEvictionVault.sol`: main contract interface
- `src/interfaces/ITimelockController.sol`: timelock interface
- `test/EvictionVault.t.sol`: integration and security-focused tests

## Remaining Trust Assumptions / Design Tradeoffs

- `setMerkleRoot` remains centralized to owner role (intended governance control).
- Owner can pause/unpause protocol operations.
- Timelock duration is fixed at `1 hours` in controller constant.
- Anyone can execute a matured, confirmed operation; this is intentional for liveness.
