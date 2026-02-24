# AlloySig

On-chain certification layer for precious metal purity and provenance. AlloySig mints quality-derivative tokens on the Stacks blockchain, each backed by a verifiable assay record submitted by an accredited certification body.

---

## Features

- **Assayer Registry** — Contract owner registers, suspends, and reinstates approved certification labs.
- **Assay Submission** — Approved assayers submit raw certification data: metal type, purity (parts per thousand), gross weight, lot reference, and provenance origin.
- **Two-Step Verification** — Contract owner independently verifies (or revokes) each assay before a token can be minted, providing a quality gate between submission and issuance.
- **One-to-One Minting** — Each verified assay backs exactly one quality-derivative token. Tokens store metal type, purity, and calculated fine weight in milligrams.
- **Transfers and Approvals** — Per-token spender approvals and blanket operator approvals, consistent with standard NFT delegation patterns.
- **Burn** — Token owner or approved operator can permanently retire a token, decrementing total supply.
- **Transfer Lock** — Contract owner can freeze transfers on individual tokens to support regulatory holds.
- **Read-Only Queries** — Full introspection of assayers, assay records, tokens, approvals, and supply counters.

---

## Supported Metal Types

| Code  | Metal    |
|-------|----------|
| XAU   | Gold     |
| XAG   | Silver   |
| XPT   | Platinum |
| XPD   | Palladium|
| XCU   | Copper   |
| OTH   | Other    |

Purity is expressed in parts per thousand (1–1000). Common benchmarks: 999 = fine gold/silver, 925 = sterling silver, 750 = 18k gold.

---

## Contract Functions

### Assayer Management

#### `register-assayer`
```
(register-assayer assayer principal, name string-ascii 64, accred-id string-ascii 32)
```
Registers a new assayer. Only callable by the contract owner. Fails if the principal is already registered.

#### `suspend-assayer`
```
(suspend-assayer assayer principal)
```
Suspends an active assayer, blocking any further assay submissions from that principal. Owner only.

#### `reinstate-assayer`
```
(reinstate-assayer assayer principal)
```
Restores a suspended assayer to active status. Owner only.

---

### Assay Submission

#### `submit-assay`
```
(submit-assay metal string-ascii 3, purity uint, gross-weight uint, lot-ref string-ascii 64, origin string-ascii 64)
```
Called by an approved, non-suspended assayer. Records metal type, purity (1–1000), gross weight in milligrams, external lot reference, and provenance string. Automatically calculates fine weight as `gross-weight * purity / 1000`. Returns the new assay ID.

---

### Assay Verification

#### `verify-assay`
```
(verify-assay assay-id uint)
```
Marks an assay record as verified, enabling token minting against it. Owner only. Fails if the assay has been revoked.

#### `revoke-assay`
```
(revoke-assay assay-id uint)
```
Permanently revokes an assay record, clearing its verified flag and preventing any future minting. Owner only.

---

### Minting

#### `mint-token`
```
(mint-token assay-id uint, recipient principal)
```
Mints a quality-derivative token backed by a verified, non-revoked assay. Only the assayer who submitted the record or the contract owner may call this. Each assay may back at most one token. Returns the new token ID.

---

### Transfers and Approvals

#### `transfer`
```
(transfer token-id uint, from principal, to principal)
```
Transfers a token from `from` to `to`. Caller must be the owner, an approved spender, or an approved operator. Fails if the token is burned or transfer-locked.

#### `approve`
```
(approve token-id uint, spender principal, approved bool)
```
Grants or revokes a specific principal's ability to transfer a single token. Caller must be the token owner or an operator.

#### `set-operator-approval`
```
(set-operator-approval operator principal, approved bool)
```
Grants or revokes an operator's blanket approval over all tokens owned by the caller.

---

### Burn

#### `burn`
```
(burn token-id uint)
```
Permanently marks a token as burned and decrements total supply. Callable by the token owner or an approved operator.

---

### Transfer Lock

#### `set-transfer-lock`
```
(set-transfer-lock token-id uint, locked bool)
```
Freezes or unfreezes transfers for a specific token. Owner only. Useful for regulatory or compliance holds.

---

### Read-Only Queries

| Function | Parameters | Returns |
|---|---|---|
| `get-assayer` | `assayer principal` | Assayer record or none |
| `get-assay` | `assay-id uint` | Full assay record or none |
| `get-token-for-assay` | `assay-id uint` | Token ID mapping or none |
| `get-token` | `token-id uint` | Full token record or none |
| `get-token-owner` | `token-id uint` | Owner principal or none |
| `get-token-approval` | `token-id uint, spender principal` | bool |
| `get-operator-approval` | `owner principal, operator principal` | bool |
| `get-total-supply` | — | uint |
| `get-next-assay-id` | — | uint |
| `get-next-token-id` | — | uint |
| `get-token-assay-summary` | `token-id uint` | Metal, purity, fine-weight, assay-id, minted-at, burned |

---

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-NOT-OWNER | Caller is not the contract owner |
| u101 | ERR-NOT-AUTHORIZED | Caller is not an approved assayer or permitted minter |
| u102 | ERR-ASSAY-NOT-FOUND | No assay record exists for the given ID |
| u103 | ERR-ASSAY-ALREADY-EXISTS | Assay already registered, or assay already backed a token |
| u104 | ERR-TOKEN-NOT-FOUND | No token exists for the given ID |
| u105 | ERR-INVALID-PURITY | Purity value outside 1–1000 range |
| u106 | ERR-INVALID-WEIGHT | Gross weight must be greater than zero |
| u107 | ERR-INVALID-METAL | Unrecognized metal type code |
| u108 | ERR-ASSAY-REVOKED | Assay has been revoked |
| u109 | ERR-TOKEN-BURNED | Token has already been burned |
| u110 | ERR-NOT-TOKEN-OWNER | Caller is not the token owner or an approved operator |
| u111 | ERR-ASSAYER-NOT-FOUND | No assayer registered for this principal |
| u112 | ERR-ASSAYER-SUSPENDED | Assayer is currently suspended |
| u113 | ERR-TRANSFER-LOCKED | Token transfers are locked |
| u114 | ERR-INVALID-RECIPIENT | Recipient cannot be the contract itself |
| u115 | ERR-ASSAY-UNVERIFIED | Assay has not been verified by the contract owner |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later
- [Node.js](https://nodejs.org/) 18+ (optional, for test scripts)

### Setup

1. Clone the repository:
   ```sh
   git clone https://github.com/your-org/alloysig.git
   cd alloysig
   ```

2. Install Clarinet if you have not already:
   ```sh
   brew install clarinet
   ```
   Or follow the [official installation guide](https://docs.hiro.so/clarinet/getting-started).

3. Verify the project:
   ```sh
   clarinet check
   ```

4. Run tests:
   ```sh
   clarinet test
   ```

5. Open an interactive console against the contract:
   ```sh
   clarinet console
   ```

---

## Deployment

### Local Devnet

Start a local Stacks devnet and deploy all contracts:

```sh
clarinet devnet start
```

### Testnet

1. Ensure your `Clarinet.toml` deployment plan targets testnet and your deployer account is funded with STX from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Deploy:
   ```sh
   clarinet deployments apply --testnet
   ```

### Mainnet

1. Review and finalize the deployment plan in `deployments/default.mainnet-plan.yaml`.

2. Deploy:
   ```sh
   clarinet deployments apply --mainnet
   ```

After deployment, the `tx-sender` of the deploy transaction becomes `CONTRACT-OWNER`. All assayer registration and assay verification actions must originate from that address.

---

## Workflow Overview

```
Owner registers assayer
        |
Assayer submits assay record  -->  submit-assay  -->  assay-id
        |
Owner verifies assay          -->  verify-assay
        |
Assayer or Owner mints token  -->  mint-token    -->  token-id
        |
Token transferred / approved / burned by owner or operator
```

---

## License

MIT