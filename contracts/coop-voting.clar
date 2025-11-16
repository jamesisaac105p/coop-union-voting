;; Cooperative Union Voting System
;; A transparent blockchain-based voting platform for cooperative unions
;; to conduct leadership elections and budget allocation decisions

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-member (err u101))
(define-constant err-already-member (err u102))
(define-constant err-already-voted (err u103))
(define-constant err-proposal-not-found (err u104))
(define-constant err-proposal-ended (err u105))
(define-constant err-proposal-not-ended (err u106))
(define-constant err-invalid-candidate (err u107))
(define-constant err-proposal-active (err u108))
(define-constant err-invalid-vote (err u109))
(define-constant err-member-exists (err u110))
(define-constant err-invalid-amount (err u111))
(define-constant err-self-nomination (err u112))

;; Data Variables
(define-data-var proposal-id-nonce uint u0)
(define-data-var total-members uint u0)
(define-data-var min-quorum-percentage uint u30)

;; Data Maps

;; Member registration and information
(define-map members
  principal
  {
    registered: bool,
    registration-block: uint,
    total-votes-cast: uint,
    member-id: uint
  }
)

;; Leadership election proposals
(define-map leadership-proposals
  uint
  {
    proposer: principal,
    position-title: (string-ascii 50),
    description: (string-ascii 200),
    start-block: uint,
    end-block: uint,
    total-votes: uint,
    finalized: bool,
    winning-candidate: (optional principal),
    created-at: uint
  }
)

;; Candidates for leadership positions
(define-map leadership-candidates
  { proposal-id: uint, candidate: principal }
  {
    vote-count: uint,
    nominated-by: principal,
    nomination-block: uint,
    candidate-statement: (string-ascii 150)
  }
)

;; Budget allocation proposals
(define-map budget-proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 60),
    description: (string-ascii 250),
    amount: uint,
    recipient: (optional principal),
    start-block: uint,
    end-block: uint,
    yes-votes: uint,
    no-votes: uint,
    finalized: bool,
    approved: bool,
    created-at: uint
  }
)

;; Track individual votes on leadership proposals
(define-map leadership-votes
  { proposal-id: uint, voter: principal }
  {
    candidate: principal,
    vote-block: uint
  }
)

;; Track individual votes on budget proposals
(define-map budget-votes
  { proposal-id: uint, voter: principal }
  {
    vote-choice: bool,
    vote-block: uint
  }
)

;; Proposal type tracker
(define-map proposal-types
  uint
  {
    proposal-type: (string-ascii 20)
  }
)

;; Private Functions

(define-private (is-member (account principal))
  (default-to false (get registered (map-get? members account)))
)

(define-private (get-member-id (account principal))
  (default-to u0 (get member-id (map-get? members account)))
)

(define-private (calculate-quorum (total-votes uint))
  (let
    (
      (required-votes (/ (* (var-get total-members) (var-get min-quorum-percentage)) u100))
    )
    (>= total-votes required-votes)
  )
)

(define-private (is-proposal-active (start-block uint) (end-block uint))
  (and
    (>= stacks-block-height start-block)
    (<= stacks-block-height end-block)
  )
)

;; Public Functions

;; Member Management

(define-public (register-member (new-member principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (is-member new-member)) err-already-member)
    (let
      (
        (new-member-id (+ (var-get total-members) u1))
      )
      (map-set members new-member
        {
          registered: true,
          registration-block: stacks-block-height,
          total-votes-cast: u0,
          member-id: new-member-id
        }
      )
      (var-set total-members new-member-id)
      (ok new-member-id)
    )
  )
)

(define-public (register-multiple-members (member-list (list 10 principal)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map register-member-helper member-list))
  )
)

(define-private (register-member-helper (new-member principal))
  (let
    (
      (new-member-id (+ (var-get total-members) u1))
    )
    (if (not (is-member new-member))
      (begin
        (map-set members new-member
          {
            registered: true,
            registration-block: stacks-block-height,
            total-votes-cast: u0,
            member-id: new-member-id
          }
        )
        (var-set total-members new-member-id)
        true
      )
      false
    )
  )
)

(define-public (remove-member (member principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-member member) err-not-member)
    (map-set members member
      (merge
        (unwrap-panic (map-get? members member))
        { registered: false }
      )
    )
    (ok true)
  )
)

;; Leadership Proposal Management

(define-public (create-leadership-proposal
    (position (string-ascii 50))
    (description (string-ascii 200))
    (duration-blocks uint)
  )
  (let
    (
      (proposal-id (+ (var-get proposal-id-nonce) u1))
      (start-block (+ stacks-block-height u1))
      (end-block (+ stacks-block-height duration-blocks))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (> duration-blocks u0) err-invalid-vote)
    (map-set leadership-proposals proposal-id
      {
        proposer: tx-sender,
        position-title: position,
        description: description,
        start-block: start-block,
        end-block: end-block,
        total-votes: u0,
        finalized: false,
        winning-candidate: none,
        created-at: stacks-block-height
      }
    )
    (map-set proposal-types proposal-id
      { proposal-type: "leadership" }
    )
    (var-set proposal-id-nonce proposal-id)
    (ok proposal-id)
  )
)

(define-public (nominate-candidate
    (proposal-id uint)
    (candidate principal)
    (statement (string-ascii 150))
  )
  (let
    (
      (proposal (unwrap! (map-get? leadership-proposals proposal-id) err-proposal-not-found))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (is-member candidate) err-invalid-candidate)
    (asserts! (not (is-eq tx-sender candidate)) err-self-nomination)
    (asserts! (is-proposal-active (get start-block proposal) (get end-block proposal)) err-proposal-ended)
    (map-set leadership-candidates
      { proposal-id: proposal-id, candidate: candidate }
      {
        vote-count: u0,
        nominated-by: tx-sender,
        nomination-block: stacks-block-height,
        candidate-statement: statement
      }
    )
    (ok true)
  )
)

(define-public (cast-leadership-vote
    (proposal-id uint)
    (candidate principal)
  )
  (let
    (
      (proposal (unwrap! (map-get? leadership-proposals proposal-id) err-proposal-not-found))
      (candidate-info (unwrap! (map-get? leadership-candidates { proposal-id: proposal-id, candidate: candidate }) err-invalid-candidate))
      (member-info (unwrap! (map-get? members tx-sender) err-not-member))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (is-proposal-active (get start-block proposal) (get end-block proposal)) err-proposal-ended)
    (asserts! (is-none (map-get? leadership-votes { proposal-id: proposal-id, voter: tx-sender })) err-already-voted)
    
    ;; Record vote
    (map-set leadership-votes
      { proposal-id: proposal-id, voter: tx-sender }
      {
        candidate: candidate,
        vote-block: stacks-block-height
      }
    )
    
    ;; Update candidate vote count
    (map-set leadership-candidates
      { proposal-id: proposal-id, candidate: candidate }
      (merge candidate-info { vote-count: (+ (get vote-count candidate-info) u1) })
    )
    
    ;; Update proposal total votes
    (map-set leadership-proposals proposal-id
      (merge proposal { total-votes: (+ (get total-votes proposal) u1) })
    )
    
    ;; Update member vote count
    (map-set members tx-sender
      (merge member-info { total-votes-cast: (+ (get total-votes-cast member-info) u1) })
    )
    
    (ok true)
  )
)

(define-public (finalize-leadership-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? leadership-proposals proposal-id) err-proposal-not-found))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (> stacks-block-height (get end-block proposal)) err-proposal-active)
    (asserts! (not (get finalized proposal)) err-proposal-ended)
    
    (map-set leadership-proposals proposal-id
      (merge proposal { finalized: true })
    )
    (ok true)
  )
)

;; Budget Proposal Management

(define-public (create-budget-proposal
    (title (string-ascii 60))
    (description (string-ascii 250))
    (amount uint)
    (recipient (optional principal))
    (duration-blocks uint)
  )
  (let
    (
      (proposal-id (+ (var-get proposal-id-nonce) u1))
      (start-block (+ stacks-block-height u1))
      (end-block (+ stacks-block-height duration-blocks))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (> duration-blocks u0) err-invalid-vote)
    
    (map-set budget-proposals proposal-id
      {
        proposer: tx-sender,
        title: title,
        description: description,
        amount: amount,
        recipient: recipient,
        start-block: start-block,
        end-block: end-block,
        yes-votes: u0,
        no-votes: u0,
        finalized: false,
        approved: false,
        created-at: stacks-block-height
      }
    )
    (map-set proposal-types proposal-id
      { proposal-type: "budget" }
    )
    (var-set proposal-id-nonce proposal-id)
    (ok proposal-id)
  )
)

(define-public (cast-budget-vote
    (proposal-id uint)
    (vote-yes bool)
  )
  (let
    (
      (proposal (unwrap! (map-get? budget-proposals proposal-id) err-proposal-not-found))
      (member-info (unwrap! (map-get? members tx-sender) err-not-member))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (is-proposal-active (get start-block proposal) (get end-block proposal)) err-proposal-ended)
    (asserts! (is-none (map-get? budget-votes { proposal-id: proposal-id, voter: tx-sender })) err-already-voted)
    
    ;; Record vote
    (map-set budget-votes
      { proposal-id: proposal-id, voter: tx-sender }
      {
        vote-choice: vote-yes,
        vote-block: stacks-block-height
      }
    )
    
    ;; Update proposal vote counts
    (if vote-yes
      (map-set budget-proposals proposal-id
        (merge proposal { yes-votes: (+ (get yes-votes proposal) u1) })
      )
      (map-set budget-proposals proposal-id
        (merge proposal { no-votes: (+ (get no-votes proposal) u1) })
      )
    )
    
    ;; Update member vote count
    (map-set members tx-sender
      (merge member-info { total-votes-cast: (+ (get total-votes-cast member-info) u1) })
    )
    
    (ok true)
  )
)

(define-public (finalize-budget-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? budget-proposals proposal-id) err-proposal-not-found))
      (yes-votes (get yes-votes proposal))
      (no-votes (get no-votes proposal))
      (total-votes (+ yes-votes no-votes))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (> stacks-block-height (get end-block proposal)) err-proposal-active)
    (asserts! (not (get finalized proposal)) err-proposal-ended)
    
    (let
      (
        (passed (and (> yes-votes no-votes) (calculate-quorum total-votes)))
      )
      (map-set budget-proposals proposal-id
        (merge proposal { finalized: true, approved: passed })
      )
      (ok passed)
    )
  )
)

;; Administrative Functions

(define-public (update-quorum-percentage (new-percentage uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-percentage u100) err-invalid-vote)
    (var-set min-quorum-percentage new-percentage)
    (ok true)
  )
)

;; Read-Only Functions

(define-read-only (get-member-info (account principal))
  (ok (map-get? members account))
)

(define-read-only (get-total-members)
  (ok (var-get total-members))
)

(define-read-only (get-leadership-proposal (proposal-id uint))
  (ok (map-get? leadership-proposals proposal-id))
)

(define-read-only (get-budget-proposal (proposal-id uint))
  (ok (map-get? budget-proposals proposal-id))
)

(define-read-only (get-candidate-info (proposal-id uint) (candidate principal))
  (ok (map-get? leadership-candidates { proposal-id: proposal-id, candidate: candidate }))
)

(define-read-only (get-leadership-vote (proposal-id uint) (voter principal))
  (ok (map-get? leadership-votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-budget-vote (proposal-id uint) (voter principal))
  (ok (map-get? budget-votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-proposal-type (proposal-id uint))
  (ok (map-get? proposal-types proposal-id))
)

(define-read-only (has-voted-leadership (proposal-id uint) (voter principal))
  (ok (is-some (map-get? leadership-votes { proposal-id: proposal-id, voter: voter })))
)

(define-read-only (has-voted-budget (proposal-id uint) (voter principal))
  (ok (is-some (map-get? budget-votes { proposal-id: proposal-id, voter: voter })))
)

(define-read-only (get-current-proposal-id)
  (ok (var-get proposal-id-nonce))
)

(define-read-only (get-quorum-percentage)
  (ok (var-get min-quorum-percentage))
)

(define-read-only (is-member-registered (account principal))
  (ok (is-member account))
)

(define-read-only (check-proposal-status (proposal-id uint))
  (let
    (
      (proposal-type-info (map-get? proposal-types proposal-id))
    )
    (if (is-some proposal-type-info)
      (let
        (
          (prop-type (unwrap-panic (get proposal-type proposal-type-info)))
        )
        (if (is-eq prop-type "leadership")
          (let
            (
              (proposal (unwrap-panic (map-get? leadership-proposals proposal-id)))
            )
            (ok {
              active: (is-proposal-active (get start-block proposal) (get end-block proposal)),
              finalized: (get finalized proposal),
              total-votes: (get total-votes proposal)
            })
          )
          (let
            (
              (proposal (unwrap-panic (map-get? budget-proposals proposal-id)))
            )
            (ok {
              active: (is-proposal-active (get start-block proposal) (get end-block proposal)),
              finalized: (get finalized proposal),
              total-votes: (+ (get yes-votes proposal) (get no-votes proposal))
            })
          )
        )
      )
      err-proposal-not-found
    )
  )
)

(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; title: coop-voting
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

