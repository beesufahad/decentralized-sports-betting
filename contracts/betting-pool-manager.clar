;; Betting Pool Manager Contract
;; Create and manage betting pools for sporting events, calculate odds, handle bet placements

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-unauthorized (err u300))
(define-constant err-not-found (err u301))
(define-constant err-invalid-bet (err u302))
(define-constant err-pool-closed (err u303))
(define-constant err-insufficient-funds (err u304))
(define-constant err-already-settled (err u305))
(define-constant min-bet-amount u1000000) ;; 1 STX minimum
(define-constant platform-fee u200) ;; 2% platform fee

;; Data Variables
(define-data-var next-pool-id uint u1)
(define-data-var next-bet-id uint u1)
(define-data-var total-volume uint u0)
(define-data-var active-pools uint u0)

;; Data Maps
(define-map betting-pools uint {
  event-name: (string-ascii 100),
  sport-category: (string-ascii 50),
  event-date: uint,
  outcomes: (list 10 (string-ascii 50)),
  total-pool: uint,
  outcome-pools: (list 10 uint),
  status: (string-ascii 20),
  created-at: uint,
  closes-at: uint,
  settled-at: (optional uint),
  winning-outcome: (optional uint),
  creator: principal
})

(define-map user-bets uint {
  bettor: principal,
  pool-id: uint,
  outcome-index: uint,
  amount: uint,
  placed-at: uint,
  odds-at-placement: uint,
  payout-claimed: bool
})

(define-map pool-statistics uint {
  total-bets: uint,
  unique-bettors: uint,
  average-bet: uint,
  largest-bet: uint,
  total-payouts: uint
})

(define-map bettor-profiles principal {
  total-bets: uint,
  total-wagered: uint,
  total-winnings: uint,
  win-rate: uint,
  join-date: uint
})

(define-map outcome-odds uint {
  pool-id: uint,
  odds: (list 10 uint),
  last-updated: uint
})

;; Public Functions

;; Create a new betting pool
(define-public (create-betting-pool
  (event-name (string-ascii 100))
  (sport-category (string-ascii 50))
  (event-date uint)
  (outcomes (list 10 (string-ascii 50)))
  (betting-closes-at uint))
  (let 
    (
      (pool-id (var-get next-pool-id))
      (outcomes-count (len outcomes))
    )
    (asserts! (> outcomes-count u1) err-invalid-bet)
    (asserts! (> betting-closes-at stacks-block-height) err-invalid-bet)
    (asserts! (> event-date betting-closes-at) err-invalid-bet)
    
    ;; Create betting pool
    (map-set betting-pools pool-id {
      event-name: event-name,
      sport-category: sport-category,
      event-date: event-date,
      outcomes: outcomes,
      total-pool: u0,
      outcome-pools: (map get-zero outcomes),
      status: "open",
      created-at: stacks-block-height,
      closes-at: betting-closes-at,
      settled-at: none,
      winning-outcome: none,
      creator: tx-sender
    })
    
    ;; Initialize pool statistics
    (map-set pool-statistics pool-id {
      total-bets: u0,
      unique-bettors: u0,
      average-bet: u0,
      largest-bet: u0,
      total-payouts: u0
    })
    
    ;; Initialize odds
    (map-set outcome-odds pool-id {
      pool-id: pool-id,
      odds: (map get-even-odds outcomes),
      last-updated: stacks-block-height
    })
    
    (var-set next-pool-id (+ pool-id u1))
    (var-set active-pools (+ (var-get active-pools) u1))
    (ok pool-id)
  )
)

;; Place a bet on an outcome
(define-public (place-bet (pool-id uint) (outcome-index uint) (amount uint))
  (let 
    (
      (pool (unwrap! (map-get? betting-pools pool-id) err-not-found))
      (bet-id (var-get next-bet-id))
      (stats (unwrap! (map-get? pool-statistics pool-id) err-not-found))
      (current-odds (get-current-odds pool-id))
    )
    (asserts! (>= amount min-bet-amount) err-insufficient-funds)
    (asserts! (is-eq (get status pool) "open") err-pool-closed)
    (asserts! (< stacks-block-height (get closes-at pool)) err-pool-closed)
    (asserts! (< outcome-index (len (get outcomes pool))) err-invalid-bet)
    
    ;; Transfer bet amount to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Record bet
    (map-set user-bets bet-id {
      bettor: tx-sender,
      pool-id: pool-id,
      outcome-index: outcome-index,
      amount: amount,
      placed-at: stacks-block-height,
      odds-at-placement: (unwrap-panic (element-at current-odds outcome-index)),
      payout-claimed: false
    })
    
    ;; Update pool totals
    (let 
      (
        (new-total (+ (get total-pool pool) amount))
        (updated-outcome-pools (update-outcome-pool (get outcome-pools pool) outcome-index amount))
      )
      (map-set betting-pools pool-id (merge pool {
        total-pool: new-total,
        outcome-pools: updated-outcome-pools
      }))
    )
    
    ;; Update statistics
    (map-set pool-statistics pool-id (merge stats {
      total-bets: (+ (get total-bets stats) u1),
      average-bet: (/ (+ (* (get average-bet stats) (get total-bets stats)) amount) (+ (get total-bets stats) u1)),
      largest-bet: (if (> amount (get largest-bet stats)) amount (get largest-bet stats))
    }))
    
    ;; Update bettor profile
    (update-bettor-profile tx-sender amount)
    
    ;; Update odds
    (update-pool-odds pool-id)
    
    (var-set next-bet-id (+ bet-id u1))
    (var-set total-volume (+ (var-get total-volume) amount))
    (ok bet-id)
  )
)

;; Settle a betting pool with winning outcome
(define-public (settle-pool (pool-id uint) (winning-outcome-index uint))
  (let 
    (
      (pool (unwrap! (map-get? betting-pools pool-id) err-not-found))
      (stats (unwrap! (map-get? pool-statistics pool-id) err-not-found))
    )
    (asserts! (or (is-eq tx-sender (get creator pool)) (is-eq tx-sender contract-owner)) err-unauthorized)
    (asserts! (is-eq (get status pool) "open") err-already-settled)
    (asserts! (>= stacks-block-height (get closes-at pool)) err-pool-closed)
    (asserts! (< winning-outcome-index (len (get outcomes pool))) err-invalid-bet)
    
    ;; Update pool status
    (map-set betting-pools pool-id (merge pool {
      status: "settled",
      settled-at: (some stacks-block-height),
      winning-outcome: (some winning-outcome-index)
    }))
    
    (var-set active-pools (- (var-get active-pools) u1))
    (ok true)
  )
)

;; Claim payout for winning bet
(define-public (claim-payout (bet-id uint))
  (let 
    (
      (bet (unwrap! (map-get? user-bets bet-id) err-not-found))
      (pool (unwrap! (map-get? betting-pools (get pool-id bet)) err-not-found))
    )
    (asserts! (is-eq (get bettor bet) tx-sender) err-unauthorized)
    (asserts! (not (get payout-claimed bet)) err-already-settled)
    (asserts! (is-eq (get status pool) "settled") err-pool-closed)
    
    (match (get winning-outcome pool)
      winning-index 
        (if (is-eq (get outcome-index bet) winning-index)
          (let 
            (
              (payout-amount (calculate-payout (get pool-id bet) (get amount bet) (get outcome-index bet)))
            )
            ;; Transfer payout
            (try! (as-contract (stx-transfer? payout-amount tx-sender (get bettor bet))))
            
            ;; Mark as claimed
            (map-set user-bets bet-id (merge bet {
              payout-claimed: true
            }))
            
            ;; Update bettor profile
            (update-bettor-winnings tx-sender payout-amount)
            
            (ok payout-amount)
          )
          err-invalid-bet ;; Losing bet
        )
      err-not-found ;; No winning outcome set
    )
  )
)

;; Close betting for a pool
(define-public (close-betting (pool-id uint))
  (let 
    (
      (pool (unwrap! (map-get? betting-pools pool-id) err-not-found))
    )
    (asserts! (or (is-eq tx-sender (get creator pool)) (>= stacks-block-height (get closes-at pool))) err-unauthorized)
    (asserts! (is-eq (get status pool) "open") err-already-settled)
    
    (map-set betting-pools pool-id (merge pool {
      status: "closed"
    }))
    
    (ok true)
  )
)

;; Private Functions

(define-private (get-zero (item (string-ascii 50)))
  u0
)

(define-private (get-even-odds (outcome (string-ascii 50)))
  u10000 ;; Even odds initially
)

(define-private (update-outcome-pool (pools (list 10 uint)) (index uint) (amount uint))
  (let 
    (
      (current-amount (unwrap-panic (element-at pools index)))
      (new-amount (+ current-amount amount))
    )
    (unwrap-panic (replace-at? pools index new-amount))
  )
)

(define-private (update-bettor-profile (bettor principal) (amount uint))
  (let 
    (
      (profile (default-to 
        {total-bets: u0, total-wagered: u0, total-winnings: u0, win-rate: u0, join-date: stacks-block-height} 
        (map-get? bettor-profiles bettor)))
    )
    (map-set bettor-profiles bettor (merge profile {
      total-bets: (+ (get total-bets profile) u1),
      total-wagered: (+ (get total-wagered profile) amount)
    }))
  )
)

(define-private (update-bettor-winnings (bettor principal) (winnings uint))
  (let 
    (
      (profile (unwrap-panic (map-get? bettor-profiles bettor)))
    )
    (map-set bettor-profiles bettor (merge profile {
      total-winnings: (+ (get total-winnings profile) winnings),
      win-rate: (/ (* (+ (get total-winnings profile) winnings) u100) (get total-wagered profile))
    }))
  )
)

(define-private (update-pool-odds (pool-id uint))
  (let 
    (
      (pool (unwrap-panic (map-get? betting-pools pool-id)))
      (new-odds (calculate-odds (get total-pool pool) (get outcome-pools pool)))
    )
    (map-set outcome-odds pool-id {
      pool-id: pool-id,
      odds: new-odds,
      last-updated: stacks-block-height
    })
  )
)

(define-private (calculate-odds (total-pool uint) (outcome-pools (list 10 uint)))
  (map calculate-individual-odds outcome-pools)
)

(define-private (calculate-individual-odds (pool-amount uint))
  (if (> pool-amount u0)
    (/ u10000000 pool-amount) ;; Simple inverse relationship
    u10000 ;; Default odds
  )
)

;; Read Only Functions

(define-read-only (get-betting-pool (pool-id uint))
  (map-get? betting-pools pool-id)
)

(define-read-only (get-user-bet (bet-id uint))
  (map-get? user-bets bet-id)
)

(define-read-only (get-pool-statistics (pool-id uint))
  (map-get? pool-statistics pool-id)
)

(define-read-only (get-bettor-profile (bettor principal))
  (map-get? bettor-profiles bettor)
)

(define-read-only (get-current-odds (pool-id uint))
  (match (map-get? outcome-odds pool-id)
    odds-data (get odds odds-data)
    (list)
  )
)

(define-read-only (calculate-payout (pool-id uint) (bet-amount uint) (outcome-index uint))
  (let 
    (
      (pool (unwrap! (map-get? betting-pools pool-id) u0))
      (winning-pool (unwrap! (element-at (get outcome-pools pool) outcome-index) u0))
      (total-pool (get total-pool pool))
      (platform-fee-amount (/ (* total-pool platform-fee) u10000))
      (distributable-amount (- total-pool platform-fee-amount))
    )
    (if (> winning-pool u0)
      (/ (* bet-amount distributable-amount) winning-pool)
      u0
    )
  )
)

(define-read-only (get-platform-stats)
  {
    next-pool-id: (var-get next-pool-id),
    next-bet-id: (var-get next-bet-id),
    total-volume: (var-get total-volume),
    active-pools: (var-get active-pools),
    platform-fee: platform-fee
  }
)

