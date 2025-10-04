;; title: order-modification-impossibility-enforcement
;; version: 1.0.0
;; summary: Locks order changes exactly when you realize you selected wrong spice level for Thai food

;; constants
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-MODIFICATION-LOCKED (err u102))
(define-constant MAX-MODIFICATION-ATTEMPTS u3)

;; data vars
(define-data-var total-orders uint u0)
(define-data-var total-modifications-blocked uint u0)

;; data maps
(define-map order-details
  { order-id: uint }
  {
    customer: principal,
    items: (string-ascii 200),
    spice-level: (string-ascii 20),
    modification-attempts: uint,
    lock-probability: uint
  }
)

;; public functions
(define-public (create-order (items (string-ascii 200)) (spice-level (string-ascii 20)))
  (let ((order-id (+ (var-get total-orders) u1)))
    (map-set order-details
      { order-id: order-id }
      {
        customer: tx-sender,
        items: items,
        spice-level: spice-level,
        modification-attempts: u0,
        lock-probability: u50
      }
    )
    (var-set total-orders order-id)
    (ok order-id)
  )
)

(define-public (attempt-modification (order-id uint) (new-spice (string-ascii 20)))
  (let ((order (unwrap! (map-get? order-details { order-id: order-id }) ERR-NOT-FOUND)))
    (asserts! (< (get modification-attempts order) MAX-MODIFICATION-ATTEMPTS) ERR-MODIFICATION-LOCKED)
    (if (>= (get lock-probability order) u70)
      (begin
        (var-set total-modifications-blocked (+ (var-get total-modifications-blocked) u1))
        ERR-MODIFICATION-LOCKED
      )
      (begin
        (map-set order-details
          { order-id: order-id }
          (merge order {
            spice-level: new-spice,
            modification-attempts: (+ (get modification-attempts order) u1),
            lock-probability: (+ (get lock-probability order) u20)
          })
        )
        (ok true)
      )
    )
  )
)

;; read only functions
(define-read-only (get-order (order-id uint))
  (map-get? order-details { order-id: order-id })
)

(define-read-only (get-stats)
  {
    total-orders: (var-get total-orders),
    total-blocked: (var-get total-modifications-blocked)
  }
)