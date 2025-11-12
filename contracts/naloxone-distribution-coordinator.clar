;; Naloxone Distribution Coordinator Contract
;; Manages community naloxone distribution, training, and overdose prevention coordination

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-insufficient-inventory (err u105))
(define-constant err-expired (err u106))
(define-constant err-not-certified (err u107))

;; Data Variables
(define-data-var total-kits-distributed uint u0)
(define-data-var total-trainings-conducted uint u0)
(define-data-var total-lives-saved uint u0)
(define-data-var next-distribution-id uint u1)
(define-data-var next-training-id uint u1)
(define-data-var next-site-id uint u1)

;; Data Maps
(define-map distribution-sites
  { site-id: uint }
  {
    name: (string-ascii 100),
    coordinator: principal,
    location: (string-ascii 200),
    inventory-count: uint,
    kits-dispensed: uint,
    active: bool,
    registration-height: uint
  }
)

(define-map site-coordinators
  { coordinator: principal }
  {
    site-id: uint,
    certified: bool,
    certification-date: uint,
    trainings-conducted: uint
  }
)

(define-map naloxone-distributions
  { distribution-id: uint }
  {
    site-id: uint,
    recipient: principal,
    kit-count: uint,
    distribution-date: uint,
    coordinator: principal,
    notes: (string-ascii 500),
    follow-up-required: bool
  }
)

(define-map training-sessions
  { training-id: uint }
  {
    site-id: uint,
    trainer: principal,
    training-date: uint,
    participants-count: uint,
    certification-issued: bool,
    training-type: (string-ascii 50)
  }
)

(define-map participant-certifications
  { participant: principal }
  {
    certified: bool,
    certification-date: uint,
    training-id: uint,
    expiration-date: uint,
    renewal-required: bool
  }
)

(define-map overdose-reversals
  { reversal-id: uint }
  {
    reporter: principal,
    report-date: uint,
    site-id: uint,
    successful: bool,
    details: (string-ascii 500)
  }
)

(define-map public-health-metrics
  { metric-period: uint }
  {
    total-distributions: uint,
    total-trainings: uint,
    total-reversals: uint,
    active-sites: uint,
    certified-participants: uint
  }
)

;; Private Functions
(define-private (is-site-coordinator (caller principal) (site-id uint))
  (match (map-get? site-coordinators { coordinator: caller })
    coordinator-info (and 
      (is-eq (get site-id coordinator-info) site-id)
      (get certified coordinator-info)
    )
    false
  )
)

(define-private (is-certified-participant (participant principal))
  (match (map-get? participant-certifications { participant: participant })
    cert-info (and
      (get certified cert-info)
      (> (get expiration-date cert-info) block-height)
    )
    false
  )
)

;; Public Functions

;; Register a new distribution site
(define-public (register-distribution-site (name (string-ascii 100)) (location (string-ascii 200)) (initial-inventory uint))
  (let
    (
      (site-id (var-get next-site-id))
      (coordinator tx-sender)
    )
    (asserts! (> (len name) u0) err-invalid-input)
    (asserts! (> (len location) u0) err-invalid-input)
    
    (map-set distribution-sites
      { site-id: site-id }
      {
        name: name,
        coordinator: coordinator,
        location: location,
        inventory-count: initial-inventory,
        kits-dispensed: u0,
        active: true,
        registration-height: block-height
      }
    )
    
    (map-set site-coordinators
      { coordinator: coordinator }
      {
        site-id: site-id,
        certified: true,
        certification-date: block-height,
        trainings-conducted: u0
      }
    )
    
    (var-set next-site-id (+ site-id u1))
    (ok site-id)
  )
)

;; Dispense naloxone kit
(define-public (dispense-naloxone-kit (site-id uint) (recipient principal) (kit-count uint) (notes (string-ascii 500)))
  (let
    (
      (distribution-id (var-get next-distribution-id))
      (site-info (unwrap! (map-get? distribution-sites { site-id: site-id }) err-not-found))
    )
    (asserts! (is-site-coordinator tx-sender site-id) err-unauthorized)
    (asserts! (get active site-info) err-invalid-input)
    (asserts! (>= (get inventory-count site-info) kit-count) err-insufficient-inventory)
    (asserts! (> kit-count u0) err-invalid-input)
    
    ;; Update site inventory
    (map-set distribution-sites
      { site-id: site-id }
      (merge site-info {
        inventory-count: (- (get inventory-count site-info) kit-count),
        kits-dispensed: (+ (get kits-dispensed site-info) kit-count)
      })
    )
    
    ;; Record distribution
    (map-set naloxone-distributions
      { distribution-id: distribution-id }
      {
        site-id: site-id,
        recipient: recipient,
        kit-count: kit-count,
        distribution-date: block-height,
        coordinator: tx-sender,
        notes: notes,
        follow-up-required: false
      }
    )
    
    (var-set next-distribution-id (+ distribution-id u1))
    (var-set total-kits-distributed (+ (var-get total-kits-distributed) kit-count))
    (ok distribution-id)
  )
)

;; Conduct training session
(define-public (conduct-training (site-id uint) (participants-count uint) (training-type (string-ascii 50)))
  (let
    (
      (training-id (var-get next-training-id))
      (coordinator-info (unwrap! (map-get? site-coordinators { coordinator: tx-sender }) err-unauthorized))
    )
    (asserts! (is-site-coordinator tx-sender site-id) err-unauthorized)
    (asserts! (> participants-count u0) err-invalid-input)
    (asserts! (> (len training-type) u0) err-invalid-input)
    
    (map-set training-sessions
      { training-id: training-id }
      {
        site-id: site-id,
        trainer: tx-sender,
        training-date: block-height,
        participants-count: participants-count,
        certification-issued: true,
        training-type: training-type
      }
    )
    
    ;; Update coordinator stats
    (map-set site-coordinators
      { coordinator: tx-sender }
      (merge coordinator-info {
        trainings-conducted: (+ (get trainings-conducted coordinator-info) u1)
      })
    )
    
    (var-set next-training-id (+ training-id u1))
    (var-set total-trainings-conducted (+ (var-get total-trainings-conducted) u1))
    (ok training-id)
  )
)

;; Issue participant certification
(define-public (certify-participant (participant principal) (training-id uint) (expiration-blocks uint))
  (let
    (
      (training-info (unwrap! (map-get? training-sessions { training-id: training-id }) err-not-found))
      (site-id (get site-id training-info))
    )
    (asserts! (is-site-coordinator tx-sender site-id) err-unauthorized)
    (asserts! (> expiration-blocks u0) err-invalid-input)
    
    (map-set participant-certifications
      { participant: participant }
      {
        certified: true,
        certification-date: block-height,
        training-id: training-id,
        expiration-date: (+ block-height expiration-blocks),
        renewal-required: false
      }
    )
    (ok true)
  )
)

;; Report overdose reversal
(define-public (report-overdose-reversal (site-id uint) (successful bool) (details (string-ascii 500)))
  (let
    (
      (reversal-id (var-get total-lives-saved))
    )
    (asserts! (or 
      (is-site-coordinator tx-sender site-id)
      (is-certified-participant tx-sender)
    ) err-unauthorized)
    
    (map-set overdose-reversals
      { reversal-id: reversal-id }
      {
        reporter: tx-sender,
        report-date: block-height,
        site-id: site-id,
        successful: successful,
        details: details
      }
    )
    
    (if successful
      (var-set total-lives-saved (+ (var-get total-lives-saved) u1))
      true
    )
    (ok reversal-id)
  )
)

;; Restock site inventory
(define-public (restock-inventory (site-id uint) (additional-kits uint))
  (let
    (
      (site-info (unwrap! (map-get? distribution-sites { site-id: site-id }) err-not-found))
    )
    (asserts! (is-site-coordinator tx-sender site-id) err-unauthorized)
    (asserts! (> additional-kits u0) err-invalid-input)
    
    (map-set distribution-sites
      { site-id: site-id }
      (merge site-info {
        inventory-count: (+ (get inventory-count site-info) additional-kits)
      })
    )
    (ok true)
  )
)

;; Update site status
(define-public (update-site-status (site-id uint) (active bool))
  (let
    (
      (site-info (unwrap! (map-get? distribution-sites { site-id: site-id }) err-not-found))
    )
    (asserts! (is-site-coordinator tx-sender site-id) err-unauthorized)
    
    (map-set distribution-sites
      { site-id: site-id }
      (merge site-info { active: active })
    )
    (ok true)
  )
)

;; Record public health metrics
(define-public (record-metrics (metric-period uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set public-health-metrics
      { metric-period: metric-period }
      {
        total-distributions: (var-get total-kits-distributed),
        total-trainings: (var-get total-trainings-conducted),
        total-reversals: (var-get total-lives-saved),
        active-sites: (- (var-get next-site-id) u1),
        certified-participants: u0
      }
    )
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-distribution-site (site-id uint))
  (ok (map-get? distribution-sites { site-id: site-id }))
)

(define-read-only (get-coordinator-info (coordinator principal))
  (ok (map-get? site-coordinators { coordinator: coordinator }))
)

(define-read-only (get-distribution-record (distribution-id uint))
  (ok (map-get? naloxone-distributions { distribution-id: distribution-id }))
)

(define-read-only (get-training-session (training-id uint))
  (ok (map-get? training-sessions { training-id: training-id }))
)

(define-read-only (get-participant-certification (participant principal))
  (ok (map-get? participant-certifications { participant: participant }))
)

(define-read-only (get-overdose-reversal (reversal-id uint))
  (ok (map-get? overdose-reversals { reversal-id: reversal-id }))
)

(define-read-only (get-program-stats)
  (ok {
    total-kits-distributed: (var-get total-kits-distributed),
    total-trainings-conducted: (var-get total-trainings-conducted),
    total-lives-saved: (var-get total-lives-saved),
    total-sites: (- (var-get next-site-id) u1)
  })
)

(define-read-only (get-public-health-metrics (metric-period uint))
  (ok (map-get? public-health-metrics { metric-period: metric-period }))
)

(define-read-only (check-certification-status (participant principal))
  (ok (is-certified-participant participant))
)


;; title: naloxone-distribution-coordinator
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

