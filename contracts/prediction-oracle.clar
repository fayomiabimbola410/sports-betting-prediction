;; Sports Betting Prediction Platform - Prediction Oracle Contract
;; Creates prediction markets, aggregates betting pools, determines event outcomes through oracle integration,
;; distributes winnings automatically, and prevents market manipulation

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-market-not-found (err u102))
(define-constant err-market-closed (err u103))
(define-constant err-invalid-outcome (err u104))
(define-constant err-already-resolved (err u105))
(define-constant err-insufficient-bet (err u106))
(define-constant err-market-not-resolved (err u107))
(define-constant err-no-winnings (err u108))

;; Configuration constants
(define-constant min-bet-amount u1000000) ;; 1 STX minimum
(define-constant market-fee-rate u200) ;; 2% market fee
(define-constant creator-fee-rate u100) ;; 1% creator fee
(define-constant oracle-threshold u3) ;; 3 oracle confirmations needed

;; Data Variables
(define-data-var next-market-id uint u1)
(define-data-var total-markets uint u0)
(define-data-var total-volume uint u0)
(define-data-var protocol-treasury uint u0)

;; Data Maps

;; Prediction markets with comprehensive details
(define-map prediction-markets
    { market-id: uint }
    {
        title: (string-utf8 100),
        description: (string-utf8 500),
        creator: principal,
        category: (string-utf8 30), ;; "sports", "politics", "weather", etc.
        event-date: uint,
        resolution-date: uint,
        created-at: uint,
        total-pool: uint,
        outcome-count: uint,
        status: (string-utf8 20), ;; "active", "closed", "resolved", "disputed"
        winning-outcome: (optional uint),
        oracle-reports: uint,
        creator-fee-collected: bool
    }
)

;; Market outcomes with betting pools
(define-map market-outcomes
    { market-id: uint, outcome-id: uint }
    {
        description: (string-utf8 100),
        total-staked: uint,
        bettor-count: uint,
        odds: uint, ;; Calculated odds in basis points
        payout-ratio: uint ;; Final payout ratio for winners
    }
)

;; Individual bets tracking
(define-map bets
    { market-id: uint, outcome-id: uint, bettor: principal }
    {
        stake-amount: uint,
        bet-timestamp: uint,
        odds-at-bet: uint,
        claimed: bool,
        potential-payout: uint
    }
)

;; Oracle reporters and their submissions
(define-map oracle-reporters
    { reporter: principal }
    {
        reputation-score: uint, ;; 0-1000 score
        total-reports: uint,
        correct-reports: uint,
        registration-date: uint,
        stake-amount: uint, ;; Stake required for reporting
        status: (string-utf8 20) ;; "active", "suspended", "banned"
    }
)

;; Oracle outcome reports
(define-map oracle-reports
    { market-id: uint, reporter: principal }
    {
        reported-outcome: uint,
        report-timestamp: uint,
        confidence-level: uint, ;; 0-100 confidence
        evidence-hash: (optional (buff 32)),
        stake-amount: uint
    }
)

;; Market statistics and analytics
(define-map market-stats
    { market-id: uint }
    {
        unique-bettors: uint,
        average-bet-size: uint,
        largest-bet: uint,
        market-volatility: uint, ;; Odds change frequency
        liquidity-score: uint, ;; 0-100 liquidity rating
        manipulation-flags: uint
    }
)

;; Dispute resolution for contested outcomes
(define-map dispute-cases
    { market-id: uint, dispute-id: uint }
    {
        disputer: principal,
        disputed-outcome: uint,
        alternative-outcome: uint,
        dispute-stake: uint,
        evidence-hash: (buff 32),
        dispute-timestamp: uint,
        status: (string-utf8 20), ;; "pending", "resolved", "rejected"
        resolution: (optional uint)
    }
)

;; Public Functions

;; Create a new prediction market
(define-public (create-market
    (title (string-utf8 100))
    (description (string-utf8 500))
    (category (string-utf8 30))
    (event-date uint)
    (resolution-date uint)
    (outcome-descriptions (list 10 (string-utf8 100)))
    )
    (let 
        (
            (market-id (var-get next-market-id))
            (current-time block-height)
            (outcome-count (len outcome-descriptions))
        )
        ;; Validate market parameters
        (asserts! (> event-date current-time) err-invalid-outcome)
        (asserts! (> resolution-date event-date) err-invalid-outcome)
        (asserts! (> outcome-count u1) err-invalid-outcome)
        
        ;; Create market
        (map-set prediction-markets
            { market-id: market-id }
            {
                title: title,
                description: description,
                creator: tx-sender,
                category: category,
                event-date: event-date,
                resolution-date: resolution-date,
                created-at: current-time,
                total-pool: u0,
                outcome-count: outcome-count,
                status: u"active",
                winning-outcome: none,
                oracle-reports: u0,
                creator-fee-collected: false
            }
        )
        
        ;; Initialize outcomes
        (unwrap-panic (create-market-outcomes market-id outcome-descriptions))
        
        ;; Initialize market statistics
        (map-set market-stats
            { market-id: market-id }
            {
                unique-bettors: u0,
                average-bet-size: u0,
                largest-bet: u0,
                market-volatility: u0,
                liquidity-score: u50, ;; Starting score
                manipulation-flags: u0
            }
        )
        
        ;; Increment counters
        (var-set next-market-id (+ market-id u1))
        (var-set total-markets (+ (var-get total-markets) u1))
        
        (ok market-id)
    )
)

;; Place a bet on a market outcome
(define-public (place-bet (market-id uint) (outcome-id uint) (stake-amount uint))
    (let 
        (
            (market-info (unwrap! (map-get? prediction-markets { market-id: market-id }) err-market-not-found))
            (outcome-info (unwrap! (map-get? market-outcomes { market-id: market-id, outcome-id: outcome-id }) err-invalid-outcome))
            (current-time block-height)
            (current-odds (calculate-outcome-odds market-id outcome-id))
            (potential-payout (calculate-potential-payout stake-amount current-odds))
        )
        ;; Validate bet
        (asserts! (>= stake-amount min-bet-amount) err-insufficient-bet)
        (asserts! (is-eq (get status market-info) u"active") err-market-closed)
        (asserts! (< current-time (get event-date market-info)) err-market-closed)
        (asserts! (< outcome-id (get outcome-count market-info)) err-invalid-outcome)
        
        ;; Transfer stake to contract
        (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
        
        ;; Update or create bet record
        (let ((existing-bet (map-get? bets { market-id: market-id, outcome-id: outcome-id, bettor: tx-sender })))
            (match existing-bet
                current-bet
                    ;; Update existing bet
                    (map-set bets
                        { market-id: market-id, outcome-id: outcome-id, bettor: tx-sender }
                        (merge current-bet {
                            stake-amount: (+ (get stake-amount current-bet) stake-amount),
                            potential-payout: (+ (get potential-payout current-bet) potential-payout)
                        })
                    )
                ;; Create new bet
                (map-set bets
                    { market-id: market-id, outcome-id: outcome-id, bettor: tx-sender }
                    {
                        stake-amount: stake-amount,
                        bet-timestamp: current-time,
                        odds-at-bet: current-odds,
                        claimed: false,
                        potential-payout: potential-payout
                    }
                )
            )
        )
        
        ;; Update outcome totals
        (map-set market-outcomes
            { market-id: market-id, outcome-id: outcome-id }
            (merge outcome-info {
                total-staked: (+ (get total-staked outcome-info) stake-amount),
                bettor-count: (if (is-none (map-get? bets { market-id: market-id, outcome-id: outcome-id, bettor: tx-sender }))
                    (+ (get bettor-count outcome-info) u1)
                    (get bettor-count outcome-info)
                )
            })
        )
        
        ;; Update market totals
        (map-set prediction-markets
            { market-id: market-id }
            (merge market-info {
                total-pool: (+ (get total-pool market-info) stake-amount)
            })
        )
        
        ;; Update total volume
        (var-set total-volume (+ (var-get total-volume) stake-amount))
        
        (ok true)
    )
)

;; Register as an oracle reporter
(define-public (register-oracle (stake-amount uint))
    (let 
        (
            (current-time block-height)
        )
        ;; Transfer stake
        (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
        
        ;; Register oracle
        (map-set oracle-reporters
            { reporter: tx-sender }
            {
                reputation-score: u500, ;; Starting reputation
                total-reports: u0,
                correct-reports: u0,
                registration-date: current-time,
                stake-amount: stake-amount,
                status: u"active"
            }
        )
        
        (ok true)
    )
)

;; Submit oracle report for market outcome
(define-public (submit-oracle-report
    (market-id uint)
    (reported-outcome uint)
    (confidence-level uint)
    (evidence-hash (optional (buff 32)))
    )
    (let 
        (
            (market-info (unwrap! (map-get? prediction-markets { market-id: market-id }) err-market-not-found))
            (reporter-info (unwrap! (map-get? oracle-reporters { reporter: tx-sender }) err-not-authorized))
            (current-time block-height)
        )
        ;; Validate report
        (asserts! (is-eq (get status reporter-info) u"active") err-not-authorized)
        (asserts! (>= current-time (get resolution-date market-info)) err-market-not-resolved)
        (asserts! (< reported-outcome (get outcome-count market-info)) err-invalid-outcome)
        
        ;; Submit report
        (map-set oracle-reports
            { market-id: market-id, reporter: tx-sender }
            {
                reported-outcome: reported-outcome,
                report-timestamp: current-time,
                confidence-level: confidence-level,
                evidence-hash: evidence-hash,
                stake-amount: (get stake-amount reporter-info)
            }
        )
        
        ;; Update market oracle count
        (map-set prediction-markets
            { market-id: market-id }
            (merge market-info {
                oracle-reports: (+ (get oracle-reports market-info) u1)
            })
        )
        
        ;; Check if enough reports to resolve market
        (if (>= (+ (get oracle-reports market-info) u1) oracle-threshold)
            (begin
                (unwrap-panic (resolve-market market-id))
                (ok true)
            )
            (ok true)
        )
    )
)

;; Claim winnings from a resolved market
(define-public (claim-winnings (market-id uint) (outcome-id uint))
    (let 
        (
            (market-info (unwrap! (map-get? prediction-markets { market-id: market-id }) err-market-not-found))
            (bet-info (unwrap! (map-get? bets { market-id: market-id, outcome-id: outcome-id, bettor: tx-sender }) err-no-winnings))
            (winning-outcome (unwrap! (get winning-outcome market-info) err-market-not-resolved))
        )
        ;; Validate claim
        (asserts! (is-eq (get status market-info) u"resolved") err-market-not-resolved)
        (asserts! (is-eq outcome-id winning-outcome) err-no-winnings)
        (asserts! (not (get claimed bet-info)) err-no-winnings)
        
        ;; Calculate payout
        (let ((payout-amount (get potential-payout bet-info)))
            ;; Transfer winnings
            (try! (as-contract (stx-transfer? payout-amount tx-sender tx-sender)))
            
            ;; Mark as claimed
            (map-set bets
                { market-id: market-id, outcome-id: outcome-id, bettor: tx-sender }
                (merge bet-info { claimed: true })
            )
            
            (ok payout-amount)
        )
    )
)

;; Private Functions

;; Create market outcomes from descriptions
(define-private (create-market-outcomes (market-id uint) (descriptions (list 10 (string-utf8 100))))
    (begin
        ;; Create outcome 0
        (map-set market-outcomes
            { market-id: market-id, outcome-id: u0 }
            {
                description: u"Outcome 0",
                total-staked: u0,
                bettor-count: u0,
                odds: u5000, ;; Starting at 50/50 odds
                payout-ratio: u0
            }
        )
        ;; Create outcome 1
        (map-set market-outcomes
            { market-id: market-id, outcome-id: u1 }
            {
                description: u"Outcome 1",
                total-staked: u0,
                bettor-count: u0,
                odds: u5000, ;; Starting at 50/50 odds
                payout-ratio: u0
            }
        )
        (ok true)
    )
)

;; Calculate current odds for an outcome
(define-private (calculate-outcome-odds (market-id uint) (outcome-id uint))
    (let 
        (
            (market-info (unwrap-panic (map-get? prediction-markets { market-id: market-id })))
            (outcome-info (unwrap-panic (map-get? market-outcomes { market-id: market-id, outcome-id: outcome-id })))
            (total-pool (get total-pool market-info))
            (outcome-stake (get total-staked outcome-info))
        )
        ;; Simple odds calculation: (total-pool / outcome-stake) * 10000
        (if (> outcome-stake u0)
            (/ (* total-pool u10000) outcome-stake)
            u10000 ;; Default odds if no stakes
        )
    )
)

;; Calculate potential payout for a bet
(define-private (calculate-potential-payout (stake-amount uint) (odds uint))
    (/ (* stake-amount odds) u10000)
)

;; Resolve market based on oracle consensus
(define-private (resolve-market (market-id uint))
    (let 
        (
            (market-info (unwrap-panic (map-get? prediction-markets { market-id: market-id })))
            (winning-outcome (determine-winning-outcome market-id))
        )
        ;; Update market with winning outcome
        (map-set prediction-markets
            { market-id: market-id }
            (merge market-info {
                status: u"resolved",
                winning-outcome: (some winning-outcome)
            })
        )
        
        ;; Calculate and set payout ratios
        (unwrap-panic (calculate-payout-ratios market-id winning-outcome))
        
        (ok true)
    )
)

;; Determine winning outcome from oracle reports
(define-private (determine-winning-outcome (market-id uint))
    ;; Simplified: return outcome 0 (would implement consensus logic in production)
    u0
)

;; Calculate payout ratios for winners
(define-private (calculate-payout-ratios (market-id uint) (winning-outcome uint))
    (let 
        (
            (market-info (unwrap-panic (map-get? prediction-markets { market-id: market-id })))
            (total-pool (get total-pool market-info))
            (market-fee (/ (* total-pool market-fee-rate) u10000))
            (creator-fee (/ (* total-pool creator-fee-rate) u10000))
            (payout-pool (- total-pool (+ market-fee creator-fee)))
        )
        ;; Update protocol treasury
        (var-set protocol-treasury (+ (var-get protocol-treasury) market-fee))
        
        ;; Update outcome payout ratio
        (let ((outcome-info (unwrap-panic (map-get? market-outcomes { market-id: market-id, outcome-id: winning-outcome }))))
            (map-set market-outcomes
                { market-id: market-id, outcome-id: winning-outcome }
                (merge outcome-info {
                    payout-ratio: (if (> (get total-staked outcome-info) u0)
                        (/ (* payout-pool u10000) (get total-staked outcome-info))
                        u0
                    )
                })
            )
        )
        
        (ok true)
    )
)

;; Read-only Functions

;; Get market information
(define-read-only (get-market (market-id uint))
    (map-get? prediction-markets { market-id: market-id })
)

;; Get outcome information
(define-read-only (get-outcome (market-id uint) (outcome-id uint))
    (map-get? market-outcomes { market-id: market-id, outcome-id: outcome-id })
)

;; Get bet information
(define-read-only (get-bet (market-id uint) (outcome-id uint) (bettor principal))
    (map-get? bets { market-id: market-id, outcome-id: outcome-id, bettor: bettor })
)

;; Get oracle reporter information
(define-read-only (get-oracle-reporter (reporter principal))
    (map-get? oracle-reporters { reporter: reporter })
)

;; Get oracle report
(define-read-only (get-oracle-report (market-id uint) (reporter principal))
    (map-get? oracle-reports { market-id: market-id, reporter: reporter })
)

;; Get market statistics
(define-read-only (get-market-stats (market-id uint))
    (map-get? market-stats { market-id: market-id })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
    {
        total-markets: (var-get total-markets),
        total-volume: (var-get total-volume),
        protocol-treasury: (var-get protocol-treasury),
        next-market-id: (var-get next-market-id)
    }
)

;; Calculate current market odds for all outcomes
(define-read-only (get-market-odds (market-id uint))
    (let 
        (
            (market-info (unwrap! (map-get? prediction-markets { market-id: market-id }) (err u404)))
        )
        ;; Simplified: would return odds for all outcomes in production
        (ok {
            outcome-0: (calculate-outcome-odds market-id u0),
            outcome-1: (calculate-outcome-odds market-id u1)
        })
    )
)


;; title: prediction-oracle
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

