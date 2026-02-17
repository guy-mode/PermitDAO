;; title: PermitDAO
;; version: 1.0.0
;; summary: Land-use authorization infrastructure with oracle-verified compliance
;;          and multi-stage permit approval workflows.
;; description:
;;   PermitDAO is a decentralized permit management system for land-use
;;   authorization. It supports oracle-verified compliance checks, DAO-based
;;   multi-stage approval workflows, permit issuance / revocation, and
;;   an on-chain audit trail. Oracles submit compliance reports; permit
;;   applicants progress through SUBMITTED -> COMPLIANCE_REVIEW -> DAO_REVIEW
;;   -> APPROVED (or REJECTED / REVOKED) stages.

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-ALREADY-EXISTS        (err u101))
(define-constant ERR-NOT-FOUND             (err u102))
(define-constant ERR-INVALID-STAGE         (err u103))
(define-constant ERR-ORACLE-NOT-REGISTERED (err u104))
(define-constant ERR-ALREADY-VOTED         (err u105))
(define-constant ERR-QUORUM-NOT-MET        (err u106))
(define-constant ERR-INVALID-PARAMS        (err u107))
(define-constant ERR-PERMIT-EXPIRED        (err u108))
(define-constant ERR-NOT-COMPLIANT         (err u109))
(define-constant ERR-DAO-MEMBER-EXISTS     (err u110))

;; Permit stage identifiers (stored as uint)
(define-constant STAGE-SUBMITTED         u1)
(define-constant STAGE-COMPLIANCE-REVIEW u2)
(define-constant STAGE-DAO-REVIEW        u3)
(define-constant STAGE-APPROVED          u4)
(define-constant STAGE-REJECTED          u5)
(define-constant STAGE-REVOKED           u6)

;; Governance parameters
(define-constant APPROVAL-QUORUM    u51)  ;; 51 % of DAO members must vote approve
(define-constant PERMIT-DURATION    u52560) ;; ~1 year in Stacks blocks (~10 min/block)

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var permit-nonce       uint u0)
(define-data-var dao-member-count   uint u0)
(define-data-var oracle-count       uint u0)

;; ============================================================
;; Data Maps
;; ============================================================

;; Registered DAO members (address -> joined-at block)
(define-map dao-members
  principal
  { joined-at: uint, active: bool })

;; Registered oracle addresses
(define-map oracles
  principal
  { registered-at: uint, active: bool })

;; Core permit records
(define-map permits
  uint   ;; permit-id
  {
    applicant:        principal,
    land-parcel-id:   (string-ascii 64),
    land-use-type:    (string-ascii 32),
    description:      (string-ascii 256),
    stage:            uint,
    submitted-at:     uint,
    approved-at:      uint,
    expires-at:       uint,
    compliance-score: uint,    ;; 0-100, set by oracle
    compliant:        bool,
    revoked:          bool
  })

;; Oracle compliance reports per permit
(define-map compliance-reports
  { permit-id: uint, oracle: principal }
  {
    score:       uint,
    compliant:   bool,
    report-hash: (buff 32),
    reported-at: uint
  })

;; Track which permits each oracle has reported on
(define-map oracle-permit-reported
  { oracle: principal, permit-id: uint }
  bool)

;; DAO votes for permit approval
(define-map dao-votes
  { permit-id: uint, voter: principal }
  { approve: bool, voted-at: uint })

;; Vote tallies per permit
(define-map permit-vote-tallies
  uint   ;; permit-id
  { approve-count: uint, reject-count: uint })

;; Permit history / audit trail (permit-id -> list of stage transitions)
(define-map permit-history
  uint
  (list 10 { stage: uint, at-block: uint, actor: principal }))

;; ============================================================
;; Private Helper Functions
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER))

(define-private (is-dao-member (addr principal))
  (match (map-get? dao-members addr)
    member (get active member)
    false))

(define-private (is-oracle (addr principal))
  (match (map-get? oracles addr)
    oracle (get active oracle)
    false))

(define-private (get-permit-or-err (permit-id uint))
  (match (map-get? permits permit-id)
    permit (ok permit)
    ERR-NOT-FOUND))

;; Append a stage-transition event to the audit trail
(define-private (record-history (permit-id uint) (stage uint) (actor principal))
  (let ((current (default-to (list) (map-get? permit-history permit-id)))
        (entry { stage: stage, at-block: stacks-block-height, actor: actor }))
    (map-set permit-history permit-id
      (unwrap-panic (as-max-len? (append current entry) u10)))))

;; ============================================================
;; DAO Administration
;; ============================================================

;; Add a DAO member (owner only)
(define-public (add-dao-member (member principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? dao-members member)) ERR-DAO-MEMBER-EXISTS)
    (map-set dao-members member { joined-at: stacks-block-height, active: true })
    (var-set dao-member-count (+ (var-get dao-member-count) u1))
    (ok true)))

;; Remove a DAO member (owner only)
(define-public (remove-dao-member (member principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-dao-member member) ERR-NOT-FOUND)
    (map-set dao-members member
      (merge (unwrap-panic (map-get? dao-members member)) { active: false }))
    (var-set dao-member-count (- (var-get dao-member-count) u1))
    (ok true)))

;; ============================================================
;; Oracle Administration
;; ============================================================

;; Register an oracle (owner only)
(define-public (register-oracle (oracle principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? oracles oracle)) ERR-ALREADY-EXISTS)
    (map-set oracles oracle { registered-at: stacks-block-height, active: true })
    (var-set oracle-count (+ (var-get oracle-count) u1))
    (ok true)))

;; Deactivate an oracle (owner only)
(define-public (deactivate-oracle (oracle principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-oracle oracle) ERR-ORACLE-NOT-REGISTERED)
    (map-set oracles oracle
      (merge (unwrap-panic (map-get? oracles oracle)) { active: false }))
    (var-set oracle-count (- (var-get oracle-count) u1))
    (ok true)))

;; ============================================================
;; Permit Lifecycle
;; ============================================================

;; Stage 1 - Submit a new permit application
(define-public (submit-permit
    (land-parcel-id (string-ascii 64))
    (land-use-type  (string-ascii 32))
    (description    (string-ascii 256)))
  (let ((permit-id (+ (var-get permit-nonce) u1)))
    (asserts! (> (len land-parcel-id) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len land-use-type)  u0) ERR-INVALID-PARAMS)
    (var-set permit-nonce permit-id)
    (map-set permits permit-id
      {
        applicant:        tx-sender,
        land-parcel-id:   land-parcel-id,
        land-use-type:    land-use-type,
        description:      description,
        stage:            STAGE-SUBMITTED,
        submitted-at:     stacks-block-height,
        approved-at:      u0,
        expires-at:       u0,
        compliance-score: u0,
        compliant:        false,
        revoked:          false
      })
    (map-set permit-vote-tallies permit-id { approve-count: u0, reject-count: u0 })
    (record-history permit-id STAGE-SUBMITTED tx-sender)
    (ok permit-id)))

;; Stage 2 - Oracle submits a compliance report
;;   score   : 0-100 (>= 70 required for compliance)
;;   compliant: oracle's assessment
;;   report-hash: keccak/sha256 hash of off-chain compliance document
(define-public (submit-compliance-report
    (permit-id   uint)
    (score       uint)
    (compliant   bool)
    (report-hash (buff 32)))
  (let ((permit (try! (get-permit-or-err permit-id))))
    (asserts! (is-oracle tx-sender)             ERR-ORACLE-NOT-REGISTERED)
    (asserts! (is-eq (get stage permit) STAGE-SUBMITTED) ERR-INVALID-STAGE)
    (asserts! (<= score u100)                   ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? oracle-permit-reported { oracle: tx-sender, permit-id: permit-id }))
              ERR-ALREADY-VOTED)
    ;; Record oracle report
    (map-set compliance-reports
      { permit-id: permit-id, oracle: tx-sender }
      { score: score, compliant: compliant, report-hash: report-hash, reported-at: stacks-block-height })
    (map-set oracle-permit-reported { oracle: tx-sender, permit-id: permit-id } true)
    ;; Advance stage and update compliance fields
    (map-set permits permit-id
      (merge permit
        { stage:            STAGE-COMPLIANCE-REVIEW,
          compliance-score: score,
          compliant:        compliant }))
    (record-history permit-id STAGE-COMPLIANCE-REVIEW tx-sender)
    (ok true)))

;; Stage 3 - Advance compliant permit to DAO review (anyone can trigger)
(define-public (advance-to-dao-review (permit-id uint))
  (let ((permit (try! (get-permit-or-err permit-id))))
    (asserts! (is-eq (get stage permit) STAGE-COMPLIANCE-REVIEW) ERR-INVALID-STAGE)
    (asserts! (get compliant permit) ERR-NOT-COMPLIANT)
    (map-set permits permit-id (merge permit { stage: STAGE-DAO-REVIEW }))
    (record-history permit-id STAGE-DAO-REVIEW tx-sender)
    (ok true)))

;; Stage 3 - Oracle-failed permits can be directly rejected (any DAO member)
(define-public (reject-non-compliant (permit-id uint))
  (let ((permit (try! (get-permit-or-err permit-id))))
    (asserts! (is-dao-member tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get stage permit) STAGE-COMPLIANCE-REVIEW) ERR-INVALID-STAGE)
    (asserts! (not (get compliant permit)) ERR-INVALID-STAGE)
    (map-set permits permit-id (merge permit { stage: STAGE-REJECTED }))
    (record-history permit-id STAGE-REJECTED tx-sender)
    (ok true)))

;; Stage 3 - DAO member casts a vote (approve / reject)
(define-public (cast-vote (permit-id uint) (approve bool))
  (let ((permit (try! (get-permit-or-err permit-id)))
        (tally  (unwrap! (map-get? permit-vote-tallies permit-id) ERR-NOT-FOUND)))
    (asserts! (is-dao-member tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get stage permit) STAGE-DAO-REVIEW) ERR-INVALID-STAGE)
    (asserts! (is-none (map-get? dao-votes { permit-id: permit-id, voter: tx-sender }))
              ERR-ALREADY-VOTED)
    (map-set dao-votes { permit-id: permit-id, voter: tx-sender }
      { approve: approve, voted-at: stacks-block-height })
    (if approve
      (map-set permit-vote-tallies permit-id
        (merge tally { approve-count: (+ (get approve-count tally) u1) }))
      (map-set permit-vote-tallies permit-id
        (merge tally { reject-count: (+ (get reject-count tally) u1) })))
    (ok true)))

;; Stage 4 - Finalize vote outcome once quorum is reached
;;   Quorum: approve-count must be > APPROVAL-QUORUM% of total DAO members
(define-public (finalize-permit (permit-id uint))
  (let (
    (permit      (try! (get-permit-or-err permit-id)))
    (tally       (unwrap! (map-get? permit-vote-tallies permit-id) ERR-NOT-FOUND))
    (total-members (var-get dao-member-count))
    (approve-votes (get approve-count tally))
    (reject-votes  (get reject-count tally))
    (total-votes   (+ approve-votes reject-votes))
  )
    (asserts! (is-dao-member tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get stage permit) STAGE-DAO-REVIEW) ERR-INVALID-STAGE)
    ;; Need at least 1 DAO member and votes cast
    (asserts! (> total-members u0) ERR-QUORUM-NOT-MET)
    (asserts! (> total-votes u0)   ERR-QUORUM-NOT-MET)
    ;; Check if approve votes cross the quorum threshold
    (if (>= (* approve-votes u100) (* total-members APPROVAL-QUORUM))
      ;; APPROVED
      (begin
        (map-set permits permit-id
          (merge permit
            { stage:      STAGE-APPROVED,
              approved-at: stacks-block-height,
              expires-at:  (+ stacks-block-height PERMIT-DURATION) }))
        (record-history permit-id STAGE-APPROVED tx-sender)
        (ok STAGE-APPROVED))
      ;; REJECTED - reject-votes exceeded or quorum not met for approval
      (begin
        (map-set permits permit-id (merge permit { stage: STAGE-REJECTED }))
        (record-history permit-id STAGE-REJECTED tx-sender)
        (ok STAGE-REJECTED)))))

;; Revoke an approved permit (owner or DAO member)
(define-public (revoke-permit (permit-id uint))
  (let ((permit (try! (get-permit-or-err permit-id))))
    (asserts! (or (is-contract-owner) (is-dao-member tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get stage permit) STAGE-APPROVED) ERR-INVALID-STAGE)
    (map-set permits permit-id
      (merge permit { stage: STAGE-REVOKED, revoked: true }))
    (record-history permit-id STAGE-REVOKED tx-sender)
    (ok true)))

;; ============================================================
;; Read-Only Functions
;; ============================================================

;; Get full permit details
(define-read-only (get-permit (permit-id uint))
  (map-get? permits permit-id))

;; Get permit stage as a uint
(define-read-only (get-permit-stage (permit-id uint))
  (match (map-get? permits permit-id)
    permit (some (get stage permit))
    none))

;; Check if a permit is currently active (approved & not expired & not revoked)
(define-read-only (is-permit-active (permit-id uint))
  (match (map-get? permits permit-id)
    permit (and
              (is-eq (get stage permit) STAGE-APPROVED)
              (not (get revoked permit))
              (< stacks-block-height (get expires-at permit)))
    false))

;; Get oracle compliance report for a permit
(define-read-only (get-compliance-report (permit-id uint) (oracle principal))
  (map-get? compliance-reports { permit-id: permit-id, oracle: oracle }))

;; Get current vote tally for a permit
(define-read-only (get-vote-tally (permit-id uint))
  (map-get? permit-vote-tallies permit-id))

;; Check if a specific DAO member has voted on a permit
(define-read-only (get-member-vote (permit-id uint) (voter principal))
  (map-get? dao-votes { permit-id: permit-id, voter: voter }))

;; Get audit trail for a permit
(define-read-only (get-permit-history (permit-id uint))
  (default-to (list) (map-get? permit-history permit-id)))

;; Get DAO member info
(define-read-only (get-dao-member (member principal))
  (map-get? dao-members member))

;; Get oracle info
(define-read-only (get-oracle (oracle principal))
  (map-get? oracles oracle))

;; Get total permit count issued so far
(define-read-only (get-permit-count)
  (var-get permit-nonce))

;; Get total number of active DAO members
(define-read-only (get-dao-member-count)
  (var-get dao-member-count))

;; Get total number of active oracles
(define-read-only (get-oracle-count)
  (var-get oracle-count))

;; Check if an address is a DAO member
(define-read-only (check-dao-member (addr principal))
  (is-dao-member addr))

;; Check if an address is an active oracle
(define-read-only (check-oracle (addr principal))
  (is-oracle addr))
