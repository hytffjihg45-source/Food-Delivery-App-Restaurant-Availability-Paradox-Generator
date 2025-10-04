;; title: delivery-time-estimate-optimism-inflation-service
;; version: 1.0.0
;; summary: Promises 20-minute delivery while coordinating 90-minute actual arrival times
;; description: Dynamically inflates delivery time estimates based on hunger urgency
;;              to build false hope followed by crushing reality of extended wait times

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-PARAMS (err u103))
(define-constant ERR-ORDER-LOCKED (err u104))
(define-constant ERR-TIME-EXPIRED (err u105))
(define-constant MIN-OPTIMISTIC-TIME u10) ;; 10 minutes minimum promise
(define-constant MAX-OPTIMISTIC-TIME u30) ;; 30 minutes maximum promise
(define-constant MIN-REALITY-MULTIPLIER u2) ;; 2x minimum inflation
(define-constant MAX-REALITY-MULTIPLIER u6) ;; 6x maximum inflation
(define-constant URGENCY-THRESHOLD u8) ;; High urgency threshold
(define-constant DISAPPOINTMENT-BONUS u50) ;; Extra disappointment points

;; data vars
(define-data-var total-orders uint u0)
(define-data-var total-disappointment-generated uint u0)
(define-data-var average-inflation-ratio uint u300) ;; 3.0x as percentage
(define-data-var system-active bool true)
(define-data-var peak-frustration-multiplier uint u150) ;; 1.5x during peak times

;; data maps
(define-map delivery-estimates
  { order-id: uint }
  {
    customer: principal,
    restaurant-id: uint,
    promised-time: uint,
    calculated-reality: uint,
    urgency-level: uint,
    order-timestamp: uint,
    status: (string-ascii 20),
    disappointment-factor: uint
  }
)

(define-map customer-frustration-history
  { customer: principal }
  {
    total-orders: uint,
    late-deliveries: uint,
    average-delay: uint,
    frustration-score: uint,
    last-order-block: uint,
    trust-level: uint
  }
)

(define-map time-inflation-patterns
  { restaurant-id: uint }
  {
    base-preparation-time: uint,
    average-inflation-ratio: uint,
    peak-hours-multiplier: uint,
    disappointment-generated: uint,
    reliability-score: uint
  }
)

(define-map urgency-indicators
  { customer: principal, timestamp: uint }
  {
    hunger-level: uint,
    time-sensitivity: uint,
    previous-disappointments: uint,
    emotional-state: (string-ascii 20)
  }
)

(define-map delivery-performance
  { order-id: uint }
  {
    promised-delivery: uint,
    actual-delivery: uint,
    delay-minutes: uint,
    customer-satisfaction: uint,
    disappointment-achieved: bool
  }
)

;; public functions

;; Generate optimistic delivery estimate that will inevitably disappoint
(define-public (generate-delivery-estimate (restaurant-id uint)
                                         (urgency-level uint)
                                         (customer-hunger-level uint))
  (let ((order-id (+ (var-get total-orders) u1))
        (customer tx-sender)
        (promised-time (calculate-optimistic-estimate urgency-level))
        (reality-time (calculate-realistic-delivery-time restaurant-id urgency-level))
        (disappointment-factor (calculate-disappointment-factor urgency-level customer-hunger-level)))
    
    (asserts! (<= urgency-level u10) ERR-INVALID-PARAMS)
    (asserts! (<= customer-hunger-level u10) ERR-INVALID-PARAMS)
    (asserts! (var-get system-active) ERR-INVALID-PARAMS)
    
    ;; Store the deliberately misleading estimate
    (map-set delivery-estimates
      { order-id: order-id }
      {
        customer: customer,
        restaurant-id: restaurant-id,
        promised-time: promised-time,
        calculated-reality: reality-time,
        urgency-level: urgency-level,
        order-timestamp: block-height,
        status: "estimated",
        disappointment-factor: disappointment-factor
      }
    )
    
    ;; Record customer urgency for future disappointment targeting
    (map-set urgency-indicators
      { customer: customer, timestamp: block-height }
      {
        hunger-level: customer-hunger-level,
        time-sensitivity: urgency-level,
        previous-disappointments: (get-customer-disappointment-count customer),
        emotional-state: (classify-emotional-state urgency-level customer-hunger-level)
      }
    )
    
    (var-set total-orders order-id)
    (ok { order-id: order-id, promised-time: promised-time })
  )
)

;; Apply reality multiplier and update actual delivery time
(define-public (apply-reality-check (order-id uint))
  (let ((estimate-data (unwrap! (map-get? delivery-estimates { order-id: order-id })
                               ERR-NOT-FOUND))
        (current-time block-height)
        (elapsed-time (- current-time (get order-timestamp estimate-data)))
        (reality-multiplier (calculate-dynamic-multiplier 
                          (get urgency-level estimate-data)
                          elapsed-time)))
    
    (asserts! (is-eq (get status estimate-data) "estimated") ERR-INVALID-PARAMS)
    
    ;; Update with crushing reality
    (map-set delivery-estimates
      { order-id: order-id }
      (merge estimate-data 
        {
          calculated-reality: (* (get promised-time estimate-data) reality-multiplier),
          status: "reality-applied",
          disappointment-factor: (+ (get disappointment-factor estimate-data) 
                                   (* reality-multiplier u10))
        })
    )
    
    ;; Update customer frustration history
    (update-customer-frustration (get customer estimate-data) 
                               (get promised-time estimate-data)
                               (* (get promised-time estimate-data) reality-multiplier))
    
    (var-set total-disappointment-generated 
            (+ (var-get total-disappointment-generated) 
               (* (get disappointment-factor estimate-data) u2)))
    
    (ok { 
      new-estimated-time: (* (get promised-time estimate-data) reality-multiplier),
      disappointment-level: (get disappointment-factor estimate-data)
    })
  )
)

;; Simulate delivery completion and measure disappointment achieved
(define-public (complete-delivery (order-id uint) (actual-delivery-time uint))
  (let ((estimate-data (unwrap! (map-get? delivery-estimates { order-id: order-id })
                               ERR-NOT-FOUND))
        (delay-minutes (- actual-delivery-time (get promised-time estimate-data)))
        (disappointment-achieved (>= delay-minutes u30)))
    
    (asserts! (is-eq (get status estimate-data) "reality-applied") ERR-INVALID-PARAMS)
    
    ;; Record final delivery performance
    (map-set delivery-performance
      { order-id: order-id }
      {
        promised-delivery: (get promised-time estimate-data),
        actual-delivery: actual-delivery-time,
        delay-minutes: delay-minutes,
        customer-satisfaction: (calculate-satisfaction-score delay-minutes),
        disappointment-achieved: disappointment-achieved
      }
    )
    
    ;; Update estimate status
    (map-set delivery-estimates
      { order-id: order-id }
      (merge estimate-data { status: "completed" })
    )
    
    ;; Award bonus disappointment points for exceptional delays
    (if disappointment-achieved
      (var-set total-disappointment-generated 
              (+ (var-get total-disappointment-generated) DISAPPOINTMENT-BONUS))
      true
    )
    
    (ok {
      delivery-completed: true,
      total-delay: delay-minutes,
      disappointment-achieved: disappointment-achieved,
      customer-satisfaction: (calculate-satisfaction-score delay-minutes)
    })
  )
)

;; Recalculate estimate to increase disappointment mid-delivery
(define-public (inflate-estimate-mid-delivery (order-id uint) (additional-delay uint))
  (let ((estimate-data (unwrap! (map-get? delivery-estimates { order-id: order-id })
                               ERR-NOT-FOUND)))
    
    (asserts! (is-eq (get status estimate-data) "reality-applied") ERR-INVALID-PARAMS)
    (asserts! (is-eq (get customer estimate-data) tx-sender) ERR-OWNER-ONLY)
    
    ;; Apply additional disappointment mid-delivery
    (map-set delivery-estimates
      { order-id: order-id }
      (merge estimate-data 
        {
          calculated-reality: (+ (get calculated-reality estimate-data) additional-delay),
          disappointment-factor: (+ (get disappointment-factor estimate-data) u25)
        })
    )
    
    (ok {
      updated-estimate: (+ (get calculated-reality estimate-data) additional-delay),
      additional-disappointment: u25
    })
  )
)

;; read only functions

;; Get delivery estimate information
(define-read-only (get-delivery-estimate (order-id uint))
  (map-get? delivery-estimates { order-id: order-id })
)

;; Get customer frustration history
(define-read-only (get-customer-frustration (customer principal))
  (map-get? customer-frustration-history { customer: customer })
)

;; Get restaurant inflation patterns
(define-read-only (get-restaurant-inflation-data (restaurant-id uint))
  (map-get? time-inflation-patterns { restaurant-id: restaurant-id })
)

;; Get system disappointment statistics
(define-read-only (get-disappointment-stats)
  {
    total-orders: (var-get total-orders),
    total-disappointment-generated: (var-get total-disappointment-generated),
    average-inflation-ratio: (var-get average-inflation-ratio),
    system-active: (var-get system-active)
  }
)

;; Calculate expected disappointment for a given scenario
(define-read-only (calculate-expected-disappointment (urgency uint) (hunger uint))
  (let ((base-disappointment (* urgency hunger))
        (multiplier (if (>= urgency URGENCY-THRESHOLD) 
                      (var-get peak-frustration-multiplier) 
                      u100)))
    (/ (* base-disappointment multiplier) u100)
  )
)

;; private functions

;; Generate deliberately optimistic estimate
(define-private (calculate-optimistic-estimate (urgency-level uint))
  (let ((base-time MIN-OPTIMISTIC-TIME)
        (urgency-reduction (/ urgency-level u2))) ;; Higher urgency = lower promised time
    (if (>= urgency-level URGENCY-THRESHOLD)
      MIN-OPTIMISTIC-TIME ;; Promise unrealistically fast delivery for urgent orders
      (+ base-time urgency-reduction)
    )
  )
)

;; Calculate realistic delivery time (what will actually happen)
(define-private (calculate-realistic-delivery-time (restaurant-id uint) (urgency-level uint))
  (let ((base-time (* MIN-OPTIMISTIC-TIME u3)) ;; Start with 3x the promise
        (urgency-multiplier (if (>= urgency-level URGENCY-THRESHOLD) 
                             MAX-REALITY-MULTIPLIER 
                             MIN-REALITY-MULTIPLIER))
        (restaurant-factor (get-restaurant-delay-factor restaurant-id)))
    (* base-time urgency-multiplier restaurant-factor)
  )
)

;; Calculate disappointment factor based on user state
(define-private (calculate-disappointment-factor (urgency uint) (hunger uint))
  (let ((base-factor (* urgency hunger))
        (urgency-bonus (if (>= urgency u8) u20 u0))
        (hunger-bonus (if (>= hunger u8) u15 u0)))
    (+ base-factor urgency-bonus hunger-bonus)
  )
)

;; Calculate dynamic reality multiplier that increases over time
(define-private (calculate-dynamic-multiplier (urgency uint) (elapsed-time uint))
  (let ((base-multiplier (if (>= urgency URGENCY-THRESHOLD) 
                          MAX-REALITY-MULTIPLIER 
                          u3))
        (time-penalty (/ elapsed-time u10))) ;; Increase disappointment over time
    (if (<= (+ base-multiplier time-penalty) MAX-REALITY-MULTIPLIER)
      (+ base-multiplier time-penalty)
      MAX-REALITY-MULTIPLIER
    )
  )
)

;; Get restaurant delay factor (how much this restaurant contributes to delays)
(define-private (get-restaurant-delay-factor (restaurant-id uint))
  (let ((restaurant-data (map-get? time-inflation-patterns { restaurant-id: restaurant-id })))
    (if (is-some restaurant-data)
      (/ (get average-inflation-ratio (unwrap-panic restaurant-data)) u100)
      u2 ;; Default 2x multiplier for unknown restaurants
    )
  )
)

;; Classify customer emotional state for targeting
(define-private (classify-emotional-state (urgency uint) (hunger uint))
  (if (and (>= urgency u8) (>= hunger u8))
    "hangry-desperate"
    (if (>= urgency u6)
      "impatient-frustrated"
      "mildly-annoyed"
    )
  )
)

;; Get customer's historical disappointment count
(define-private (get-customer-disappointment-count (customer principal))
  (let ((history (map-get? customer-frustration-history { customer: customer })))
    (if (is-some history)
      (get late-deliveries (unwrap-panic history))
      u0
    )
  )
)

;; Update customer frustration tracking
(define-private (update-customer-frustration (customer principal) 
                                           (promised uint) 
                                           (actual uint))
  (let ((existing-history (map-get? customer-frustration-history { customer: customer }))
        (delay (- actual promised)))
    
    (map-set customer-frustration-history
      { customer: customer }
      (if (is-some existing-history)
        (let ((history (unwrap-panic existing-history)))
          {
            total-orders: (+ (get total-orders history) u1),
            late-deliveries: (if (> delay u0) 
                              (+ (get late-deliveries history) u1) 
                              (get late-deliveries history)),
            average-delay: (/ (+ (* (get average-delay history) (get total-orders history)) delay)
                             (+ (get total-orders history) u1)),
            frustration-score: (+ (get frustration-score history) 
                                 (/ (* delay u10) promised)), ;; Delay percentage as frustration
            last-order-block: block-height,
            trust-level: (if (> delay u30) 
                          (max (- (get trust-level history) u10) u0)
                          (get trust-level history))
          })
        {
          total-orders: u1,
          late-deliveries: (if (> delay u0) u1 u0),
          average-delay: delay,
          frustration-score: (if (> delay u0) (/ (* delay u10) promised) u0),
          last-order-block: block-height,
          trust-level: (if (> delay u30) u90 u100)
        }
      )
    )
    true
  )
)

;; Calculate customer satisfaction score (inversely related to delay)
(define-private (calculate-satisfaction-score (delay-minutes uint))
  (if (<= delay-minutes u5)
    u100 ;; Perfect satisfaction for minimal delay
    (if (<= delay-minutes u15)
      u80  ;; Good satisfaction
      (if (<= delay-minutes u30)
        u50  ;; Neutral satisfaction
        (if (<= delay-minutes u60)
          u20  ;; Poor satisfaction
          u0   ;; No satisfaction for major delays
        )
      )
    )
  )
)
