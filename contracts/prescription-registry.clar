;; prescription-registry.clar
;; Privacy-preserving prescription drug monitoring registry
;; Tracks prescriptions while protecting patient identity through hashing

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_PRESCRIPTION (err u101))
(define-constant ERR_PRESCRIPTION_NOT_FOUND (err u102))
(define-constant ERR_INVALID_PHARMACY (err u103))
(define-constant ERR_INVALID_PRESCRIBER (err u104))
(define-constant ERR_EXCESSIVE_QUANTITY (err u105))
(define-constant ERR_REFILL_TOO_SOON (err u106))
(define-constant ERR_PRESCRIPTION_EXPIRED (err u107))
(define-constant MAX_DAILY_OPIOID_MME u90) ;; Maximum Morphine Milligram Equivalents per day
(define-constant MIN_REFILL_INTERVAL u604800) ;; 7 days in seconds
(define-constant MAX_PRESCRIPTION_VALIDITY u2592000) ;; 30 days in seconds

;; data maps and vars
(define-map prescriptions
  { prescription-id: uint }
  {
    patient-hash: (buff 32),
    prescriber-id: principal,
    pharmacy-id: principal,
    drug-name: (string-ascii 50),
    drug-strength: uint,
    quantity-prescribed: uint,
    quantity-dispensed: uint,
    date-prescribed: uint,
    date-dispensed: uint,
    is-controlled-substance: bool,
    mme-value: uint,
    refills-remaining: uint,
    is-active: bool
  }
)

(define-map authorized-prescribers
  { prescriber: principal }
  {
    license-number: (string-ascii 20),
    specialty: (string-ascii 30),
    is-active: bool,
    last-updated: uint
  }
)

(define-map authorized-pharmacies
  { pharmacy: principal }
  {
    license-number: (string-ascii 20),
    name: (string-ascii 50),
    location: (string-ascii 100),
    is-active: bool,
    last-updated: uint
  }
)

(define-map patient-daily-mme
  { patient-hash: (buff 32), date: uint }
  { total-mme: uint }
)

(define-map patient-prescription-history
  { patient-hash: (buff 32) }
  {
    total-prescriptions: uint,
    last-prescription-date: uint,
    flagged-count: uint
  }
)

(define-data-var next-prescription-id uint u1)
(define-data-var contract-paused bool false)

;; private functions
(define-private (is-contract-owner (caller principal))
  (is-eq caller CONTRACT_OWNER)
)

(define-private (is-authorized-prescriber (prescriber principal))
  (match (map-get? authorized-prescribers { prescriber: prescriber })
    prescriber-data (get is-active prescriber-data)
    false
  )
)

(define-private (is-authorized-pharmacy (pharmacy principal))
  (match (map-get? authorized-pharmacies { pharmacy: pharmacy })
    pharmacy-data (get is-active pharmacy-data)
    false
  )
)

(define-private (get-current-date)
  stacks-block-height ;; Using block height as timestamp proxy
)

(define-private (calculate-days-between (date1 uint) (date2 uint))
  (/ (if (> date2 date1) (- date2 date1) (- date1 date2)) u144) ;; Assuming ~144 blocks per day
)

(define-private (is-refill-allowed (prescription-id uint))
  (match (map-get? prescriptions { prescription-id: prescription-id })
    prescription-data
    (let
      (
        (current-time (get-current-date))
        (last-dispensed (get date-dispensed prescription-data))
        (time-diff (- current-time last-dispensed))
      )
      (and
        (get is-active prescription-data)
        (> (get refills-remaining prescription-data) u0)
        (>= time-diff MIN_REFILL_INTERVAL)
        (<= (- current-time (get date-prescribed prescription-data)) MAX_PRESCRIPTION_VALIDITY)
      )
    )
    false
  )
)

(define-private (update-patient-mme (patient-hash (buff 32)) (date uint) (mme-to-add uint))
  (let
    (
      (current-mme (default-to u0 (get total-mme (map-get? patient-daily-mme { patient-hash: patient-hash, date: date }))))
      (new-total (+ current-mme mme-to-add))
    )
    (map-set patient-daily-mme
      { patient-hash: patient-hash, date: date }
      { total-mme: new-total }
    )
    (ok new-total)
  )
)

;; public functions
(define-public (register-prescriber (prescriber principal) (license-number (string-ascii 20)) (specialty (string-ascii 30)))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    (map-set authorized-prescribers
      { prescriber: prescriber }
      {
        license-number: license-number,
        specialty: specialty,
        is-active: true,
        last-updated: (get-current-date)
      }
    )
    (ok prescriber)
  )
)

(define-public (register-pharmacy (pharmacy principal) (license-number (string-ascii 20)) (name (string-ascii 50)) (location (string-ascii 100)))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    (map-set authorized-pharmacies
      { pharmacy: pharmacy }
      {
        license-number: license-number,
        name: name,
        location: location,
        is-active: true,
        last-updated: (get-current-date)
      }
    )
    (ok pharmacy)
  )
)

(define-public (create-prescription
  (patient-hash (buff 32))
  (drug-name (string-ascii 50))
  (drug-strength uint)
  (quantity uint)
  (is-controlled bool)
  (mme-value uint)
  (refills uint)
)
  (let
    (
      (prescription-id (var-get next-prescription-id))
      (current-date (get-current-date))
    )
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (is-authorized-prescriber tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> quantity u0) ERR_INVALID_PRESCRIPTION)
    (asserts! (<= refills u5) ERR_INVALID_PRESCRIPTION) ;; Max 5 refills
    
    (map-set prescriptions
      { prescription-id: prescription-id }
      {
        patient-hash: patient-hash,
        prescriber-id: tx-sender,
        pharmacy-id: CONTRACT_OWNER, ;; Will be updated when dispensed
        drug-name: drug-name,
        drug-strength: drug-strength,
        quantity-prescribed: quantity,
        quantity-dispensed: u0,
        date-prescribed: current-date,
        date-dispensed: u0,
        is-controlled-substance: is-controlled,
        mme-value: mme-value,
        refills-remaining: refills,
        is-active: true
      }
    )
    
    (var-set next-prescription-id (+ prescription-id u1))
    (ok prescription-id)
  )
)

(define-public (dispense-prescription (prescription-id uint) (quantity-to-dispense uint))
  (let
    (
      (current-date (get-current-date))
    )
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (is-authorized-pharmacy tx-sender) ERR_UNAUTHORIZED)
    
    (match (map-get? prescriptions { prescription-id: prescription-id })
      prescription-data
      (let
        (
          (remaining-quantity (- (get quantity-prescribed prescription-data) (get quantity-dispensed prescription-data)))
          (patient-hash (get patient-hash prescription-data))
          (mme-for-dispensed (* (get mme-value prescription-data) quantity-to-dispense))
        )
        (asserts! (get is-active prescription-data) ERR_PRESCRIPTION_EXPIRED)
        (asserts! (<= quantity-to-dispense remaining-quantity) ERR_EXCESSIVE_QUANTITY)
        (asserts! (<= (- current-date (get date-prescribed prescription-data)) MAX_PRESCRIPTION_VALIDITY) ERR_PRESCRIPTION_EXPIRED)
        
        ;; Check daily MME limit for controlled substances
        (if (get is-controlled-substance prescription-data)
          (begin
            (let
              (
                (current-daily-mme (default-to u0 (get total-mme (map-get? patient-daily-mme { patient-hash: patient-hash, date: current-date }))))
              )
              (asserts! (<= (+ current-daily-mme mme-for-dispensed) MAX_DAILY_OPIOID_MME) ERR_EXCESSIVE_QUANTITY)
              (unwrap! (update-patient-mme patient-hash current-date mme-for-dispensed) ERR_EXCESSIVE_QUANTITY)
            )
            true
          )
          true
        )
        
        ;; Update prescription record
        (map-set prescriptions
          { prescription-id: prescription-id }
          (merge prescription-data {
            pharmacy-id: tx-sender,
            quantity-dispensed: (+ (get quantity-dispensed prescription-data) quantity-to-dispense),
            date-dispensed: current-date,
            refills-remaining: (if (is-eq (+ (get quantity-dispensed prescription-data) quantity-to-dispense) (get quantity-prescribed prescription-data))
              (- (get refills-remaining prescription-data) u1)
              (get refills-remaining prescription-data)
            )
          })
        )
        
        ;; Update patient history
        (let
          (
            (current-history (default-to { total-prescriptions: u0, last-prescription-date: u0, flagged-count: u0 }
                                         (map-get? patient-prescription-history { patient-hash: patient-hash })))
          )
          (map-set patient-prescription-history
            { patient-hash: patient-hash }
            {
              total-prescriptions: (+ (get total-prescriptions current-history) u1),
              last-prescription-date: current-date,
              flagged-count: (get flagged-count current-history)
            }
          )
        )
        
        (ok prescription-id)
      )
      ERR_PRESCRIPTION_NOT_FOUND
    )
  )
)

;; read-only functions
(define-read-only (get-prescription (prescription-id uint))
  (map-get? prescriptions { prescription-id: prescription-id })
)

(define-read-only (get-patient-daily-mme (patient-hash (buff 32)) (date uint))
  (default-to u0 (get total-mme (map-get? patient-daily-mme { patient-hash: patient-hash, date: date })))
)

(define-read-only (get-patient-history (patient-hash (buff 32)))
  (map-get? patient-prescription-history { patient-hash: patient-hash })
)

(define-read-only (is-prescription-refillable (prescription-id uint))
  (is-refill-allowed prescription-id)
)

(define-read-only (get-prescriber-info (prescriber principal))
  (map-get? authorized-prescribers { prescriber: prescriber })
)

(define-read-only (get-pharmacy-info (pharmacy principal))
  (map-get? authorized-pharmacies { pharmacy: pharmacy })
)
