;; title: nutrition-tracker
;; version: 1.0.0
;; summary: A decentralized nutrition and meal tracking smart contract
;; description: Records user meals, tracks nutritional intake, manages health goals,
;;              and monitors progress while maintaining privacy and user data ownership.

;; constants
;;
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-data (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-goal-not-active (err u105))

;; Goal types
(define-constant goal-type-weight-loss u1)
(define-constant goal-type-muscle-gain u2)
(define-constant goal-type-maintenance u3)
(define-constant goal-type-general-health u4)

;; data vars
;;
(define-data-var meal-id-nonce uint u0)
(define-data-var goal-id-nonce uint u0)
(define-data-var total-users uint u0)

;; data maps
;;

;; User profile storage
(define-map user-profiles
  principal
  {
    registered-at: uint,
    total-meals: uint,
    total-goals: uint,
    active: bool
  }
)

;; Meal records - stores individual meal entries
(define-map meals
  uint
  {
    user: principal,
    meal-name: (string-ascii 100),
    timestamp: uint,
    calories: uint,
    protein-grams: uint,
    carbs-grams: uint,
    fat-grams: uint,
    fiber-grams: uint,
    meal-type: (string-ascii 20)
  }
)

;; User meal index - maps user to their meal IDs
(define-map user-meal-index
  { user: principal, index: uint }
  uint
)

;; Daily nutritional summaries
(define-map daily-nutrition
  { user: principal, date: uint }
  {
    total-calories: uint,
    total-protein: uint,
    total-carbs: uint,
    total-fat: uint,
    total-fiber: uint,
    meal-count: uint
  }
)

;; Health goals
(define-map health-goals
  uint
  {
    user: principal,
    goal-type: uint,
    target-calories: uint,
    target-protein: uint,
    target-weight: uint,
    start-date: uint,
    end-date: uint,
    active: bool,
    description: (string-ascii 200)
  }
)

;; User goal index
(define-map user-goal-index
  { user: principal, index: uint }
  uint
)

;; Goal progress tracking
(define-map goal-progress
  { goal-id: uint, week: uint }
  {
    avg-calories: uint,
    avg-protein: uint,
    weight-recorded: uint,
    days-tracked: uint,
    milestone-reached: bool
  }
)

;; User statistics
(define-map user-stats
  principal
  {
    current-weight: uint,
    height-cm: uint,
    age: uint,
    total-days-tracked: uint,
    longest-streak: uint,
    current-streak: uint,
    last-logged-date: uint
  }
)

;; public functions
;;

;; Register a new user profile
(define-public (register-user (weight uint) (height uint) (age uint))
  (let
    (
      (user tx-sender)
      (current-time stacks-block-height)
    )
    (asserts! (is-none (map-get? user-profiles user)) err-already-exists)
    (asserts! (and (> weight u0) (> height u0) (> age u0)) err-invalid-data)
    
    (map-set user-profiles user {
      registered-at: current-time,
      total-meals: u0,
      total-goals: u0,
      active: true
    })
    
    (map-set user-stats user {
      current-weight: weight,
      height-cm: height,
      age: age,
      total-days-tracked: u0,
      longest-streak: u0,
      current-streak: u0,
      last-logged-date: u0
    })
    
    (var-set total-users (+ (var-get total-users) u1))
    (ok true)
  )
)

;; Log a meal entry
(define-public (log-meal 
    (meal-name (string-ascii 100))
    (calories uint)
    (protein uint)
    (carbs uint)
    (fat uint)
    (fiber uint)
    (meal-type (string-ascii 20))
  )
  (let
    (
      (user tx-sender)
      (meal-id (var-get meal-id-nonce))
      (current-time stacks-block-height)
      (date-key (/ current-time u144)) ;; Approximate daily blocks
      (profile (unwrap! (map-get? user-profiles user) err-not-found))
      (user-meal-count (get total-meals profile))
    )
    (asserts! (> calories u0) err-invalid-data)
    (asserts! (> (len meal-name) u0) err-invalid-data)
    
    ;; Store meal record
    (map-set meals meal-id {
      user: user,
      meal-name: meal-name,
      timestamp: current-time,
      calories: calories,
      protein-grams: protein,
      carbs-grams: carbs,
      fat-grams: fat,
      fiber-grams: fiber,
      meal-type: meal-type
    })
    
    ;; Index the meal for the user
    (map-set user-meal-index { user: user, index: user-meal-count } meal-id)
    
    ;; Update user profile
    (map-set user-profiles user (merge profile { total-meals: (+ user-meal-count u1) }))
    
    ;; Update daily nutrition totals
    (update-daily-nutrition user date-key calories protein carbs fat fiber)
    
    ;; Update streaks
    (update-user-streak user date-key)
    
    (var-set meal-id-nonce (+ meal-id u1))
    (ok meal-id)
  )
)

;; Create a health goal
(define-public (create-health-goal
    (goal-type uint)
    (target-calories uint)
    (target-protein uint)
    (target-weight uint)
    (duration-days uint)
    (description (string-ascii 200))
  )
  (let
    (
      (user tx-sender)
      (goal-id (var-get goal-id-nonce))
      (current-time stacks-block-height)
      (end-time (+ current-time (* duration-days u144)))
      (profile (unwrap! (map-get? user-profiles user) err-not-found))
      (user-goal-count (get total-goals profile))
    )
    (asserts! (or (is-eq goal-type goal-type-weight-loss)
                  (or (is-eq goal-type goal-type-muscle-gain)
                      (or (is-eq goal-type goal-type-maintenance)
                          (is-eq goal-type goal-type-general-health))))
              err-invalid-data)
    (asserts! (and (> target-calories u0) (> duration-days u0)) err-invalid-data)
    
    (map-set health-goals goal-id {
      user: user,
      goal-type: goal-type,
      target-calories: target-calories,
      target-protein: target-protein,
      target-weight: target-weight,
      start-date: current-time,
      end-date: end-time,
      active: true,
      description: description
    })
    
    (map-set user-goal-index { user: user, index: user-goal-count } goal-id)
    (map-set user-profiles user (merge profile { total-goals: (+ user-goal-count u1) }))
    
    (var-set goal-id-nonce (+ goal-id u1))
    (ok goal-id)
  )
)

;; Update goal progress for a specific week
(define-public (record-goal-progress
    (goal-id uint)
    (week uint)
    (avg-calories uint)
    (avg-protein uint)
    (weight uint)
    (days-tracked uint)
  )
  (let
    (
      (user tx-sender)
      (goal (unwrap! (map-get? health-goals goal-id) err-not-found))
    )
    (asserts! (is-eq (get user goal) user) err-unauthorized)
    (asserts! (get active goal) err-goal-not-active)
    
    (map-set goal-progress { goal-id: goal-id, week: week } {
      avg-calories: avg-calories,
      avg-protein: avg-protein,
      weight-recorded: weight,
      days-tracked: days-tracked,
      milestone-reached: (>= days-tracked u7)
    })
    
    (ok true)
  )
)

;; Deactivate a goal
(define-public (complete-goal (goal-id uint))
  (let
    (
      (user tx-sender)
      (goal (unwrap! (map-get? health-goals goal-id) err-not-found))
    )
    (asserts! (is-eq (get user goal) user) err-unauthorized)
    (map-set health-goals goal-id (merge goal { active: false }))
    (ok true)
  )
)

;; Update user weight
(define-public (update-weight (new-weight uint))
  (let
    (
      (user tx-sender)
      (stats (unwrap! (map-get? user-stats user) err-not-found))
    )
    (asserts! (> new-weight u0) err-invalid-data)
    (map-set user-stats user (merge stats { current-weight: new-weight }))
    (ok true)
  )
)

;; read only functions
;;

;; Get user profile
(define-read-only (get-user-profile (user principal))
  (ok (map-get? user-profiles user))
)

;; Get user statistics
(define-read-only (get-user-stats (user principal))
  (ok (map-get? user-stats user))
)

;; Get meal by ID
(define-read-only (get-meal (meal-id uint))
  (ok (map-get? meals meal-id))
)

;; Get user meal by index
(define-read-only (get-user-meal (user principal) (index uint))
  (let
    (
      (meal-id (map-get? user-meal-index { user: user, index: index }))
    )
    (match meal-id
      id (ok (map-get? meals id))
      (ok none)
    )
  )
)

;; Get daily nutrition summary
(define-read-only (get-daily-nutrition (user principal) (date uint))
  (ok (map-get? daily-nutrition { user: user, date: date }))
)

;; Get health goal by ID
(define-read-only (get-health-goal (goal-id uint))
  (ok (map-get? health-goals goal-id))
)

;; Get user goal by index
(define-read-only (get-user-goal (user principal) (index uint))
  (let
    (
      (goal-id (map-get? user-goal-index { user: user, index: index }))
    )
    (match goal-id
      id (ok (map-get? health-goals id))
      (ok none)
    )
  )
)

;; Get goal progress
(define-read-only (get-goal-progress (goal-id uint) (week uint))
  (ok (map-get? goal-progress { goal-id: goal-id, week: week }))
)

;; Get total number of registered users
(define-read-only (get-total-users)
  (ok (var-get total-users))
)

;; Get current meal ID nonce
(define-read-only (get-meal-count)
  (ok (var-get meal-id-nonce))
)

;; Get current goal ID nonce
(define-read-only (get-goal-count)
  (ok (var-get goal-id-nonce))
)

;; Calculate BMI (Body Mass Index)
(define-read-only (calculate-bmi (user principal))
  (let
    (
      (stats (unwrap! (map-get? user-stats user) err-not-found))
      (weight (get current-weight stats))
      (height (get height-cm stats))
      (height-m-squared (/ (* height height) u10000))
    )
    (ok (/ weight height-m-squared))
  )
)

;; private functions
;;

;; Update daily nutrition totals
(define-private (update-daily-nutrition 
    (user principal) 
    (date uint) 
    (calories uint) 
    (protein uint) 
    (carbs uint) 
    (fat uint)
    (fiber uint)
  )
  (let
    (
      (existing (default-to 
        { total-calories: u0, total-protein: u0, total-carbs: u0, 
          total-fat: u0, total-fiber: u0, meal-count: u0 }
        (map-get? daily-nutrition { user: user, date: date })
      ))
    )
    (begin
      (map-set daily-nutrition { user: user, date: date } {
        total-calories: (+ (get total-calories existing) calories),
        total-protein: (+ (get total-protein existing) protein),
        total-carbs: (+ (get total-carbs existing) carbs),
        total-fat: (+ (get total-fat existing) fat),
        total-fiber: (+ (get total-fiber existing) fiber),
        meal-count: (+ (get meal-count existing) u1)
      })
      true
    )
  )
)

;; Update user tracking streak
(define-private (update-user-streak (user principal) (date uint))
  (match (map-get? user-stats user)
    stats
    (let
      (
        (last-date (get last-logged-date stats))
        (current-streak (get current-streak stats))
        (longest-streak (get longest-streak stats))
        (new-streak (if (or (is-eq last-date u0) (is-eq (- date last-date) u1))
                      (+ current-streak u1)
                      u1))
        (new-longest (if (> new-streak longest-streak) new-streak longest-streak))
      )
      (begin
        (map-set user-stats user (merge stats {
          current-streak: new-streak,
          longest-streak: new-longest,
          last-logged-date: date,
          total-days-tracked: (if (not (is-eq last-date date))
                                (+ (get total-days-tracked stats) u1)
                                (get total-days-tracked stats))
        }))
        true
      )
    )
    false
  )
)

