;; Oracle Settlement Engine Contract
;; Verify sports results from multiple data sources, trigger automatic payouts, handle disputes

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-unauthorized (err u400))
(define-constant err-not-found (err u401))
(define-constant err-invalid-oracle (err u402))
(define-constant err-already-submitted (err u403))
(define-constant err-dispute-period-active (err u404))
(define-constant err-insufficient-consensus (err u405))
(define-constant min-oracle-stake u5000000) ;; 5 STX minimum stake
(define-constant dispute-period u144) ;; 24 hours in blocks
(define-constant consensus-threshold u67) ;; 67% consensus required

;; Data Variables
(define-data-var next-event-id uint u1)
(define-data-var oracle-reward-pool uint u0)
(define-data-var total-oracle-rewards uint u0)
(define-data-var active-oracles uint u0)

;; Data Maps
(define-map sports-events uint {
  event-name: (string-ascii 100),
  sport-category: (string-ascii 50),
  participants: (list 10 (string-ascii 50)),
  event-date: uint,
  status: (string-ascii 20),
  result: (optional uint),
  settlement-deadline: uint,
  dispute-period-end: (optional uint),
  consensus-reached: bool,
  total-submissions: uint
})

(define-map oracle-registry principal {
  oracle-name: (string-ascii 50),
  reputation-score: uint,
  total-submissions: uint,
  correct-submissions: uint,
  stake-amount: uint,
  is-active: bool,
  registration-date: uint,
  last-activity: uint
})

(define-map oracle-submissions {event-id: uint, oracle: principal} {
  result: uint,
  confidence-level: uint,
  submitted-at: uint,
  data-sources: (list 5 (string-ascii 100)),
  evidence: (string-ascii 300)
})

(define-map event-consensus uint {
  result-counts: (list 10 uint),
  total-weight: uint,
  consensus-result: (optional uint),
  confidence-score: uint,
  participating-oracles: uint,
  consensus-reached: bool
})

(define-map dispute-cases uint {
  event-id: uint,
  disputer: principal,
  disputed-result: uint,
  proposed-result: uint,
  evidence: (string-ascii 500),
  stake-amount: uint,
  created-at: uint,
  status: (string-ascii 20),
  resolution: (optional uint)
})

(define-map oracle-rewards principal {
  total-earned: uint,
  pending-rewards: uint,
  last-payout: uint,
  performance-bonus: uint
})

;; Public Functions

;; Register as an oracle
(define-public (register-oracle 
  (oracle-name (string-ascii 50))
  (stake-amount uint))
  (begin
    (asserts! (>= stake-amount min-oracle-stake) err-unauthorized)
    (asserts! (is-none (map-get? oracle-registry tx-sender)) err-already-submitted)
    
    ;; Transfer stake to contract
    (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
    
    ;; Register oracle
    (map-set oracle-registry tx-sender {
      oracle-name: oracle-name,
      reputation-score: u100, ;; Starting reputation
      total-submissions: u0,
      correct-submissions: u0,
      stake-amount: stake-amount,
      is-active: true,
      registration-date: stacks-block-height,
      last-activity: stacks-block-height
    })
    
    ;; Initialize rewards
    (map-set oracle-rewards tx-sender {
      total-earned: u0,
      pending-rewards: u0,
      last-payout: stacks-block-height,
      performance-bonus: u0
    })
    
    (var-set active-oracles (+ (var-get active-oracles) u1))
    (ok true)
  )
)

;; Create sports event for oracle reporting
(define-public (create-sports-event
  (event-name (string-ascii 100))
  (sport-category (string-ascii 50))
  (participants (list 10 (string-ascii 50)))
  (event-date uint)
  (settlement-deadline uint))
  (let 
    (
      (event-id (var-get next-event-id))
    )
    (asserts! (> settlement-deadline stacks-block-height) err-unauthorized)
    (asserts! (> event-date stacks-block-height) err-unauthorized)
    
    ;; Create event
    (map-set sports-events event-id {
      event-name: event-name,
      sport-category: sport-category,
      participants: participants,
      event-date: event-date,
      status: "pending",
      result: none,
      settlement-deadline: settlement-deadline,
      dispute-period-end: none,
      consensus-reached: false,
      total-submissions: u0
    })
    
    ;; Initialize consensus tracking
    (map-set event-consensus event-id {
      result-counts: (list u0 u0 u0 u0 u0 u0 u0 u0 u0 u0),
      total-weight: u0,
      consensus-result: none,
      confidence-score: u0,
      participating-oracles: u0,
      consensus-reached: false
    })
    
    (var-set next-event-id (+ event-id u1))
    (ok event-id)
  )
)

;; Submit oracle result
(define-public (submit-result
  (event-id uint)
  (result uint)
  (confidence-level uint)
  (data-sources (list 5 (string-ascii 100)))
  (evidence (string-ascii 300)))
  (let 
    (
      (event (unwrap! (map-get? sports-events event-id) err-not-found))
      (oracle (unwrap! (map-get? oracle-registry tx-sender) err-not-found))
      (submission-key {event-id: event-id, oracle: tx-sender})
    )
    (asserts! (get is-active oracle) err-unauthorized)
    (asserts! (is-none (map-get? oracle-submissions submission-key)) err-already-submitted)
    (asserts! (< stacks-block-height (get settlement-deadline event)) err-unauthorized)
    (asserts! (<= confidence-level u100) err-unauthorized)
    
    ;; Record submission
    (map-set oracle-submissions submission-key {
      result: result,
      confidence-level: confidence-level,
      submitted-at: stacks-block-height,
      data-sources: data-sources,
      evidence: evidence
    })
    
    ;; Update event submission count
    (map-set sports-events event-id (merge event {
      total-submissions: (+ (get total-submissions event) u1)
    }))
    
    ;; Update oracle activity
    (map-set oracle-registry tx-sender (merge oracle {
      total-submissions: (+ (get total-submissions oracle) u1),
      last-activity: stacks-block-height
    }))
    
    ;; Update consensus tracking
    (update-consensus-tracking event-id result confidence-level (get reputation-score oracle))
    
    (ok true)
  )
)

;; Finalize event result based on consensus
(define-public (finalize-event-result (event-id uint))
  (let 
    (
      (event (unwrap! (map-get? sports-events event-id) err-not-found))
      (consensus (unwrap! (map-get? event-consensus event-id) err-not-found))
    )
    (asserts! (>= stacks-block-height (get settlement-deadline event)) err-unauthorized)
    (asserts! (not (get consensus-reached consensus)) err-already-submitted)
    
    ;; Check if consensus threshold is met
    (let 
      (
        (consensus-percentage (/ (* (get confidence-score consensus) u100) (get total-weight consensus)))
      )
      (asserts! (>= consensus-percentage consensus-threshold) err-insufficient-consensus)
      
      ;; Finalize result
      (let 
        (
          (final-result (unwrap! (get consensus-result consensus) err-not-found))
        )
        (map-set sports-events event-id (merge event {
          status: "finalized",
          result: (some final-result),
          dispute-period-end: (some (+ stacks-block-height dispute-period))
        }))
        
        (map-set event-consensus event-id (merge consensus {
          consensus-reached: true
        }))
        
        ;; Distribute oracle rewards
        (distribute-oracle-rewards event-id final-result)
        
        (ok final-result)
      )
    )
  )
)

;; File dispute against event result
(define-public (file-dispute
  (event-id uint)
  (disputed-result uint)
  (proposed-result uint)
  (evidence (string-ascii 500))
  (stake-amount uint))
  (let 
    (
      (event (unwrap! (map-get? sports-events event-id) err-not-found))
    )
    (asserts! (is-eq (get status event) "finalized") err-unauthorized)
    (asserts! (< stacks-block-height (unwrap-panic (get dispute-period-end event))) err-dispute-period-active)
    (asserts! (>= stake-amount min-oracle-stake) err-unauthorized)
    
    ;; Transfer dispute stake
    (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
    
    ;; Create dispute case
    (map-set dispute-cases event-id {
      event-id: event-id,
      disputer: tx-sender,
      disputed-result: disputed-result,
      proposed-result: proposed-result,
      evidence: evidence,
      stake-amount: stake-amount,
      created-at: stacks-block-height,
      status: "pending",
      resolution: none
    })
    
    ;; Update event status
    (map-set sports-events event-id (merge event {
      status: "disputed"
    }))
    
    (ok true)
  )
)

;; Resolve dispute (admin function)
(define-public (resolve-dispute (event-id uint) (resolution uint) (dispute-valid bool))
  (let 
    (
      (dispute (unwrap! (map-get? dispute-cases event-id) err-not-found))
      (event (unwrap! (map-get? sports-events event-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (asserts! (is-eq (get status dispute) "pending") err-already-submitted)
    
    (if dispute-valid
      (begin
        ;; Update event result
        (map-set sports-events event-id (merge event {
          result: (some resolution),
          status: "resolved"
        }))
        
        ;; Return dispute stake
        (try! (as-contract (stx-transfer? (get stake-amount dispute) tx-sender (get disputer dispute))))
        
        ;; Penalize incorrect oracles
        (penalize-incorrect-oracles event-id resolution)
      )
      (begin
        ;; Dispute rejected, forfeit stake
        (var-set oracle-reward-pool (+ (var-get oracle-reward-pool) (get stake-amount dispute)))
        
        ;; Restore original event status
        (map-set sports-events event-id (merge event {
          status: "finalized"
        }))
      )
    )
    
    ;; Update dispute status
    (map-set dispute-cases event-id (merge dispute {
      status: "resolved",
      resolution: (some resolution)
    }))
    
    (ok dispute-valid)
  )
)

;; Claim oracle rewards
(define-public (claim-oracle-rewards)
  (let 
    (
      (oracle (unwrap! (map-get? oracle-registry tx-sender) err-not-found))
      (rewards (unwrap! (map-get? oracle-rewards tx-sender) err-not-found))
    )
    (asserts! (get is-active oracle) err-unauthorized)
    (asserts! (> (get pending-rewards rewards) u0) err-not-found)
    
    ;; Transfer rewards
    (try! (as-contract (stx-transfer? (get pending-rewards rewards) tx-sender tx-sender)))
    
    ;; Update rewards record
    (map-set oracle-rewards tx-sender (merge rewards {
      total-earned: (+ (get total-earned rewards) (get pending-rewards rewards)),
      pending-rewards: u0,
      last-payout: stacks-block-height
    }))
    
    (ok (get pending-rewards rewards))
  )
)

;; Private Functions

(define-private (update-consensus-tracking (event-id uint) (result uint) (confidence uint) (reputation uint))
  (let 
    (
      (consensus (unwrap-panic (map-get? event-consensus event-id)))
      (weight (* confidence reputation))
    )
    ;; Simplified consensus tracking - in practice would be more sophisticated
    (map-set event-consensus event-id (merge consensus {
      total-weight: (+ (get total-weight consensus) weight),
      consensus-result: (some result),
      confidence-score: (+ (get confidence-score consensus) weight),
      participating-oracles: (+ (get participating-oracles consensus) u1)
    }))
  )
)

(define-private (distribute-oracle-rewards (event-id uint) (correct-result uint))
  (let 
    (
      (reward-per-oracle u100000) ;; 0.1 STX per correct submission
    )
    ;; Simplified reward distribution - would iterate through all submissions
    (var-set total-oracle-rewards (+ (var-get total-oracle-rewards) reward-per-oracle))
  )
)

(define-private (penalize-incorrect-oracles (event-id uint) (correct-result uint))
  ;; Simplified penalty system - would reduce reputation scores
  true
)

;; Read Only Functions

(define-read-only (get-sports-event (event-id uint))
  (map-get? sports-events event-id)
)

(define-read-only (get-oracle-info (oracle principal))
  (map-get? oracle-registry oracle)
)

(define-read-only (get-oracle-submission (event-id uint) (oracle principal))
  (map-get? oracle-submissions {event-id: event-id, oracle: oracle})
)

(define-read-only (get-event-consensus (event-id uint))
  (map-get? event-consensus event-id)
)

(define-read-only (get-dispute-case (event-id uint))
  (map-get? dispute-cases event-id)
)

(define-read-only (get-oracle-rewards (oracle principal))
  (map-get? oracle-rewards oracle)
)

(define-read-only (calculate-oracle-accuracy (oracle principal))
  (let 
    (
      (oracle-data (unwrap! (map-get? oracle-registry oracle) u0))
    )
    (if (> (get total-submissions oracle-data) u0)
      (/ (* (get correct-submissions oracle-data) u100) (get total-submissions oracle-data))
      u0
    )
  )
)

(define-read-only (get-platform-stats)
  {
    next-event-id: (var-get next-event-id),
    oracle-reward-pool: (var-get oracle-reward-pool),
    total-oracle-rewards: (var-get total-oracle-rewards),
    active-oracles: (var-get active-oracles)
  }
)

