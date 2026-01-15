;; Multi-Currency Escrow Service
;; Secure cross-border transaction platform with oracle price feeds

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-expired (err u105))
(define-constant err-not-expired (err u106))
(define-constant err-already-funded (err u107))
(define-constant err-not-funded (err u108))
(define-constant err-stale-price (err u109))
(define-constant err-invalid-amount (err u110))
(define-constant err-invalid-oracle (err u111))
(define-constant err-paused (err u112))
(define-constant err-invalid-currency (err u113))
(define-constant err-price-not-available (err u114))

;; Status codes
(define-constant status-pending u0)
(define-constant status-funded u1)
(define-constant status-completed u2)
(define-constant status-disputed u3)
(define-constant status-refunded u4)
(define-constant status-cancelled u5)

;; Configuration
(define-constant price-staleness-threshold u144) ;; blocks (~24 hours)
(define-constant min-escrow-amount u1000)
(define-constant max-timeout-blocks u52560) ;; ~1 year

;; Data Variables
(define-data-var escrow-nonce uint u0)
(define-data-var contract-paused bool false)
(define-data-var total-escrows-created uint u0)
(define-data-var total-volume-stx uint u0)
(define-data-var platform-fee-percentage uint u25) ;; 0.25%
(define-data-var fee-collector principal contract-owner)

;; Data Maps
(define-map escrows
  uint
  {
    sender: principal,
    recipient: principal,
    arbiter: principal,
    amount-sender: uint,
    currency-sender: (string-ascii 10),
    amount-recipient: uint,
    currency-recipient: (string-ascii 10),
    status: uint,
    created-at: uint,
    timeout-blocks: uint,
    funded-at: uint,
    completed-at: uint,
    sender-confirmed: bool,
    recipient-confirmed: bool,
    price-at-creation: uint,
    price-at-settlement: uint
  }
)

(define-map price-feeds
  (string-ascii 20)
  {
    price: uint,
    updated-at: uint,
    updated-by: principal,
    decimals: uint
  }
)

(define-map authorized-oracles principal bool)

(define-map user-escrow-count principal uint)

(define-map dispute-details
  uint
  {
    raised-by: principal,
    raised-at: uint,
    reason: (string-ascii 256),
    resolved: bool,
    resolution: (string-ascii 256)
  }
)

(define-map escrow-fees
  uint
  {
    platform-fee: uint,
    oracle-fee: uint,
    total-fee: uint
  }
)

;; Private Functions

(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (check-paused)
  (if (var-get contract-paused)
    err-paused
    (ok true)
  )
)

(define-private (is-authorized-oracle (oracle principal))
  (default-to false (map-get? authorized-oracles oracle))
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-percentage)) u10000)
)

(define-private (increment-user-escrow-count (user principal))
  (let ((current-count (default-to u0 (map-get? user-escrow-count user))))
    (map-set user-escrow-count user (+ current-count u1))
  )
)

(define-private (build-pair-name (currency1 (string-ascii 10)) (currency2 (string-ascii 10)))
  (unwrap-panic (as-max-len? (concat (concat currency1 "/") currency2) u20))
)

(define-private (convert-amount (amount uint) (rate uint) (decimals uint))
  (/ (* amount rate) (pow u10 decimals))
)

;; Read-Only Functions

(define-read-only (get-escrow-details (escrow-id uint))
  (ok (map-get? escrows escrow-id))
)

(define-read-only (get-escrow-status (escrow-id uint))
  (match (map-get? escrows escrow-id)
    escrow-data (ok (get status escrow-data))
    err-not-found
  )
)

(define-read-only (get-current-price (pair-name (string-ascii 20)))
  (ok (map-get? price-feeds pair-name))
)

(define-read-only (get-oracle-status (oracle principal))
  (ok (is-authorized-oracle oracle))
)

(define-read-only (calculate-exchange (amount uint) (from-currency (string-ascii 10)) (to-currency (string-ascii 10)))
  (let (
    (pair-name (build-pair-name from-currency to-currency))
  )
    (match (map-get? price-feeds pair-name)
      feed-data
        (ok {
          converted-amount: (convert-amount amount (get price feed-data) (get decimals feed-data)),
          rate: (get price feed-data),
          last-updated: (get updated-at feed-data)
        })
      err-price-not-available
    )
  )
)

(define-read-only (get-user-escrow-count (user principal))
  (ok (default-to u0 (map-get? user-escrow-count user)))
)

(define-read-only (get-dispute-details (escrow-id uint))
  (ok (map-get? dispute-details escrow-id))
)

(define-read-only (get-contract-stats)
  (ok {
    total-escrows: (var-get total-escrows-created),
    total-volume: (var-get total-volume-stx),
    is-paused: (var-get contract-paused),
    platform-fee: (var-get platform-fee-percentage)
  })
)

(define-read-only (get-price-feed-info (pair-name (string-ascii 20)))
  (match (map-get? price-feeds pair-name)
    feed-data
      (ok {
        price: (get price feed-data),
        updated-at: (get updated-at feed-data),
        decimals: (get decimals feed-data),
        updated-by: (get updated-by feed-data)
      })
    err-price-not-available
  )
)

;; Public Functions

(define-public (create-escrow 
  (recipient principal)
  (amount-sender uint)
  (currency-sender (string-ascii 10))
  (amount-recipient uint)
  (currency-recipient (string-ascii 10))
  (timeout-blocks uint)
  (arbiter principal)
)
  (let (
    (escrow-id (var-get escrow-nonce))
    (pair-name (build-pair-name currency-sender currency-recipient))
  )
    (try! (check-paused))
    (asserts! (> amount-sender min-escrow-amount) err-invalid-amount)
    (asserts! (> amount-recipient u0) err-invalid-amount)
    (asserts! (<= timeout-blocks max-timeout-blocks) err-invalid-amount)
    (asserts! (not (is-eq tx-sender recipient)) err-unauthorized)
    
    (let (
      (current-price (match (map-get? price-feeds pair-name)
        feed-data (get price feed-data)
        u0
      ))
    )
      (map-set escrows escrow-id {
        sender: tx-sender,
        recipient: recipient,
        arbiter: arbiter,
        amount-sender: amount-sender,
        currency-sender: currency-sender,
        amount-recipient: amount-recipient,
        currency-recipient: currency-recipient,
        status: status-pending,
        created-at: stacks-block-height,
        timeout-blocks: timeout-blocks,
        funded-at: u0,
        completed-at: u0,
        sender-confirmed: false,
        recipient-confirmed: false,
        price-at-creation: current-price,
        price-at-settlement: u0
      })
      
      (increment-user-escrow-count tx-sender)
      (increment-user-escrow-count recipient)
      (var-set escrow-nonce (+ escrow-id u1))
      (var-set total-escrows-created (+ (var-get total-escrows-created) u1))
      (ok escrow-id)
    )
  )
)

(define-public (fund-escrow (escrow-id uint))
  (let (
    (escrow-data (unwrap! (map-get? escrows escrow-id) err-not-found))
  )
    (try! (check-paused))
    (asserts! (is-eq tx-sender (get sender escrow-data)) err-unauthorized)
    (asserts! (is-eq (get status escrow-data) status-pending) err-invalid-status)
    (asserts! (< stacks-block-height (+ (get created-at escrow-data) (get timeout-blocks escrow-data))) err-expired)
    
    (if (is-eq (get currency-sender escrow-data) "STX")
      (try! (stx-transfer? (get amount-sender escrow-data) tx-sender (as-contract tx-sender)))
      true ;; Token transfer would go here in production
    )
    
    (let (
      (fee (calculate-platform-fee (get amount-sender escrow-data)))
    )
      (map-set escrow-fees escrow-id {
        platform-fee: fee,
        oracle-fee: u0,
        total-fee: fee
      })
      
      (map-set escrows escrow-id (merge escrow-data {
        status: status-funded,
        funded-at: stacks-block-height
      }))
      
      (if (is-eq (get currency-sender escrow-data) "STX")
        (var-set total-volume-stx (+ (var-get total-volume-stx) (get amount-sender escrow-data)))
        true
      )
      
      (ok true)
    )
  )
)

(define-public (confirm-receipt (escrow-id uint))
  (let (
    (escrow-data (unwrap! (map-get? escrows escrow-id) err-not-found))
  )
    (try! (check-paused))
    (asserts! (is-eq tx-sender (get recipient escrow-data)) err-unauthorized)
    (asserts! (is-eq (get status escrow-data) status-funded) err-invalid-status)
    
    (map-set escrows escrow-id (merge escrow-data {
      recipient-confirmed: true
    }))
    
    (ok true)
  )
)

(define-public (release-escrow (escrow-id uint))
  (let (
    (escrow-data (unwrap! (map-get? escrows escrow-id) err-not-found))
    (pair-name (build-pair-name (get currency-sender escrow-data) (get currency-recipient escrow-data)))
  )
    (try! (check-paused))
    (asserts! (is-eq (get status escrow-data) status-funded) err-invalid-status)
    (asserts! (get recipient-confirmed escrow-data) err-unauthorized)
    
    (let (
      (settlement-price (match (map-get? price-feeds pair-name)
        feed-data (get price feed-data)
        u0
      ))
      (fee-data (default-to {platform-fee: u0, oracle-fee: u0, total-fee: u0} (map-get? escrow-fees escrow-id)))
      (amount-after-fee (- (get amount-sender escrow-data) (get total-fee fee-data)))
    )
      (if (is-eq (get currency-sender escrow-data) "STX")
        (begin
          (try! (as-contract (stx-transfer? amount-after-fee tx-sender (get recipient escrow-data))))
          (try! (as-contract (stx-transfer? (get platform-fee fee-data) tx-sender (var-get fee-collector))))
        )
        true ;; Token transfers would go here
      )
      
      (map-set escrows escrow-id (merge escrow-data {
        status: status-completed,
        completed-at: stacks-block-height,
        price-at-settlement: settlement-price
      }))
      
      (ok true)
    )
  )
)

(define-public (dispute-escrow (escrow-id uint) (reason (string-ascii 256)))
  (let (
    (escrow-data (unwrap! (map-get? escrows escrow-id) err-not-found))
  )
    (try! (check-paused))
    (asserts! (is-eq (get status escrow-data) status-funded) err-invalid-status)
    (asserts! (or 
      (is-eq tx-sender (get sender escrow-data))
      (is-eq tx-sender (get recipient escrow-data))
    ) err-unauthorized)
    
    (map-set escrows escrow-id (merge escrow-data {
      status: status-disputed
    }))
    
    (map-set dispute-details escrow-id {
      raised-by: tx-sender,
      raised-at: stacks-block-height,
      reason: reason,
      resolved: false,
      resolution: ""
    })
    
    (ok true)
  )
)

(define-public (resolve-dispute (escrow-id uint) (release-to-recipient bool) (resolution (string-ascii 256)))
  (let (
    (escrow-data (unwrap! (map-get? escrows escrow-id) err-not-found))
    (dispute-data (unwrap! (map-get? dispute-details escrow-id) err-not-found))
  )
    (try! (check-paused))
    (asserts! (is-eq tx-sender (get arbiter escrow-data)) err-unauthorized)
    (asserts! (is-eq (get status escrow-data) status-disputed) err-invalid-status)
    (asserts! (not (get resolved dispute-data)) err-invalid-status)
    
    (let (
      (fee-data (default-to {platform-fee: u0, oracle-fee: u0, total-fee: u0} (map-get? escrow-fees escrow-id)))
      (amount-after-fee (- (get amount-sender escrow-data) (get total-fee fee-data)))
      (transfer-to (if release-to-recipient (get recipient escrow-data) (get sender escrow-data)))
    )
      (if (is-eq (get currency-sender escrow-data) "STX")
        (begin
          (try! (as-contract (stx-transfer? amount-after-fee tx-sender transfer-to)))
          (try! (as-contract (stx-transfer? (get platform-fee fee-data) tx-sender (var-get fee-collector))))
        )
        true
      )
      
      (map-set escrows escrow-id (merge escrow-data {
        status: status-completed,
        completed-at: stacks-block-height
      }))
      
      (map-set dispute-details escrow-id (merge dispute-data {
        resolved: true,
        resolution: resolution
      }))
      
      (ok true)
    )
  )
)

(define-public (refund-escrow (escrow-id uint))
  (let (
    (escrow-data (unwrap! (map-get? escrows escrow-id) err-not-found))
  )
    (try! (check-paused))
    (asserts! (is-eq tx-sender (get sender escrow-data)) err-unauthorized)
    (asserts! (is-eq (get status escrow-data) status-funded) err-invalid-status)
    (asserts! (>= stacks-block-height (+ (get created-at escrow-data) (get timeout-blocks escrow-data))) err-not-expired)
    
    (if (is-eq (get currency-sender escrow-data) "STX")
      (try! (as-contract (stx-transfer? (get amount-sender escrow-data) tx-sender (get sender escrow-data))))
      true
    )
    
    (map-set escrows escrow-id (merge escrow-data {
      status: status-refunded,
      completed-at: stacks-block-height
    }))
    
    (ok true)
  )
)

(define-public (update-price-feed (pair-name (string-ascii 20)) (price uint) (decimals uint))
  (begin
    (asserts! (is-authorized-oracle tx-sender) err-invalid-oracle)
    (asserts! (> price u0) err-invalid-amount)
    
    (map-set price-feeds pair-name {
      price: price,
      updated-at: stacks-block-height,
      updated-by: tx-sender,
      decimals: decimals
    })
    
    (ok true)
  )
)

(define-public (add-oracle (oracle principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set authorized-oracles oracle true)
    (ok true)
  )
)

(define-public (remove-oracle (oracle principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-delete authorized-oracles oracle)
    (ok true)
  )
)

(define-public (toggle-pause)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set contract-paused (not (var-get contract-paused)))
    (ok (var-get contract-paused))
  )
)

(define-public (update-platform-fee (new-fee uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (<= new-fee u500) err-invalid-amount) ;; Max 5%
    (var-set platform-fee-percentage new-fee)
    (ok true)
  )
)

(define-public (update-fee-collector (new-collector principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set fee-collector new-collector)
    (ok true)
  )
)

;; Initialize contract owner as first oracle
(map-set authorized-oracles contract-owner true)

;; title: escrow-core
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

