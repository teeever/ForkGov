;; title: ForkGov
;; version: 1.0.0
;; summary: Network upgrade protocol with BIP-style governance and community consensus validation primitives
;; description: ForkGov enables on-chain proposal creation, signaling, and community consensus
;;              validation for network upgrade decisions, modeled after the Bitcoin Improvement Proposal
;;              (BIP) process. Stakeholders can submit upgrade proposals, cast weighted votes, delegate
;;              voting power, and finalize outcomes once quorum and super-majority thresholds are met.

;; ============================================================
;; CONSTANTS
;; ============================================================

;; Roles
(define-constant ROLE-ADMIN       u1)
(define-constant ROLE-PROPOSER    u2)
(define-constant ROLE-VOTER       u3)

;; Proposal status codes
(define-constant STATUS-DRAFT     u0)   ;; newly created, not yet open
(define-constant STATUS-ACTIVE    u1)   ;; open for signaling
(define-constant STATUS-SUCCEEDED u2)   ;; passed quorum & super-majority
(define-constant STATUS-DEFEATED  u3)   ;; failed quorum or super-majority
(define-constant STATUS-EXECUTED  u4)   ;; finalized / executed

;; Vote signals
(define-constant SIGNAL-FOR       u1)
(define-constant SIGNAL-AGAINST   u2)
(define-constant SIGNAL-ABSTAIN   u3)

;; Governance parameters (tunable by admin)
(define-constant DEFAULT-VOTING-PERIOD       u1440)  ;; ~10 days at 144 blocks/day
(define-constant DEFAULT-QUORUM-THRESHOLD    u200)   ;; 20.0 % in basis points (out of 1000)
(define-constant DEFAULT-APPROVAL-THRESHOLD  u667)   ;; 66.7 % super-majority (out of 1000)
(define-constant MAX-VOTING-WEIGHT           u1000000)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED       (err u100))
(define-constant ERR-PROPOSAL-NOT-FOUND   (err u101))
(define-constant ERR-INVALID-STATUS       (err u102))
(define-constant ERR-VOTING-CLOSED        (err u103))
(define-constant ERR-ALREADY-VOTED        (err u104))
(define-constant ERR-INVALID-SIGNAL       (err u105))
(define-constant ERR-QUORUM-NOT-MET       (err u106))
(define-constant ERR-BELOW-THRESHOLD      (err u107))
(define-constant ERR-DELEGATION-LOOP      (err u108))
(define-constant ERR-INVALID-WEIGHT       (err u109))
(define-constant ERR-PROPOSAL-STILL-ACTIVE (err u110))
(define-constant ERR-ALREADY-EXECUTED     (err u111))
(define-constant ERR-ZERO-WEIGHT          (err u112))
(define-constant ERR-SELF-DELEGATE        (err u113))

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var proposal-nonce        uint u0)
(define-data-var contract-admin        principal tx-sender)
(define-data-var voting-period         uint DEFAULT-VOTING-PERIOD)
(define-data-var quorum-threshold      uint DEFAULT-QUORUM-THRESHOLD)
(define-data-var approval-threshold    uint DEFAULT-APPROVAL-THRESHOLD)
(define-data-var total-voting-supply   uint u0)   ;; sum of all registered voter weights

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Core proposal record
(define-map proposals
  { proposal-id: uint }
  {
    proposer:         principal,
    bip-number:       (string-ascii 16),   ;; e.g. "BIP-001"
    title:            (string-ascii 128),
    description-hash: (buff 32),           ;; keccak/sha256 of off-chain doc
    start-block:      uint,
    end-block:        uint,
    status:           uint,
    votes-for:        uint,
    votes-against:    uint,
    votes-abstain:    uint,
    total-votes-cast: uint
  }
)

;; Per-voter record for a proposal (prevents double-vote)
(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  {
    signal:      uint,
    weight-used: uint,
    block-cast:  uint
  }
)

;; Voter registry: maps principal -> voting weight
(define-map voter-registry
  { voter: principal }
  {
    weight:    uint,
    delegate:  (optional principal),   ;; delegatee (none = self-votes)
    role:      uint
  }
)

;; Delegation receipts: how much weight principal X has received from others
(define-map delegated-weight
  { delegatee: principal }
  { received: uint }
)

;; Role assignments
(define-map roles
  { principal: principal, role: uint }
  { active: bool }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-admin (caller principal))
  (is-eq caller (var-get contract-admin))
)

(define-private (has-role (caller principal) (role uint))
  (default-to false
    (get active (map-get? roles { principal: caller, role: role })))
)

(define-private (get-effective-weight (voter principal))
  ;; Effective weight = own weight + any weight delegated to this voter,
  ;; UNLESS the voter has delegated their own weight away.
  (let (
    (registry-entry (map-get? voter-registry { voter: voter }))
    (del-entry      (map-get? delegated-weight { delegatee: voter }))
  )
    (match registry-entry
      entry
        (match (get delegate entry)
          delegatee-val u0  ;; voter has delegated away - weight goes to delegatee
          ;; voter votes for themselves - add received delegations
          (+ (get weight entry)
             (default-to u0 (get received del-entry)))
        )
      u0
    )
  )
)

(define-private (proposal-is-active (pid uint))
  (match (map-get? proposals { proposal-id: pid })
    prop
      (and
        (is-eq (get status prop) STATUS-ACTIVE)
        (>= stacks-block-height (get start-block prop))
        (<= stacks-block-height (get end-block prop))
      )
    false
  )
)

;; Basis-point division helper (value * numerator / denominator)
(define-private (bp-pct (value uint) (basis-points uint))
  (/ (* value basis-points) u1000)
)

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

;; Transfer admin rights
(define-public (set-admin (new-admin principal))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (var-set contract-admin new-admin)
    (ok true)
  )
)

;; Assign / revoke a role for a principal
(define-public (set-role (target principal) (role uint) (active bool))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (map-set roles { principal: target, role: role } { active: active })
    (ok true)
  )
)

;; Update governance parameters
(define-public (set-voting-period (blocks uint))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> blocks u0) ERR-INVALID-WEIGHT)
    (var-set voting-period blocks)
    (ok true)
  )
)

(define-public (set-quorum-threshold (bps uint))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (and (> bps u0) (<= bps u1000)) ERR-INVALID-WEIGHT)
    (var-set quorum-threshold bps)
    (ok true)
  )
)

(define-public (set-approval-threshold (bps uint))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (and (> bps u0) (<= bps u1000)) ERR-INVALID-WEIGHT)
    (var-set approval-threshold bps)
    (ok true)
  )
)

;; Register / update a voter and their base weight
(define-public (register-voter (voter principal) (weight uint))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> weight u0)              ERR-ZERO-WEIGHT)
    (asserts! (<= weight MAX-VOTING-WEIGHT) ERR-INVALID-WEIGHT)
    ;; Adjust total supply: remove old weight if re-registering
    (match (map-get? voter-registry { voter: voter })
      existing
        (var-set total-voting-supply
          (+ (- (var-get total-voting-supply) (get weight existing)) weight))
      (var-set total-voting-supply
        (+ (var-get total-voting-supply) weight))
    )
    (map-set voter-registry
      { voter: voter }
      { weight: weight, delegate: none, role: ROLE-VOTER }
    )
    (map-set roles { principal: voter, role: ROLE-VOTER } { active: true })
    (ok true)
  )
)

;; ============================================================
;; PROPOSAL FUNCTIONS
;; ============================================================

;; Create a new BIP-style upgrade proposal
(define-public (submit-proposal
    (bip-number      (string-ascii 16))
    (title           (string-ascii 128))
    (description-hash (buff 32))
  )
  (let (
    (pid (+ (var-get proposal-nonce) u1))
    (start (+ stacks-block-height u1))
    (end   (+ stacks-block-height u1 (var-get voting-period)))
  )
    (asserts!
      (or (is-admin tx-sender) (has-role tx-sender ROLE-PROPOSER))
      ERR-NOT-AUTHORIZED
    )
    (var-set proposal-nonce pid)
    (map-set proposals
      { proposal-id: pid }
      {
        proposer:         tx-sender,
        bip-number:       bip-number,
        title:            title,
        description-hash: description-hash,
        start-block:      start,
        end-block:        end,
        status:           STATUS-ACTIVE,
        votes-for:        u0,
        votes-against:    u0,
        votes-abstain:    u0,
        total-votes-cast: u0
      }
    )
    (ok pid)
  )
)

;; Cancel an active proposal (proposer or admin only)
(define-public (cancel-proposal (proposal-id uint))
  (let (
    (prop (unwrap! (map-get? proposals { proposal-id: proposal-id })
                   ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts!
      (or (is-admin tx-sender) (is-eq tx-sender (get proposer prop)))
      ERR-NOT-AUTHORIZED
    )
    (asserts! (is-eq (get status prop) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (map-set proposals
      { proposal-id: proposal-id }
      (merge prop { status: STATUS-DEFEATED })
    )
    (ok true)
  )
)

;; ============================================================
;; DELEGATION
;; ============================================================

;; Delegate voting power to another address
(define-public (delegate-vote (to principal))
  (let (
    (entry (unwrap! (map-get? voter-registry { voter: tx-sender })
                    ERR-NOT-AUTHORIZED))
  )
    (asserts! (not (is-eq to tx-sender)) ERR-SELF-DELEGATE)
    ;; Prevent trivial delegation loop: delegatee must not already delegate back to sender
    (match (map-get? voter-registry { voter: to })
      target-entry
        (asserts!
          (not (is-eq (get delegate target-entry) (some tx-sender)))
          ERR-DELEGATION-LOOP
        )
      true
    )
    ;; Undo previous delegation if any
    (match (get delegate entry)
      prev-delegatee
        (match (map-get? delegated-weight { delegatee: prev-delegatee })
          prev-rec
            (map-set delegated-weight
              { delegatee: prev-delegatee }
              { received: (- (get received prev-rec) (get weight entry)) }
            )
          true
        )
      true
    )
    ;; Record new delegation
    (map-set voter-registry
      { voter: tx-sender }
      (merge entry { delegate: (some to) })
    )
    (map-set delegated-weight
      { delegatee: to }
      { received:
          (+ (get weight entry)
             (default-to u0
               (get received (map-get? delegated-weight { delegatee: to })))) }
    )
    (ok true)
  )
)

;; Revoke delegation and return to self-voting
(define-public (revoke-delegation)
  (let (
    (entry (unwrap! (map-get? voter-registry { voter: tx-sender })
                    ERR-NOT-AUTHORIZED))
  )
    (match (get delegate entry)
      prev-delegatee
        (begin
          (match (map-get? delegated-weight { delegatee: prev-delegatee })
            prev-rec
              (map-set delegated-weight
                { delegatee: prev-delegatee }
                { received: (- (get received prev-rec) (get weight entry)) }
              )
            true
          )
          (map-set voter-registry
            { voter: tx-sender }
            (merge entry { delegate: none })
          )
          (ok true)
        )
      ;; Nothing to revoke
      (ok true)
    )
  )
)

;; ============================================================
;; VOTING / SIGNALING
;; ============================================================

;; Cast a vote signal on an active proposal
(define-public (cast-vote (proposal-id uint) (signal uint))
  (let (
    (prop    (unwrap! (map-get? proposals { proposal-id: proposal-id })
                      ERR-PROPOSAL-NOT-FOUND))
    (weight  (get-effective-weight tx-sender))
  )
    ;; Validate proposal is active
    (asserts! (proposal-is-active proposal-id) ERR-VOTING-CLOSED)
    ;; Validate signal value
    (asserts!
      (or (is-eq signal SIGNAL-FOR)
          (is-eq signal SIGNAL-AGAINST)
          (is-eq signal SIGNAL-ABSTAIN))
      ERR-INVALID-SIGNAL
    )
    ;; No double-voting
    (asserts!
      (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: tx-sender }))
      ERR-ALREADY-VOTED
    )
    ;; Must have some weight
    (asserts! (> weight u0) ERR-ZERO-WEIGHT)

    ;; Record the individual vote
    (map-set proposal-votes
      { proposal-id: proposal-id, voter: tx-sender }
      { signal: signal, weight-used: weight, block-cast: stacks-block-height }
    )

    ;; Tally into proposal
    (map-set proposals
      { proposal-id: proposal-id }
      (merge prop
        {
          votes-for:
            (if (is-eq signal SIGNAL-FOR)
              (+ (get votes-for prop) weight)
              (get votes-for prop)
            ),
          votes-against:
            (if (is-eq signal SIGNAL-AGAINST)
              (+ (get votes-against prop) weight)
              (get votes-against prop)
            ),
          votes-abstain:
            (if (is-eq signal SIGNAL-ABSTAIN)
              (+ (get votes-abstain prop) weight)
              (get votes-abstain prop)
            ),
          total-votes-cast: (+ (get total-votes-cast prop) weight)
        }
      )
    )
    (ok true)
  )
)

;; ============================================================
;; FINALIZATION
;; ============================================================

;; Finalize a proposal after voting ends - anyone may call this
(define-public (finalize-proposal (proposal-id uint))
  (let (
    (prop    (unwrap! (map-get? proposals { proposal-id: proposal-id })
                      ERR-PROPOSAL-NOT-FOUND))
    (supply  (var-get total-voting-supply))
    (quorum  (bp-pct supply (var-get quorum-threshold)))
    (total   (get total-votes-cast prop))
    (for     (get votes-for prop))
  )
    ;; Must still be in ACTIVE status
    (asserts! (is-eq (get status prop) STATUS-ACTIVE) ERR-INVALID-STATUS)
    ;; Voting period must have ended
    (asserts! (> stacks-block-height (get end-block prop)) ERR-PROPOSAL-STILL-ACTIVE)

    (let (
      (succeeded
        (and
          ;; Quorum: total participating weight >= threshold
          (>= total quorum)
          ;; Super-majority: for-votes / total >= approval-threshold
          (>= (* for u1000) (* total (var-get approval-threshold)))
        )
      )
    )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge prop
          { status: (if succeeded STATUS-SUCCEEDED STATUS-DEFEATED) }
        )
      )
      (ok succeeded)
    )
  )
)

;; Mark a succeeded proposal as executed (admin only)
(define-public (execute-proposal (proposal-id uint))
  (let (
    (prop (unwrap! (map-get? proposals { proposal-id: proposal-id })
                   ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status prop) STATUS-SUCCEEDED) ERR-INVALID-STATUS)
    (map-set proposals
      { proposal-id: proposal-id }
      (merge prop { status: STATUS-EXECUTED })
    )
    (ok true)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

;; Get full proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

;; Get a voter's vote record on a specific proposal
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })
)

;; Get voter registry entry
(define-read-only (get-voter (voter principal))
  (map-get? voter-registry { voter: voter })
)

;; Get effective (including received delegations) voting weight for a principal
(define-read-only (get-voting-weight (voter principal))
  (ok (get-effective-weight voter))
)

;; Get weight delegated to a principal by others
(define-read-only (get-received-delegation (delegatee principal))
  (default-to u0
    (get received (map-get? delegated-weight { delegatee: delegatee })))
)

;; Get current governance parameters
(define-read-only (get-governance-params)
  {
    voting-period:      (var-get voting-period),
    quorum-threshold:   (var-get quorum-threshold),
    approval-threshold: (var-get approval-threshold),
    total-supply:       (var-get total-voting-supply),
    proposal-count:     (var-get proposal-nonce),
    admin:              (var-get contract-admin)
  }
)

;; Compute current consensus status for a proposal without finalizing
(define-read-only (check-consensus (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    prop
      (let (
        (supply  (var-get total-voting-supply))
        (quorum  (bp-pct supply (var-get quorum-threshold)))
        (total   (get total-votes-cast prop))
        (for     (get votes-for prop))
        (quorum-met   (>= total quorum))
        (majority-met (>= (* for u1000) (* total (var-get approval-threshold))))
      )
        (ok {
          proposal-id:         proposal-id,
          status:              (get status prop),
          votes-for:           for,
          votes-against:       (get votes-against prop),
          votes-abstain:       (get votes-abstain prop),
          total-votes-cast:    total,
          required-quorum:     quorum,
          quorum-met:          quorum-met,
          majority-met:        majority-met,
          consensus-reached:   (and quorum-met majority-met)
        })
      )
    ERR-PROPOSAL-NOT-FOUND
  )
)

;; Check if a principal has voting rights
(define-read-only (is-registered-voter (voter principal))
  (is-some (map-get? voter-registry { voter: voter }))
)

;; Check if a principal holds a given role
(define-read-only (check-role (target principal) (role uint))
  (has-role target role)
)
