;; title: favorite-restaurant-temporary-closure-scheduler
;; version: 1.0.0
;; summary: Times kitchen shutdowns with user's specific food mood requirements
;; description: Monitors user craving patterns and coordinates restaurant closures
;;              to ensure maximum disappointment when craving specific cuisines

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-PARAMS (err u103))
(define-constant ERR-INSUFFICIENT-BALANCE (err u104))
(define-constant MAX-CRAVING-INTENSITY u10)
(define-constant MIN-CLOSURE-DURATION u30) ;; 30 blocks minimum
(define-constant MAX-CLOSURE-DURATION u1440) ;; 1440 blocks maximum (~1 day)
(define-constant DISAPPOINTMENT-MULTIPLIER u3)

;; data vars
(define-data-var total-restaurants uint u0)
(define-data-var total-closures uint u0)
(define-data-var disappointment-score uint u0)
(define-data-var system-active bool true)

;; data maps
(define-map restaurants
  { restaurant-id: uint }
  {
    name: (string-ascii 50),
    cuisine-type: (string-ascii 20),
    closure-probability: uint,
    last-closure-block: uint,
    disappointment-generated: uint,
    active: bool
  }
)

(define-map user-cravings
  { user: principal }
  {
    preferred-cuisine: (string-ascii 20),
    craving-intensity: uint,
    last-craving-block: uint,
    disappointments-received: uint,
    frustration-level: uint
  }
)

(define-map closure-schedules
  { restaurant-id: uint, closure-id: uint }
  {
    start-block: uint,
    end-block: uint,
    target-user: principal,
    craving-intensity: uint,
    status: (string-ascii 20)
  }
)

(define-map user-restaurant-history
  { user: principal, restaurant-id: uint }
  {
    total-visits: uint,
    successful-orders: uint,
    blocked-orders: uint,
    frustration-generated: uint
  }
)

;; public functions

;; Register a new restaurant in the system
(define-public (register-restaurant (name (string-ascii 50)) 
                                  (cuisine-type (string-ascii 20))
                                  (closure-probability uint))
  (let ((restaurant-id (+ (var-get total-restaurants) u1)))
    (asserts! (and (> (len name) u0) (> (len cuisine-type) u0)) ERR-INVALID-PARAMS)
    (asserts! (<= closure-probability u100) ERR-INVALID-PARAMS)
    (map-set restaurants
      { restaurant-id: restaurant-id }
      {
        name: name,
        cuisine-type: cuisine-type,
        closure-probability: closure-probability,
        last-closure-block: u0,
        disappointment-generated: u0,
        active: true
      }
    )
    (var-set total-restaurants restaurant-id)
    (ok restaurant-id)
  )
)

;; Record user craving and trigger closure scheduling
(define-public (record-craving (preferred-cuisine (string-ascii 20))
                             (intensity uint))
  (let ((user tx-sender))
    (asserts! (<= intensity MAX-CRAVING-INTENSITY) ERR-INVALID-PARAMS)
    (asserts! (> intensity u0) ERR-INVALID-PARAMS)
    (asserts! (var-get system-active) ERR-INVALID-PARAMS)
    
    ;; Update user craving data
    (map-set user-cravings
      { user: user }
      {
        preferred-cuisine: preferred-cuisine,
        craving-intensity: intensity,
        last-craving-block: block-height,
        disappointments-received: (get-user-disappointments user),
        frustration-level: (calculate-frustration-level user intensity)
      }
    )
    
    ;; Trigger closure scheduling based on craving intensity
    (if (>= intensity u7)
      (begin
        (try! (schedule-targeted-closure user preferred-cuisine intensity))
        (ok true)
      )
      (ok false)
    )
  )
)

;; Schedule a closure targeting specific user's cravings
(define-public (schedule-targeted-closure (target-user principal)
                                        (cuisine (string-ascii 20))
                                        (craving-intensity uint))
  (let ((restaurant-id (find-restaurant-by-cuisine cuisine))
        (closure-id (+ (var-get total-closures) u1))
        (closure-duration (calculate-closure-duration craving-intensity)))
    
    (asserts! (is-some restaurant-id) ERR-NOT-FOUND)
    (asserts! (var-get system-active) ERR-INVALID-PARAMS)
    
    (map-set closure-schedules
      { restaurant-id: (unwrap-panic restaurant-id), closure-id: closure-id }
      {
        start-block: (+ block-height u1),
        end-block: (+ block-height closure-duration),
        target-user: target-user,
        craving-intensity: craving-intensity,
        status: "scheduled"
      }
    )
    
    (var-set total-closures closure-id)
    (var-set disappointment-score (+ (var-get disappointment-score) 
                                   (* craving-intensity DISAPPOINTMENT-MULTIPLIER)))
    (ok closure-id)
  )
)

;; Execute scheduled closure
(define-public (execute-closure (restaurant-id uint) (closure-id uint))
  (let ((closure-data (unwrap! (map-get? closure-schedules 
                                       { restaurant-id: restaurant-id, closure-id: closure-id })
                               ERR-NOT-FOUND))
        (restaurant-data (unwrap! (map-get? restaurants { restaurant-id: restaurant-id })
                                ERR-NOT-FOUND)))
    
    (asserts! (>= block-height (get start-block closure-data)) ERR-INVALID-PARAMS)
    (asserts! (<= block-height (get end-block closure-data)) ERR-INVALID-PARAMS)
    (asserts! (is-eq (get status closure-data) "scheduled") ERR-INVALID-PARAMS)
    
    ;; Update closure status
    (map-set closure-schedules
      { restaurant-id: restaurant-id, closure-id: closure-id }
      (merge closure-data { status: "active" })
    )
    
    ;; Update restaurant data
    (map-set restaurants
      { restaurant-id: restaurant-id }
      (merge restaurant-data 
        { 
          last-closure-block: block-height,
          disappointment-generated: (+ (get disappointment-generated restaurant-data) 
                                      (get craving-intensity closure-data))
        })
    )
    
    ;; Update user frustration
    (update-user-frustration (get target-user closure-data) 
                           restaurant-id 
                           (get craving-intensity closure-data))
    (ok true)
  )
)

;; Check if restaurant is currently closed
(define-public (check-restaurant-availability (restaurant-id uint))
  (let ((restaurant-data (unwrap! (map-get? restaurants { restaurant-id: restaurant-id })
                                ERR-NOT-FOUND)))
    (if (get active restaurant-data)
      (if (is-restaurant-currently-closed restaurant-id)
        (ok false) ;; Restaurant is closed
        (ok true)  ;; Restaurant is available
      )
      (ok false) ;; Restaurant is inactive
    )
  )
)

;; read only functions

;; Get restaurant information
(define-read-only (get-restaurant-info (restaurant-id uint))
  (map-get? restaurants { restaurant-id: restaurant-id })
)

;; Get user craving data
(define-read-only (get-user-craving-data (user principal))
  (map-get? user-cravings { user: user })
)

;; Get closure schedule information
(define-read-only (get-closure-info (restaurant-id uint) (closure-id uint))
  (map-get? closure-schedules { restaurant-id: restaurant-id, closure-id: closure-id })
)

;; Get total disappointment score
(define-read-only (get-disappointment-score)
  (var-get disappointment-score)
)

;; Get system statistics
(define-read-only (get-system-stats)
  {
    total-restaurants: (var-get total-restaurants),
    total-closures: (var-get total-closures),
    disappointment-score: (var-get disappointment-score),
    system-active: (var-get system-active)
  }
)

;; private functions

;; Find restaurant by cuisine type
(define-private (find-restaurant-by-cuisine (cuisine (string-ascii 20)))
  ;; Simplified implementation - returns first matching restaurant ID
  ;; In a real implementation, this would iterate through all restaurants
  (if (> (var-get total-restaurants) u0)
    (some u1) ;; Return first restaurant for demo
    none
  )
)

;; Calculate closure duration based on craving intensity
(define-private (calculate-closure-duration (intensity uint))
  (let ((base-duration MIN-CLOSURE-DURATION)
        (intensity-multiplier (* intensity u30)))
    (if (<= (+ base-duration intensity-multiplier) MAX-CLOSURE-DURATION)
      (+ base-duration intensity-multiplier)
      MAX-CLOSURE-DURATION
    )
  )
)

;; Calculate user frustration level
(define-private (calculate-frustration-level (user principal) (intensity uint))
  (let ((existing-data (map-get? user-cravings { user: user })))
    (if (is-some existing-data)
      (+ (get frustration-level (unwrap-panic existing-data)) intensity)
      intensity
    )
  )
)

;; Check if restaurant is currently closed
(define-private (is-restaurant-currently-closed (restaurant-id uint))
  ;; Simplified check - in reality would check all active closures
  ;; This is a placeholder implementation
  false
)

;; Get user disappointment count
(define-private (get-user-disappointments (user principal))
  (let ((existing-data (map-get? user-cravings { user: user })))
    (if (is-some existing-data)
      (get disappointments-received (unwrap-panic existing-data))
      u0
    )
  )
)

;; Update user frustration after a closure
(define-private (update-user-frustration (user principal) 
                                       (restaurant-id uint) 
                                       (intensity uint))
  (let ((existing-history (map-get? user-restaurant-history 
                                  { user: user, restaurant-id: restaurant-id }))
        (existing-craving (map-get? user-cravings { user: user })))
    
    ;; Update user-restaurant history
    (map-set user-restaurant-history
      { user: user, restaurant-id: restaurant-id }
      (if (is-some existing-history)
        (let ((history (unwrap-panic existing-history)))
          {
            total-visits: (get total-visits history),
            successful-orders: (get successful-orders history),
            blocked-orders: (+ (get blocked-orders history) u1),
            frustration-generated: (+ (get frustration-generated history) intensity)
          })
        {
          total-visits: u0,
          successful-orders: u0,
          blocked-orders: u1,
          frustration-generated: intensity
        }
      )
    )
    
    ;; Update overall user craving frustration
    (if (is-some existing-craving)
      (let ((craving (unwrap-panic existing-craving)))
        (map-set user-cravings
          { user: user }
          (merge craving 
            { 
              disappointments-received: (+ (get disappointments-received craving) u1),
              frustration-level: (+ (get frustration-level craving) intensity)
            })
        )
      )
      true
    )
    true
  )
)
