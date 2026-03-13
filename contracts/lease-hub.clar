;; LeaseHub - Blockchain Equipment Leasing Market
;; A comprehensive smart contract for industrial equipment rental and verification

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_EQUIPMENT_NOT_FOUND (err u101))
(define-constant ERR_EQUIPMENT_NOT_AVAILABLE (err u102))
(define-constant ERR_INVALID_LEASE_PERIOD (err u103))
(define-constant ERR_INSUFFICIENT_PAYMENT (err u104))
(define-constant ERR_LEASE_NOT_FOUND (err u105))
(define-constant ERR_LEASE_ALREADY_ACTIVE (err u106))
(define-constant ERR_LEASE_NOT_ACTIVE (err u107))
(define-constant ERR_PAYMENT_FAILED (err u108))
(define-constant ERR_INVALID_EQUIPMENT_DATA (err u109))
(define-constant ERR_EQUIPMENT_ALREADY_EXISTS (err u110))
(define-constant ERR_UNAUTHORIZED_RENTER (err u111))
(define-constant ERR_INVALID_RATING (err u112))

;; Platform constants
(define-constant PLATFORM_FEE_RATE u250) ;; 2.5% in basis points
(define-constant MAX_LEASE_DURATION u365) ;; Maximum lease duration in days
(define-constant MIN_SECURITY_DEPOSIT u10) ;; Minimum 10% security deposit
(define-constant MAX_SECURITY_DEPOSIT u50) ;; Maximum 50% security deposit
(define-constant LATE_PENALTY_RATE u500) ;; 5% per day late penalty

;; Data Variables
(define-data-var next-equipment-id uint u1)
(define-data-var next-lease-id uint u1)
(define-data-var platform-treasury principal CONTRACT_OWNER)

;; Equipment status enumeration
(define-constant STATUS_AVAILABLE "available")
(define-constant STATUS_RENTED "rented")
(define-constant STATUS_MAINTENANCE "maintenance")
(define-constant STATUS_VERIFICATION "verification")

;; Equipment verification levels
(define-constant VERIFICATION_NONE u0)
(define-constant VERIFICATION_BASIC u1)
(define-constant VERIFICATION_PREMIUM u2)
(define-constant VERIFICATION_CERTIFIED u3)

;; Data Maps

;; Equipment registry mapping
(define-map equipment-registry
  { equipment-id: (string-ascii 64) }
  {
    owner: principal,
    name: (string-ascii 128),
    category: (string-ascii 64),
    description: (string-ascii 256),
    daily-rate: uint,
    security-deposit-rate: uint,
    status: (string-ascii 32),
    verification-level: uint,
    total-rentals: uint,
    average-rating: uint,
    created-at: uint,
    last-maintenance: uint
  }
)

;; Lease agreements mapping
(define-map lease-agreements
  { lease-id: uint }
  {
    equipment-id: (string-ascii 64),
    owner: principal,
    renter: principal,
    start-date: uint,
    end-date: uint,
    daily-rate: uint,
    security-deposit: uint,
    total-amount: uint,
    status: (string-ascii 32),
    created-at: uint,
    completed-at: (optional uint)
  }
)

;; Payment records mapping
(define-map payment-records
  { lease-id: uint, payment-id: uint }
  {
    amount: uint,
    payment-type: (string-ascii 32),
    timestamp: uint,
    status: (string-ascii 32)
  }
)

;; User profiles mapping
(define-map user-profiles
  { user: principal }
  {
    total-equipment: uint,
    total-rentals: uint,
    total-earnings: uint,
    total-spent: uint,
    average-rating: uint,
    joined-at: uint,
    verification-status: uint
  }
)

;; Equipment ratings mapping
(define-map equipment-ratings
  { equipment-id: (string-ascii 64), renter: principal }
  {
    rating: uint,
    comment: (string-ascii 256),
    timestamp: uint
  }
)

;; Owner verification mapping
(define-map verified-owners
  { owner: principal }
  {
    verification-level: uint,
    verified-at: uint,
    verifier: principal
  }
)

;; Read-only functions

;; Get equipment details
(define-read-only (get-equipment (equipment-id (string-ascii 64)))
  (map-get? equipment-registry { equipment-id: equipment-id })
)

;; Get lease details
(define-read-only (get-lease (lease-id uint))
  (map-get? lease-agreements { lease-id: lease-id })
)

;; Get user profile
(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles { user: user })
)

;; Check equipment availability
(define-read-only (is-equipment-available (equipment-id (string-ascii 64)))
  (match (map-get? equipment-registry { equipment-id: equipment-id })
    equipment-data (is-eq (get status equipment-data) STATUS_AVAILABLE)
    false
  )
)

;; Calculate total lease cost
(define-read-only (calculate-lease-cost (daily-rate uint) (duration uint) (security-deposit-rate uint))
  (let (
    (rental-cost (* daily-rate duration))
    (security-deposit (/ (* rental-cost security-deposit-rate) u100))
    (platform-fee (/ (* rental-cost PLATFORM_FEE_RATE) u10000))
  )
    {
      rental-cost: rental-cost,
      security-deposit: security-deposit,
      platform-fee: platform-fee,
      total-cost: (+ rental-cost security-deposit platform-fee)
    }
  )
)

;; Get equipment owner
(define-read-only (get-equipment-owner (equipment-id (string-ascii 64)))
  (match (map-get? equipment-registry { equipment-id: equipment-id })
    equipment-data (some (get owner equipment-data))
    none
  )
)

;; Public functions

;; Register new equipment
(define-public (register-equipment 
    (equipment-id (string-ascii 64))
    (name (string-ascii 128))
    (category (string-ascii 64))
    (description (string-ascii 256))
    (daily-rate uint)
    (security-deposit-rate uint)
  )
  (begin
    ;; Validate inputs
    (asserts! (> (len equipment-id) u0) ERR_INVALID_EQUIPMENT_DATA)
    (asserts! (> (len name) u0) ERR_INVALID_EQUIPMENT_DATA)
    (asserts! (> daily-rate u0) ERR_INVALID_EQUIPMENT_DATA)
    (asserts! (and (>= security-deposit-rate MIN_SECURITY_DEPOSIT) 
                   (<= security-deposit-rate MAX_SECURITY_DEPOSIT)) ERR_INVALID_EQUIPMENT_DATA)
    
    ;; Check if equipment already exists
    (asserts! (is-none (map-get? equipment-registry { equipment-id: equipment-id })) ERR_EQUIPMENT_ALREADY_EXISTS)
    
    ;; Register equipment
    (map-set equipment-registry
      { equipment-id: equipment-id }
      {
        owner: tx-sender,
        name: name,
        category: category,
        description: description,
        daily-rate: daily-rate,
        security-deposit-rate: security-deposit-rate,
        status: STATUS_VERIFICATION,
        verification-level: VERIFICATION_NONE,
        total-rentals: u0,
        average-rating: u0,
        created-at: stacks-block-height,
        last-maintenance: stacks-block-height
      }
    )
    
    ;; Update user profile
    (update-user-equipment-count tx-sender)
    
    (ok equipment-id)
  )
)

;; Verify equipment (admin function)
(define-public (verify-equipment (equipment-id (string-ascii 64)) (verification-level uint))
  (begin
    ;; Only contract owner can verify
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    
    ;; Check if equipment exists
    (match (map-get? equipment-registry { equipment-id: equipment-id })
      equipment-data
      (begin
        ;; Update equipment verification and status
        (map-set equipment-registry
          { equipment-id: equipment-id }
          (merge equipment-data {
            verification-level: verification-level,
            status: STATUS_AVAILABLE
          })
        )
        
        ;; Record verification
        (map-set verified-owners
          { owner: (get owner equipment-data) }
          {
            verification-level: verification-level,
            verified-at: stacks-block-height,
            verifier: tx-sender
          }
        )
        
        (ok true)
      )
      ERR_EQUIPMENT_NOT_FOUND
    )
  )
)

;; Create lease agreement
(define-public (create-lease 
    (equipment-id (string-ascii 64))
    (duration uint)
  )
  (let (
    (lease-id (var-get next-lease-id))
  )
    ;; Validate lease duration
    (asserts! (and (> duration u0) (<= duration MAX_LEASE_DURATION)) ERR_INVALID_LEASE_PERIOD)
    
    ;; Check equipment availability
    (match (map-get? equipment-registry { equipment-id: equipment-id })
      equipment-data
      (begin
        ;; Ensure equipment is available
        (asserts! (is-eq (get status equipment-data) STATUS_AVAILABLE) ERR_EQUIPMENT_NOT_AVAILABLE)
        
        ;; Renter cannot lease their own equipment
        (asserts! (not (is-eq tx-sender (get owner equipment-data))) ERR_NOT_AUTHORIZED)
        
        (let (
          (daily-rate (get daily-rate equipment-data))
          (security-deposit-rate (get security-deposit-rate equipment-data))
          (cost-breakdown (calculate-lease-cost daily-rate duration security-deposit-rate))
          (start-date stacks-block-height)
          (end-date (+ start-date duration))
        )
          ;; Create lease agreement
          (map-set lease-agreements
            { lease-id: lease-id }
            {
              equipment-id: equipment-id,
              owner: (get owner equipment-data),
              renter: tx-sender,
              start-date: start-date,
              end-date: end-date,
              daily-rate: daily-rate,
              security-deposit: (get security-deposit cost-breakdown),
              total-amount: (get total-cost cost-breakdown),
              status: "pending-payment",
              created-at: stacks-block-height,
              completed-at: none
            }
          )
          
          ;; Update equipment status
          (map-set equipment-registry
            { equipment-id: equipment-id }
            (merge equipment-data { status: "reserved" })
          )
          
          ;; Increment lease ID counter
          (var-set next-lease-id (+ lease-id u1))
          
          (ok lease-id)
        )
      )
      ERR_EQUIPMENT_NOT_FOUND
    )
  )
)

;; Process lease payment
(define-public (process-payment (lease-id uint))
  (match (map-get? lease-agreements { lease-id: lease-id })
    lease-data
    (begin
      ;; Verify renter authorization
      (asserts! (is-eq tx-sender (get renter lease-data)) ERR_UNAUTHORIZED_RENTER)
      
      ;; Check if lease is pending payment
      (asserts! (is-eq (get status lease-data) "pending-payment") ERR_LEASE_ALREADY_ACTIVE)
      
      ;; Activate lease
      (map-set lease-agreements
        { lease-id: lease-id }
        (merge lease-data { status: "active" })
      )
      
      ;; Update equipment status to rented
      (match (map-get? equipment-registry { equipment-id: (get equipment-id lease-data) })
        equipment-data
        (map-set equipment-registry
          { equipment-id: (get equipment-id lease-data) }
          (merge equipment-data { status: STATUS_RENTED })
        )
        false
      )
      
      ;; Record payment
      (map-set payment-records
        { lease-id: lease-id, payment-id: u1 }
        {
          amount: (get total-amount lease-data),
          payment-type: "lease-payment",
          timestamp: stacks-block-height,
          status: "completed"
        }
      )
      
      (ok true)
    )
    ERR_LEASE_NOT_FOUND
  )
)

;; Complete lease and release payments
(define-public (complete-lease (lease-id uint))
  (match (map-get? lease-agreements { lease-id: lease-id })
    lease-data
    (begin
      ;; Check if lease is active and ended
      (asserts! (is-eq (get status lease-data) "active") ERR_LEASE_NOT_ACTIVE)
      (asserts! (>= stacks-block-height (get end-date lease-data)) ERR_LEASE_NOT_ACTIVE)
      
      ;; Complete lease
      (map-set lease-agreements
        { lease-id: lease-id }
        (merge lease-data { 
          status: "completed",
          completed-at: (some stacks-block-height)
        })
      )
      
      ;; Update equipment status back to available
      (match (map-get? equipment-registry { equipment-id: (get equipment-id lease-data) })
        equipment-data
        (map-set equipment-registry
          { equipment-id: (get equipment-id lease-data) }
          (merge equipment-data { 
            status: STATUS_AVAILABLE,
            total-rentals: (+ (get total-rentals equipment-data) u1)
          })
        )
        false
      )
      
      ;; Update user profiles
      (update-user-rental-stats (get renter lease-data) (get total-amount lease-data))
      (update-user-earnings (get owner lease-data) (get total-amount lease-data))
      
      (ok true)
    )
    ERR_LEASE_NOT_FOUND
  )
)

;; Rate equipment after lease completion
(define-public (rate-equipment 
    (equipment-id (string-ascii 64))
    (rating uint)
    (comment (string-ascii 256))
  )
  (begin
    ;; Validate rating (1-5 stars)
    (asserts! (and (>= rating u1) (<= rating u5)) ERR_INVALID_RATING)
    
    ;; Record rating
    (map-set equipment-ratings
      { equipment-id: equipment-id, renter: tx-sender }
      {
        rating: rating,
        comment: comment,
        timestamp: stacks-block-height
      }
    )
    
    ;; Update equipment average rating (simplified calculation)
    (match (map-get? equipment-registry { equipment-id: equipment-id })
      equipment-data
      (let (
        (current-rating (get average-rating equipment-data))
        (total-rentals (get total-rentals equipment-data))
        (new-average (if (is-eq total-rentals u0)
                        rating
                        (/ (+ (* current-rating total-rentals) rating) (+ total-rentals u1))))
      )
        (map-set equipment-registry
          { equipment-id: equipment-id }
          (merge equipment-data { average-rating: new-average })
        )
      )
      false
    )
    
    (ok true)
  )
)

;; Update equipment status (owner only)
(define-public (update-equipment-status 
    (equipment-id (string-ascii 64))
    (new-status (string-ascii 32))
  )
  (match (map-get? equipment-registry { equipment-id: equipment-id })
    equipment-data
    (begin
      ;; Only owner can update status
      (asserts! (is-eq tx-sender (get owner equipment-data)) ERR_NOT_AUTHORIZED)
      
      ;; Update status
      (map-set equipment-registry
        { equipment-id: equipment-id }
        (merge equipment-data { status: new-status })
      )
      
      (ok true)
    )
    ERR_EQUIPMENT_NOT_FOUND
  )
)

;; Private helper functions

;; Update user equipment count
(define-private (update-user-equipment-count (user principal))
  (match (map-get? user-profiles { user: user })
    profile-data
    (map-set user-profiles
      { user: user }
      (merge profile-data { total-equipment: (+ (get total-equipment profile-data) u1) })
    )
    ;; Create new profile if doesn't exist
    (map-set user-profiles
      { user: user }
      {
        total-equipment: u1,
        total-rentals: u0,
        total-earnings: u0,
        total-spent: u0,
        average-rating: u0,
        joined-at: stacks-block-height,
        verification-status: VERIFICATION_NONE
      }
    )
  )
)

;; Update user rental statistics
(define-private (update-user-rental-stats (user principal) (amount uint))
  (match (map-get? user-profiles { user: user })
    profile-data
    (map-set user-profiles
      { user: user }
      (merge profile-data { 
        total-rentals: (+ (get total-rentals profile-data) u1),
        total-spent: (+ (get total-spent profile-data) amount)
      })
    )
    ;; Create new profile if doesn't exist
    (map-set user-profiles
      { user: user }
      {
        total-equipment: u0,
        total-rentals: u1,
        total-earnings: u0,
        total-spent: amount,
        average-rating: u0,
        joined-at: stacks-block-height,
        verification-status: VERIFICATION_NONE
      }
    )
  )
)

;; Update user earnings
(define-private (update-user-earnings (user principal) (amount uint))
  (match (map-get? user-profiles { user: user })
    profile-data
    (map-set user-profiles
      { user: user }
      (merge profile-data { total-earnings: (+ (get total-earnings profile-data) amount) })
    )
    ;; Create new profile if doesn't exist
    (map-set user-profiles
      { user: user }
      {
        total-equipment: u0,
        total-rentals: u0,
        total-earnings: amount,
        total-spent: u0,
        average-rating: u0,
        joined-at: stacks-block-height,
        verification-status: VERIFICATION_NONE
      }
    )
  )
)

;; title: lease-hub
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

