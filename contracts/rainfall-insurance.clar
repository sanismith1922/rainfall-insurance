;; Rainfall Insurance Protocol
;; A decentralized agricultural insurance system for weather-based risk management

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-invalid-policy (err u102))
(define-constant err-policy-expired (err u103))
(define-constant err-policy-exists (err u104))
(define-constant err-insufficient-premium (err u105))
(define-constant err-claim-already-processed (err u106))
(define-constant err-no-active-policy (err u107))
(define-constant err-conditions-not-met (err u108))
(define-constant err-invalid-oracle (err u109))
(define-constant err-insufficient-balance (err u110))
(define-constant err-invalid-coordinates (err u111))
(define-constant err-invalid-threshold (err u112))
(define-constant err-contract-paused (err u113))
(define-constant err-weather-data-not-found (err u114))
(define-constant err-invalid-period (err u115))

;; Protocol parameters
(define-data-var protocol-paused bool false)
(define-data-var minimum-premium uint u1000000)
(define-data-var maximum-coverage uint u100000000)
(define-data-var protocol-fee-percentage uint u5)
(define-data-var minimum-policy-duration uint u30)
(define-data-var maximum-policy-duration uint u365)
(define-data-var accumulated-fees uint u0)

;; Data structures
(define-map policies
  { farmer: principal }
  {
    coverage-amount: uint,
    premium-paid: uint,
    start-block: uint,
    end-block: uint,
    latitude: int,
    longitude: int,
    drought-threshold-mm: uint,
    flood-threshold-mm: uint,
    active: bool,
    claim-processed: bool
  }
)

(define-map weather-data
  { oracle: principal, location-hash: (buff 32), period-start: uint, period-end: uint }
  {
    rainfall-mm: uint,
    latitude: int,
    longitude: int,
    recorded-at-block: uint,
    verified: bool
  }
)

(define-map oracle-operators
  { oracle: principal }
  {
    authorized: bool,
    total-submissions: uint,
    last-submission-block: uint
  }
)

(define-map claim-records
  { farmer: principal, claim-id: uint }
  {
    payout-amount: uint,
    claim-block: uint,
    weather-event-type: (string-ascii 10),
    processed: bool
  }
)

(define-data-var claim-nonce uint u0)
(define-data-var total-policies-issued uint u0)
(define-data-var total-claims-paid uint u0)
(define-data-var total-premium-collected uint u0)

;; Private helper functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-oracle (oracle principal))
  (default-to false
    (get authorized (map-get? oracle-operators { oracle: oracle }))
  )
)

(define-private (calculate-fee (amount uint))
  (/ (* amount (var-get protocol-fee-percentage)) u100)
)

(define-private (calculate-payout-amount (coverage uint) (rainfall uint) (threshold uint) (is-drought bool))
  (let
    (
      (deviation (if is-drought
                   (if (< rainfall threshold) (- threshold rainfall) u0)
                   (if (> rainfall threshold) (- rainfall threshold) u0)))
      (severity-multiplier (if (> deviation u100) u100 (if (> deviation u50) u75 (if (> deviation u20) u50 u25))))
    )
    (/ (* coverage severity-multiplier) u100)
  )
)

(define-private (generate-location-hash (lat int) (lon int))
  (sha256 (concat
    (unwrap-panic (to-consensus-buff? lat))
    (unwrap-panic (to-consensus-buff? lon))
  ))
)

(define-private (validate-coordinates (lat int) (lon int))
  (and
    (and (>= lat -90000) (<= lat 90000))
    (and (>= lon -180000) (<= lon 180000))
  )
)

(define-private (is-within-location (lat1 int) (lon1 int) (lat2 int) (lon2 int) (tolerance int))
  (and
    (<= (abs-int (- lat1 lat2)) tolerance)
    (<= (abs-int (- lon1 lon2)) tolerance)
  )
)

(define-private (abs-int (value int))
  (if (< value 0) (* value -1) value)
)

;; Read-only functions
(define-read-only (get-policy (farmer principal))
  (map-get? policies { farmer: farmer })
)

(define-read-only (get-weather-data (oracle principal) (location-hash (buff 32)) (period-start uint) (period-end uint))
  (map-get? weather-data { oracle: oracle, location-hash: location-hash, period-start: period-start, period-end: period-end })
)

(define-read-only (get-oracle-info (oracle principal))
  (map-get? oracle-operators { oracle: oracle })
)

(define-read-only (get-claim-record (farmer principal) (claim-id uint))
  (map-get? claim-records { farmer: farmer, claim-id: claim-id })
)

(define-read-only (is-policy-active (farmer principal))
  (match (map-get? policies { farmer: farmer })
    policy (and
            (get active policy)
            (not (get claim-processed policy))
          )
    false
  )
)

(define-read-only (get-protocol-stats)
  {
    total-policies: (var-get total-policies-issued),
    total-claims: (var-get total-claims-paid),
    total-premiums: (var-get total-premium-collected),
    accumulated-fees: (var-get accumulated-fees),
    contract-paused: (var-get protocol-paused)
  }
)

(define-read-only (calculate-premium (coverage-amount uint) (duration-blocks uint))
  (let
    (
      (base-rate u3)
      (duration-factor (/ duration-blocks u144))
      (premium (/ (* coverage-amount base-rate duration-factor) u100))
    )
    (if (>= premium (var-get minimum-premium))
      premium
      (var-get minimum-premium)
    )
  )
)

;; Administrative functions
(define-public (add-oracle (oracle principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map-set oracle-operators
      { oracle: oracle }
      {
        authorized: true,
        total-submissions: u0,
        last-submission-block: u0
      }
    ))
  )
)

(define-public (remove-oracle (oracle principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map-set oracle-operators
      { oracle: oracle }
      { authorized: false, total-submissions: u0, last-submission-block: u0 }
    ))
  )
)

(define-public (toggle-pause)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (var-set protocol-paused (not (var-get protocol-paused))))
  )
)

(define-public (update-minimum-premium (new-minimum uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (var-set minimum-premium new-minimum))
  )
)

(define-public (update-protocol-fee (new-fee-percentage uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (<= new-fee-percentage u20) err-invalid-threshold)
    (ok (var-set protocol-fee-percentage new-fee-percentage))
  )
)

(define-public (withdraw-fees (amount uint))
  (let
    (
      (current-fees (var-get accumulated-fees))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (<= amount current-fees) err-insufficient-balance)
    (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
    (var-set accumulated-fees (- current-fees amount))
    (ok amount)
  )
)

;; Core policy functions
(define-public (purchase-policy
  (coverage-amount uint)
  (duration-blocks uint)
  (latitude int)
  (longitude int)
  (drought-threshold uint)
  (flood-threshold uint)
)
  (let
    (
      (premium (calculate-premium coverage-amount duration-blocks))
      (fee (calculate-fee premium))
      (total-cost (+ premium fee))
    )
    (asserts! (not (var-get protocol-paused)) err-contract-paused)
    (asserts! (is-none (map-get? policies { farmer: tx-sender })) err-policy-exists)
    (asserts! (validate-coordinates latitude longitude) err-invalid-coordinates)
    (asserts! (>= coverage-amount (var-get minimum-premium)) err-insufficient-premium)
    (asserts! (<= coverage-amount (var-get maximum-coverage)) err-invalid-policy)
    (asserts! (>= duration-blocks (var-get minimum-policy-duration)) err-invalid-period)
    (asserts! (<= duration-blocks (var-get maximum-policy-duration)) err-invalid-period)
    (asserts! (and (> drought-threshold u0) (> flood-threshold u0)) err-invalid-threshold)
    
    (try! (stx-transfer? total-cost tx-sender (as-contract tx-sender)))
    
    (map-set policies
      { farmer: tx-sender }
      {
        coverage-amount: coverage-amount,
        premium-paid: premium,
        start-block: stacks-block-height,
        end-block: (+ stacks-block-height duration-blocks),
        latitude: latitude,
        longitude: longitude,
        drought-threshold-mm: drought-threshold,
        flood-threshold-mm: flood-threshold,
        active: true,
        claim-processed: false
      }
    )
    
    (var-set accumulated-fees (+ (var-get accumulated-fees) fee))
    (var-set total-policies-issued (+ (var-get total-policies-issued) u1))
    (var-set total-premium-collected (+ (var-get total-premium-collected) premium))
    
    (ok { policy-id: tx-sender, premium: premium, fee: fee, coverage: coverage-amount })
  )
)

;; Oracle function to submit weather data
(define-public (submit-weather-data
  (latitude int)
  (longitude int)
  (period-start-block uint)
  (period-end-block uint)
  (rainfall-mm uint)
)
  (let
    (
      (location-hash (generate-location-hash latitude longitude))
    )
    (asserts! (is-authorized-oracle tx-sender) err-invalid-oracle)
    (asserts! (validate-coordinates latitude longitude) err-invalid-coordinates)
    (asserts! (< period-start-block period-end-block) err-invalid-period)
    (asserts! (<= period-end-block stacks-block-height) err-invalid-period)
    
    (map-set weather-data
      { oracle: tx-sender, location-hash: location-hash, period-start: period-start-block, period-end: period-end-block }
      {
        rainfall-mm: rainfall-mm,
        latitude: latitude,
        longitude: longitude,
        recorded-at-block: stacks-block-height,
        verified: true
      }
    )
    
    (match (map-get? oracle-operators { oracle: tx-sender })
      oracle-info (map-set oracle-operators
                    { oracle: tx-sender }
                    {
                      authorized: true,
                      total-submissions: (+ (get total-submissions oracle-info) u1),
                      last-submission-block: stacks-block-height
                    }
                  )
      false
    )
    
    (ok { location-hash: location-hash, rainfall: rainfall-mm, recorded: stacks-block-height })
  )
)

;; Claim submission function
(define-public (submit-claim (oracle-address principal) (period-start uint) (period-end uint))
  (let
    (
      (policy (unwrap! (map-get? policies { farmer: tx-sender }) err-no-active-policy))
      (location-hash (generate-location-hash (get latitude policy) (get longitude policy)))
      (weather (unwrap! (map-get? weather-data 
                         { oracle: oracle-address, 
                           location-hash: location-hash, 
                           period-start: period-start, 
                           period-end: period-end })
                       err-weather-data-not-found))
      (rainfall (get rainfall-mm weather))
      (drought-triggered (< rainfall (get drought-threshold-mm policy)))
      (flood-triggered (> rainfall (get flood-threshold-mm policy)))
      (claim-valid (or drought-triggered flood-triggered))
      (payout (if drought-triggered
                (calculate-payout-amount (get coverage-amount policy) rainfall (get drought-threshold-mm policy) true)
                (calculate-payout-amount (get coverage-amount policy) rainfall (get flood-threshold-mm policy) false)))
      (current-claim-id (var-get claim-nonce))
    )
    (asserts! (not (var-get protocol-paused)) err-contract-paused)
    (asserts! (get active policy) err-invalid-policy)
    (asserts! (not (get claim-processed policy)) err-claim-already-processed)
    (asserts! (>= stacks-block-height (get start-block policy)) err-policy-expired)
    (asserts! (<= stacks-block-height (get end-block policy)) err-policy-expired)
    (asserts! claim-valid err-conditions-not-met)
    (asserts! (get verified weather) err-weather-data-not-found)
    
    (try! (as-contract (stx-transfer? payout tx-sender tx-sender)))
    
    (map-set policies
      { farmer: tx-sender }
      (merge policy { claim-processed: true, active: false })
    )
    
    (map-set claim-records
      { farmer: tx-sender, claim-id: current-claim-id }
      {
        payout-amount: payout,
        claim-block: stacks-block-height,
        weather-event-type: (if drought-triggered "drought" "flood"),
        processed: true
      }
    )
    
    (var-set claim-nonce (+ current-claim-id u1))
    (var-set total-claims-paid (+ (var-get total-claims-paid) payout))
    
    (ok { claim-id: current-claim-id, payout: payout, event-type: (if drought-triggered "drought" "flood") })
  )
)

;; Cancel policy (only before it becomes active)
(define-public (cancel-policy)
  (let
    (
      (policy (unwrap! (map-get? policies { farmer: tx-sender }) err-no-active-policy))
      (refund-amount (- (get premium-paid policy) (calculate-fee (get premium-paid policy))))
    )
    (asserts! (not (var-get protocol-paused)) err-contract-paused)
    (asserts! (get active policy) err-invalid-policy)
    (asserts! (> (get start-block policy) stacks-block-height) err-policy-expired)
    (asserts! (not (get claim-processed policy)) err-claim-already-processed)
    
    (try! (as-contract (stx-transfer? refund-amount tx-sender tx-sender)))
    
    (map-set policies
      { farmer: tx-sender }
      (merge policy { active: false })
    )
    
    (ok { refunded: refund-amount })
  )
)

;; title: rainfall-insurance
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

