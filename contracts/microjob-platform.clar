;; Microjob Platform - Decentralized Pay-Per-Task System
;; A trustless platform for microtask management with automatic payment release

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-state (err u103))
(define-constant err-insufficient-payment (err u104))
(define-constant err-deadline-passed (err u105))
(define-constant err-already-exists (err u106))
(define-constant err-invalid-amount (err u107))
(define-constant err-validation-expired (err u108))
(define-constant err-too-early (err u109))
(define-constant err-already-validated (err u110))
(define-constant err-no-dispute (err u111))
(define-constant err-dispute-timeout (err u112))

;; Platform configuration
(define-data-var platform-fee-percentage uint u250) ;; 2.5% (basis points)
(define-data-var platform-fee-balance uint u0)
(define-data-var task-counter uint u0)
(define-data-var dispute-counter uint u0)
(define-data-var arbitrator principal contract-owner)
(define-data-var validation-period uint u259200) ;; 3 days in seconds
(define-data-var dispute-resolution-period uint u604800) ;; 7 days in seconds

;; Task status enum (using string-ascii for clarity)
(define-constant status-open "open")
(define-constant status-accepted "accepted")
(define-constant status-submitted "submitted")
(define-constant status-completed "completed")
(define-constant status-disputed "disputed")
(define-constant status-cancelled "cancelled")

;; Data structures
(define-map tasks
  uint
  {
    employer: principal,
    worker: (optional principal),
    description: (string-utf8 500),
    payment-amount: uint,
    status: (string-ascii 20),
    created-at: uint,
    deadline: uint,
    accepted-at: (optional uint),
    submitted-at: (optional uint),
    submission-proof: (optional (string-utf8 200)),
    validated-at: (optional uint),
    validation-result: (optional bool),
    dispute-id: (optional uint)
  }
)

(define-map disputes
  uint
  {
    task-id: uint,
    raised-by: principal,
    reason: (string-utf8 500),
    raised-at: uint,
    resolved: bool,
    resolution: (optional bool),
    resolved-at: (optional uint),
    resolver: (optional principal)
  }
)

(define-map user-reputation
  principal
  {
    tasks-completed: uint,
    tasks-posted: uint,
    disputes-won: uint,
    disputes-lost: uint,
    total-earned: uint,
    total-paid: uint,
    success-rate: uint ;; Percentage (0-100)
  }
)

(define-map user-balances
  principal
  uint
)

(define-map task-applications
  { task-id: uint, applicant: principal }
  { applied-at: uint, withdrawn: bool }
)

;; Read-only functions
(define-read-only (get-task (task-id uint))
  (map-get? tasks task-id)
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes dispute-id)
)

(define-read-only (get-user-reputation (user principal))
  (default-to
    { tasks-completed: u0, tasks-posted: u0, disputes-won: u0, disputes-lost: u0,
      total-earned: u0, total-paid: u0, success-rate: u0 }
    (map-get? user-reputation user)
  )
)

(define-read-only (get-user-balance (user principal))
  (default-to u0 (map-get? user-balances user))
)

(define-read-only (get-platform-fee-percentage)
  (var-get platform-fee-percentage)
)

(define-read-only (get-platform-fee-balance)
  (var-get platform-fee-balance)
)

(define-read-only (get-task-counter)
  (var-get task-counter)
)

(define-read-only (get-arbitrator)
  (var-get arbitrator)
)

(define-read-only (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-percentage)) u10000)
)

(define-read-only (calculate-worker-payment (amount uint))
  (- amount (calculate-platform-fee amount))
)

;; Private functions
(define-private (update-reputation-on-completion (employer principal) (worker principal) (success bool))
  (let
    (
      (employer-rep (get-user-reputation employer))
      (worker-rep (get-user-reputation worker))
    )
    (if success
      (begin
        (map-set user-reputation employer
          (merge employer-rep { tasks-posted: (+ (get tasks-posted employer-rep) u1) })
        )
        (map-set user-reputation worker
          (merge worker-rep {
            tasks-completed: (+ (get tasks-completed worker-rep) u1),
            success-rate: (calculate-success-rate
              (+ (get tasks-completed worker-rep) u1)
              (+ (get tasks-completed worker-rep) (get disputes-lost worker-rep) u1)
            )
          })
        )
        true
      )
      false
    )
  )
)

(define-private (calculate-success-rate (completed uint) (total uint))
  (if (is-eq total u0)
    u100
    (/ (* completed u100) total)
  )
)

(define-private (increment-balance (user principal) (amount uint))
  (let ((current-balance (get-user-balance user)))
    (map-set user-balances user (+ current-balance amount))
  )
)

(define-private (decrement-balance (user principal) (amount uint))
  (let ((current-balance (get-user-balance user)))
    (if (>= current-balance amount)
      (begin
        (map-set user-balances user (- current-balance amount))
        (ok true)
      )
      (err err-insufficient-payment)
    )
  )
)

;; Public functions

;; Create a new task
(define-public (create-task (description (string-utf8 500)) (payment-amount uint) (duration uint))
  (let
    (
      (task-id (+ (var-get task-counter) u1))
      (current-height stacks-block-height)
      (deadline (+ current-height duration))
      (fee (calculate-platform-fee payment-amount))
      (total-required (+ payment-amount fee))
    )
    (asserts! (> payment-amount u0) err-invalid-amount)
    (asserts! (> duration u0) err-invalid-amount)
    (try! (stx-transfer? total-required tx-sender (as-contract tx-sender)))
    (map-set tasks task-id
      {
        employer: tx-sender,
        worker: none,
        description: description,
        payment-amount: payment-amount,
        status: status-open,
        created-at: current-height,
        deadline: deadline,
        accepted-at: none,
        submitted-at: none,
        submission-proof: none,
        validated-at: none,
        validation-result: none,
        dispute-id: none
      }
    )
    (var-set task-counter task-id)
    (var-set platform-fee-balance (+ (var-get platform-fee-balance) fee))
    (ok task-id)
  )
)

;; Cancel a task before it's accepted
(define-public (cancel-task (task-id uint))
  (let
    (
      (task (unwrap! (map-get? tasks task-id) err-not-found))
    )
    (asserts! (is-eq (get employer task) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status task) status-open) err-invalid-state)
    (try! (as-contract (stx-transfer? (get payment-amount task) tx-sender (get employer task))))
    (map-set tasks task-id (merge task { status: status-cancelled }))
    (ok true)
  )
)

;; Accept a task
(define-public (accept-task (task-id uint))
  (let
    (
      (task (unwrap! (map-get? tasks task-id) err-not-found))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq (get status task) status-open) err-invalid-state)
    (asserts! (< current-height (get deadline task)) err-deadline-passed)
    (asserts! (not (is-eq (get employer task) tx-sender)) err-unauthorized)
    (map-set tasks task-id
      (merge task {
        status: status-accepted,
        worker: (some tx-sender),
        accepted-at: (some current-height)
      })
    )
    (ok true)
  )
)

;; Submit work for validation
(define-public (submit-work (task-id uint) (proof (string-utf8 200)))
  (let
    (
      (task (unwrap! (map-get? tasks task-id) err-not-found))
      (worker (unwrap! (get worker task) err-unauthorized))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq worker tx-sender) err-unauthorized)
    (asserts! (is-eq (get status task) status-accepted) err-invalid-state)
    (asserts! (<= current-height (get deadline task)) err-deadline-passed)
    (map-set tasks task-id
      (merge task {
        status: status-submitted,
        submitted-at: (some current-height),
        submission-proof: (some proof)
      })
    )
    (ok true)
  )
)

;; Validate submitted work
(define-public (validate-work (task-id uint) (approved bool))
  (let
    (
      (task (unwrap! (map-get? tasks task-id) err-not-found))
      (worker (unwrap! (get worker task) err-not-found))
      (submitted-at (unwrap! (get submitted-at task) err-invalid-state))
      (validation-deadline (+ submitted-at (var-get validation-period)))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq (get employer task) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status task) status-submitted) err-invalid-state)
    (asserts! (<= current-height validation-deadline) err-validation-expired)
    
    (if approved
      (begin
        (try! (as-contract (stx-transfer? (get payment-amount task) tx-sender worker)))
        (update-reputation-on-completion (get employer task) worker true)
        (let ((worker-rep (get-user-reputation worker)))
          (map-set user-reputation worker
            (merge worker-rep { total-earned: (+ (get total-earned worker-rep) (get payment-amount task)) })
          )
        )
        (let ((employer-rep (get-user-reputation (get employer task))))
          (map-set user-reputation (get employer task)
            (merge employer-rep { total-paid: (+ (get total-paid employer-rep) (get payment-amount task)) })
          )
        )
      )
      true
    )
    
    (map-set tasks task-id
      (merge task {
        status: (if approved status-completed status-open),
        validated-at: (some current-height),
        validation-result: (some approved),
        worker: (if approved (some worker) none)
      })
    )
    (ok approved)
  )
)

;; Raise a dispute
(define-public (raise-dispute (task-id uint) (reason (string-utf8 500)))
  (let
    (
      (task (unwrap! (map-get? tasks task-id) err-not-found))
      (worker (unwrap! (get worker task) err-unauthorized))
      (validation-result (unwrap! (get validation-result task) err-no-dispute))
      (dispute-id (+ (var-get dispute-counter) u1))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq worker tx-sender) err-unauthorized)
    (asserts! (not validation-result) err-already-validated)
    (asserts! (is-eq (get status task) status-open) err-invalid-state)
    
    (map-set disputes dispute-id
      {
        task-id: task-id,
        raised-by: tx-sender,
        reason: reason,
        raised-at: current-height,
        resolved: false,
        resolution: none,
        resolved-at: none,
        resolver: none
      }
    )
    
    (map-set tasks task-id
      (merge task {
        status: status-disputed,
        dispute-id: (some dispute-id)
      })
    )
    
    (var-set dispute-counter dispute-id)
    (ok dispute-id)
  )
)

;; Resolve a dispute (arbitrator only)
(define-public (resolve-dispute (dispute-id uint) (approve-worker bool))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (task (unwrap! (map-get? tasks (get task-id dispute)) err-not-found))
      (worker (unwrap! (get worker task) err-not-found))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq tx-sender (var-get arbitrator)) err-unauthorized)
    (asserts! (not (get resolved dispute)) err-already-validated)
    (asserts! (is-eq (get status task) status-disputed) err-invalid-state)
    
    (if approve-worker
      (begin
        (try! (as-contract (stx-transfer? (get payment-amount task) tx-sender worker)))
        (update-reputation-on-completion (get employer task) worker true)
        (let ((worker-rep (get-user-reputation worker)))
          (map-set user-reputation worker
            (merge worker-rep {
              disputes-won: (+ (get disputes-won worker-rep) u1),
              total-earned: (+ (get total-earned worker-rep) (get payment-amount task))
            })
          )
        )
      )
      (begin
        (try! (as-contract (stx-transfer? (get payment-amount task) tx-sender (get employer task))))
        (let ((worker-rep (get-user-reputation worker)))
          (map-set user-reputation worker
            (merge worker-rep { disputes-lost: (+ (get disputes-lost worker-rep) u1) })
          )
        )
      )
    )
    
    (map-set disputes dispute-id
      (merge dispute {
        resolved: true,
        resolution: (some approve-worker),
        resolved-at: (some current-height),
        resolver: (some tx-sender)
      })
    )
    
    (map-set tasks (get task-id dispute)
      (merge task { status: (if approve-worker status-completed status-cancelled) })
    )
    
    (ok approve-worker)
  )
)

;; Auto-resolve dispute after timeout (worker favor)
(define-public (auto-resolve-dispute (dispute-id uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (task (unwrap! (map-get? tasks (get task-id dispute)) err-not-found))
      (worker (unwrap! (get worker task) err-not-found))
      (dispute-deadline (+ (get raised-at dispute) (var-get dispute-resolution-period)))
      (current-height stacks-block-height)
    )
    (asserts! (not (get resolved dispute)) err-already-validated)
    (asserts! (> current-height dispute-deadline) err-too-early)
    
    (try! (as-contract (stx-transfer? (get payment-amount task) tx-sender worker)))
    (update-reputation-on-completion (get employer task) worker true)
    
    (let ((worker-rep (get-user-reputation worker)))
      (map-set user-reputation worker
        (merge worker-rep {
          disputes-won: (+ (get disputes-won worker-rep) u1),
          total-earned: (+ (get total-earned worker-rep) (get payment-amount task))
        })
      )
    )
    
    (map-set disputes dispute-id
      (merge dispute {
        resolved: true,
        resolution: (some true),
        resolved-at: (some current-height),
        resolver: none
      })
    )
    
    (map-set tasks (get task-id dispute)
      (merge task { status: status-completed })
    )
    
    (ok true)
  )
)

;; Admin functions

;; Update platform fee percentage
(define-public (update-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee u1000) err-invalid-amount) ;; Max 10%
    (var-set platform-fee-percentage new-fee)
    (ok true)
  )
)

;; Withdraw platform fees
(define-public (withdraw-platform-fees (amount uint))
  (let ((fee-balance (var-get platform-fee-balance)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount fee-balance) err-insufficient-payment)
    (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
    (var-set platform-fee-balance (- fee-balance amount))
    (ok true)
  )
)

;; Set arbitrator
(define-public (set-arbitrator (new-arbitrator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set arbitrator new-arbitrator)
    (ok true)
  )
)

;; Update validation period
(define-public (update-validation-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-period u0) err-invalid-amount)
    (var-set validation-period new-period)
    (ok true)
  )
)

;; Update dispute resolution period
(define-public (update-dispute-resolution-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-period u0) err-invalid-amount)
    (var-set dispute-resolution-period new-period)
    (ok true)
  )
)

;; title: microjob-platform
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

