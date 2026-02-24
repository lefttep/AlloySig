;; AlloySig - On-chain certification layer for precious metal purity and provenance.
;; Mints quality-derivative tokens backed by verifiable assay data.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-OWNER             (err u100))
(define-constant ERR-NOT-AUTHORIZED        (err u101))
(define-constant ERR-ASSAY-NOT-FOUND       (err u102))
(define-constant ERR-ASSAY-ALREADY-EXISTS  (err u103))
(define-constant ERR-TOKEN-NOT-FOUND       (err u104))
(define-constant ERR-INVALID-PURITY        (err u105))
(define-constant ERR-INVALID-WEIGHT        (err u106))
(define-constant ERR-INVALID-METAL         (err u107))
(define-constant ERR-ASSAY-REVOKED         (err u108))
(define-constant ERR-TOKEN-BURNED          (err u109))
(define-constant ERR-NOT-TOKEN-OWNER       (err u110))
(define-constant ERR-ASSAYER-NOT-FOUND     (err u111))
(define-constant ERR-ASSAYER-SUSPENDED     (err u112))
(define-constant ERR-TRANSFER-LOCKED       (err u113))
(define-constant ERR-INVALID-RECIPIENT     (err u114))
(define-constant ERR-ASSAY-UNVERIFIED      (err u115))

;; Purity scale: parts per thousand (0-1000)
;; e.g. 999 = 99.9% pure (fine gold/silver), 925 = sterling silver, 750 = 18k gold
(define-constant MAX-PURITY u1000)
(define-constant MIN-PURITY u1)

;; Metal type codes (ASCII identifiers stored as strings)
(define-constant METAL-GOLD    "XAU")
(define-constant METAL-SILVER  "XAG")
(define-constant METAL-PLAT    "XPT")
(define-constant METAL-PALL    "XPD")
(define-constant METAL-COPPER  "XCU")
(define-constant METAL-OTHER   "OTH")

;; ============================================================
;; DATA MAPS AND VARS
;; ============================================================

;; Registry of approved assayers (labs / certification bodies)
(define-map assayers
  { assayer: principal }
  {
    name:             (string-ascii 64),
    accreditation-id: (string-ascii 32),
    registered-at:    uint,
    suspended:        bool
  }
)

;; Assay records: raw certification data submitted by an assayer
(define-map assay-records
  { assay-id: uint }
  {
    assayer:      principal,
    metal:        (string-ascii 3),   ;; XAU / XAG / XPT / XPD / XCU / OTH
    purity:       uint,               ;; parts per thousand
    gross-weight: uint,               ;; milligrams
    fine-weight:  uint,               ;; milligrams (gross * purity / 1000)
    lot-ref:      (string-ascii 64),  ;; external lot / bar reference
    origin:       (string-ascii 64),  ;; mine / refinery provenance string
    assay-date:   uint,               ;; Stacks block height at assay submission
    verified:     bool,               ;; confirmed by contract owner
    revoked:      bool                ;; invalidated after minting
  }
)

;; Track which assay IDs have been used to mint tokens (one-to-one)
(define-map assay-to-token
  { assay-id: uint }
  { token-id: uint }
)

;; Quality-derivative token records
(define-map tokens
  { token-id: uint }
  {
    owner:           principal,
    assay-id:        uint,
    metal:           (string-ascii 3),
    purity:          uint,
    fine-weight:     uint,            ;; milligrams of fine metal represented
    minted-at:       uint,            ;; stacks-block-height at mint
    transfer-locked: bool,            ;; issuer can freeze transfers
    burned:          bool
  }
)

;; Token approvals (per-token spender approval)
(define-map token-approvals
  { token-id: uint, spender: principal }
  { approved: bool }
)

;; Operator approvals (owner grants operator full control over all their tokens)
(define-map operator-approvals
  { owner: principal, operator: principal }
  { approved: bool }
)

;; Counters
(define-data-var next-assay-id uint u1)
(define-data-var next-token-id uint u1)

;; Total token supply (excludes burned tokens)
(define-data-var total-supply uint u0)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-approved-assayer (assayer principal))
  (match (map-get? assayers { assayer: assayer })
    entry (not (get suspended entry))
    false
  )
)

(define-private (valid-metal (metal (string-ascii 3)))
  (or
    (is-eq metal METAL-GOLD)
    (is-eq metal METAL-SILVER)
    (is-eq metal METAL-PLAT)
    (is-eq metal METAL-PALL)
    (is-eq metal METAL-COPPER)
    (is-eq metal METAL-OTHER)
  )
)

(define-private (calc-fine-weight (gross uint) (purity uint))
  ;; fine-weight = gross * purity / 1000
  (/ (* gross purity) u1000)
)

(define-private (is-token-owner-or-operator (token-id uint) (caller principal))
  (match (map-get? tokens { token-id: token-id })
    token
      (let ((owner (get owner token)))
        (or
          (is-eq caller owner)
          (default-to false
            (get approved
              (map-get? operator-approvals { owner: owner, operator: caller })
            )
          )
          (default-to false
            (get approved
              (map-get? token-approvals { token-id: token-id, spender: caller })
            )
          )
        )
      )
    false
  )
)

;; ============================================================
;; ASSAYER MANAGEMENT (owner only)
;; ============================================================

;; Register a new assayer / certification lab
(define-public (register-assayer
    (assayer   principal)
    (name      (string-ascii 64))
    (accred-id (string-ascii 32))
  )
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (is-none (map-get? assayers { assayer: assayer })) ERR-ASSAY-ALREADY-EXISTS)
    (map-set assayers
      { assayer: assayer }
      {
        name:             name,
        accreditation-id: accred-id,
        registered-at:    stacks-block-height,
        suspended:        false
      }
    )
    (ok true)
  )
)

;; Suspend an assayer (blocks new assay submissions)
(define-public (suspend-assayer (assayer principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? assayers { assayer: assayer })
      entry
        (begin
          (map-set assayers
            { assayer: assayer }
            (merge entry { suspended: true })
          )
          (ok true)
        )
      ERR-ASSAYER-NOT-FOUND
    )
  )
)

;; Reinstate a previously suspended assayer
(define-public (reinstate-assayer (assayer principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? assayers { assayer: assayer })
      entry
        (begin
          (map-set assayers
            { assayer: assayer }
            (merge entry { suspended: false })
          )
          (ok true)
        )
      ERR-ASSAYER-NOT-FOUND
    )
  )
)

;; ============================================================
;; ASSAY SUBMISSION
;; ============================================================

;; An approved assayer submits a new assay record for a metal lot
(define-public (submit-assay
    (metal        (string-ascii 3))
    (purity       uint)
    (gross-weight uint)
    (lot-ref      (string-ascii 64))
    (origin       (string-ascii 64))
  )
  (let
    (
      (assay-id (var-get next-assay-id))
      (fine-wt  (calc-fine-weight gross-weight purity))
    )
    (asserts! (is-approved-assayer tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (valid-metal metal)             ERR-INVALID-METAL)
    (asserts! (and (>= purity MIN-PURITY) (<= purity MAX-PURITY)) ERR-INVALID-PURITY)
    (asserts! (> gross-weight u0)             ERR-INVALID-WEIGHT)
    (map-set assay-records
      { assay-id: assay-id }
      {
        assayer:      tx-sender,
        metal:        metal,
        purity:       purity,
        gross-weight: gross-weight,
        fine-weight:  fine-wt,
        lot-ref:      lot-ref,
        origin:       origin,
        assay-date:   stacks-block-height,
        verified:     false,
        revoked:      false
      }
    )
    (var-set next-assay-id (+ assay-id u1))
    (ok assay-id)
  )
)

;; ============================================================
;; ASSAY VERIFICATION (owner only)
;; ============================================================

;; Contract owner verifies an assay record before a token can be minted
(define-public (verify-assay (assay-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? assay-records { assay-id: assay-id })
      record
        (begin
          (asserts! (not (get revoked record)) ERR-ASSAY-REVOKED)
          (map-set assay-records
            { assay-id: assay-id }
            (merge record { verified: true })
          )
          (ok true)
        )
      ERR-ASSAY-NOT-FOUND
    )
  )
)

;; Contract owner revokes a previously submitted assay
(define-public (revoke-assay (assay-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? assay-records { assay-id: assay-id })
      record
        (begin
          (map-set assay-records
            { assay-id: assay-id }
            (merge record { verified: false, revoked: true })
          )
          (ok true)
        )
      ERR-ASSAY-NOT-FOUND
    )
  )
)

;; ============================================================
;; MINTING
;; ============================================================

;; Mint a quality-derivative token backed by a verified assay record.
;; Only the assayer who submitted the record (or the contract owner) may mint.
(define-public (mint-token (assay-id uint) (recipient principal))
  (let
    (
      (token-id (var-get next-token-id))
    )
    (asserts! (not (is-eq recipient (as-contract tx-sender))) ERR-INVALID-RECIPIENT)
    (match (map-get? assay-records { assay-id: assay-id })
      record
        (begin
          (asserts! (get verified record)      ERR-ASSAY-UNVERIFIED)
          (asserts! (not (get revoked record)) ERR-ASSAY-REVOKED)
          ;; Only the submitting assayer or contract owner may mint
          (asserts!
            (or (is-eq tx-sender (get assayer record)) (is-owner))
            ERR-NOT-AUTHORIZED
          )
          ;; Each assay may back at most one token
          (asserts! (is-none (map-get? assay-to-token { assay-id: assay-id })) ERR-ASSAY-ALREADY-EXISTS)
          (map-set tokens
            { token-id: token-id }
            {
              owner:           recipient,
              assay-id:        assay-id,
              metal:           (get metal record),
              purity:          (get purity record),
              fine-weight:     (get fine-weight record),
              minted-at:       stacks-block-height,
              transfer-locked: false,
              burned:          false
            }
          )
          (map-set assay-to-token { assay-id: assay-id } { token-id: token-id })
          (var-set next-token-id (+ token-id u1))
          (var-set total-supply  (+ (var-get total-supply) u1))
          (ok token-id)
        )
      ERR-ASSAY-NOT-FOUND
    )
  )
)

;; ============================================================
;; TRANSFERS AND APPROVALS
;; ============================================================

;; Approve a spender to transfer a specific token on behalf of the owner
(define-public (approve (token-id uint) (spender principal) (approved bool))
  (begin
    (asserts! (is-token-owner-or-operator token-id tx-sender) ERR-NOT-TOKEN-OWNER)
    (match (map-get? tokens { token-id: token-id })
      token
        (begin
          (asserts! (not (get burned token)) ERR-TOKEN-BURNED)
          (map-set token-approvals
            { token-id: token-id, spender: spender }
            { approved: approved }
          )
          (ok true)
        )
      ERR-TOKEN-NOT-FOUND
    )
  )
)

;; Grant or revoke operator approval (applies to all tokens owned by caller)
(define-public (set-operator-approval (operator principal) (approved bool))
  (begin
    (map-set operator-approvals
      { owner: tx-sender, operator: operator }
      { approved: approved }
    )
    (ok true)
  )
)

;; Transfer a token to a new owner
(define-public (transfer (token-id uint) (from principal) (to principal))
  (begin
    (asserts! (not (is-eq to (as-contract tx-sender))) ERR-INVALID-RECIPIENT)
    (asserts! (is-token-owner-or-operator token-id tx-sender) ERR-NOT-TOKEN-OWNER)
    (match (map-get? tokens { token-id: token-id })
      token
        (begin
          (asserts! (is-eq (get owner token) from)    ERR-NOT-TOKEN-OWNER)
          (asserts! (not (get burned token))          ERR-TOKEN-BURNED)
          (asserts! (not (get transfer-locked token)) ERR-TRANSFER-LOCKED)
          (map-set tokens
            { token-id: token-id }
            (merge token { owner: to })
          )
          (ok true)
        )
      ERR-TOKEN-NOT-FOUND
    )
  )
)

;; ============================================================
;; BURN
;; ============================================================

;; Burn a token (owner or approved operator only)
(define-public (burn (token-id uint))
  (begin
    (asserts! (is-token-owner-or-operator token-id tx-sender) ERR-NOT-TOKEN-OWNER)
    (match (map-get? tokens { token-id: token-id })
      token
        (begin
          (asserts! (not (get burned token)) ERR-TOKEN-BURNED)
          (map-set tokens
            { token-id: token-id }
            (merge token { burned: true })
          )
          (var-set total-supply (- (var-get total-supply) u1))
          (ok true)
        )
      ERR-TOKEN-NOT-FOUND
    )
  )
)

;; ============================================================
;; TRANSFER LOCK (owner only)
;; ============================================================

;; Lock or unlock transfers for a specific token (e.g. regulatory hold)
(define-public (set-transfer-lock (token-id uint) (locked bool))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (match (map-get? tokens { token-id: token-id })
      token
        (begin
          (asserts! (not (get burned token)) ERR-TOKEN-BURNED)
          (map-set tokens
            { token-id: token-id }
            (merge token { transfer-locked: locked })
          )
          (ok true)
        )
      ERR-TOKEN-NOT-FOUND
    )
  )
)

;; ============================================================
;; READ-ONLY QUERIES
;; ============================================================

;; Get assayer details
(define-read-only (get-assayer (assayer principal))
  (map-get? assayers { assayer: assayer })
)

;; Get a full assay record
(define-read-only (get-assay (assay-id uint))
  (map-get? assay-records { assay-id: assay-id })
)

;; Get the token minted from a given assay (if any)
(define-read-only (get-token-for-assay (assay-id uint))
  (map-get? assay-to-token { assay-id: assay-id })
)

;; Get full token record
(define-read-only (get-token (token-id uint))
  (map-get? tokens { token-id: token-id })
)

;; Get the current owner of a token
(define-read-only (get-token-owner (token-id uint))
  (match (map-get? tokens { token-id: token-id })
    token (some (get owner token))
    none
  )
)

;; Check whether a spender is approved for a specific token
(define-read-only (get-token-approval (token-id uint) (spender principal))
  (default-to false
    (get approved
      (map-get? token-approvals { token-id: token-id, spender: spender })
    )
  )
)

;; Check whether an operator is approved by an owner for all tokens
(define-read-only (get-operator-approval (owner principal) (operator principal))
  (default-to false
    (get approved
      (map-get? operator-approvals { owner: owner, operator: operator })
    )
  )
)

;; Return the current total supply of non-burned tokens
(define-read-only (get-total-supply)
  (var-get total-supply)
)

;; Return the next assay ID that will be issued
(define-read-only (get-next-assay-id)
  (var-get next-assay-id)
)

;; Return the next token ID that will be issued
(define-read-only (get-next-token-id)
  (var-get next-token-id)
)

;; Convenience: return purity and fine-weight summary for a token in one call
(define-read-only (get-token-assay-summary (token-id uint))
  (match (map-get? tokens { token-id: token-id })
    token
      (some {
        metal:       (get metal token),
        purity:      (get purity token),
        fine-weight: (get fine-weight token),
        assay-id:    (get assay-id token),
        minted-at:   (get minted-at token),
        burned:      (get burned token)
      })
    none
  )
)
