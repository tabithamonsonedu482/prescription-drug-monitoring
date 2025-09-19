;; monitoring-system.clar
;; Advanced prescription monitoring and abuse detection system
;; Analyzes prescription patterns to identify potential drug abuse

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_ALERT (err u201))
(define-constant ERR_ALERT_NOT_FOUND (err u202))
(define-constant ERR_INVALID_REPORT (err u203))
(define-constant ERR_DUPLICATE_ALERT (err u204))
(define-constant MAX_PRESCRIPTIONS_PER_DAY u5)
(define-constant MAX_OPIOID_MME_THRESHOLD u120) ;; Higher threshold for alerts
(define-constant DOCTOR_SHOPPING_THRESHOLD u3) ;; Different prescribers in short period
(define-constant SUSPICIOUS_REFILL_PATTERN u7) ;; Days between suspicious refills
(define-constant HIGH_RISK_DRUG_COUNT u10) ;; Total controlled substances per month

;; Alert severity levels
(define-constant ALERT_LOW u1)
(define-constant ALERT_MEDIUM u2)
(define-constant ALERT_HIGH u3)
(define-constant ALERT_CRITICAL u4)

;; data maps and vars
(define-map alert-records
  { alert-id: uint }
  {
    patient-hash: (buff 32),
    alert-type: (string-ascii 50),
    severity-level: uint,
    description: (string-ascii 200),
    prescription-ids: (list 10 uint),
    date-created: uint,
    reviewed: bool,
    reviewer-id: (optional principal),
    review-notes: (optional (string-ascii 300)),
    is-active: bool
  }
)

(define-map suspicious-patterns
  { pattern-id: uint }
  {
    patient-hash: (buff 32),
    pattern-type: (string-ascii 30),
    frequency: uint,
    last-occurrence: uint,
    risk-score: uint,
    is-escalated: bool
  }
)

(define-map blacklisted-prescriptions
  { prescription-id: uint }
  {
    reason: (string-ascii 100),
    date-blacklisted: uint,
    blacklisted-by: principal,
    is-permanent: bool
  }
)

(define-map analytics-reports
  { report-id: uint }
  {
    report-type: (string-ascii 30),
    period-start: uint,
    period-end: uint,
    total-alerts: uint,
    critical-alerts: uint,
    resolved-alerts: uint,
    generated-by: principal,
    generated-date: uint,
    report-data: (string-ascii 500)
  }
)

(define-map authorized-reviewers
  { reviewer: principal }
  {
    role: (string-ascii 20),
    permissions: uint,
    is-active: bool,
    last-login: uint
  }
)

(define-map patient-risk-scores
  { patient-hash: (buff 32) }
  {
    current-score: uint,
    last-updated: uint,
    alert-count: uint,
    high-risk-flags: (list 5 (string-ascii 30))
  }
)

(define-data-var next-alert-id uint u1)
(define-data-var next-pattern-id uint u1)
(define-data-var next-report-id uint u1)
(define-data-var monitoring-enabled bool true)
(define-data-var alert-threshold uint u75) ;; Risk score threshold for automatic alerts

;; private functions
(define-private (is-contract-owner (caller principal))
  (is-eq caller CONTRACT_OWNER)
)

(define-private (is-authorized-reviewer (reviewer principal))
  (match (map-get? authorized-reviewers { reviewer: reviewer })
    reviewer-data (get is-active reviewer-data)
    false
  )
)

(define-private (get-current-date)
  stacks-block-height ;; Using block height as timestamp proxy
)

(define-private (calculate-risk-score (patient-hash (buff 32)))
  (let
    (
      (base-score u50)
      (current-patterns (filter-suspicious-patterns patient-hash))
      (alert-multiplier (len current-patterns))
      (calculated-score (+ base-score (* alert-multiplier u15)))
    )
    (if (> calculated-score u100) u100 calculated-score)
  )
)

(define-private (filter-suspicious-patterns (patient-hash (buff 32)))
  ;; Simplified pattern detection - in real implementation would check multiple factors
  (list)
)

(define-private (should-auto-alert (risk-score uint))
  (>= risk-score (var-get alert-threshold))
)

(define-private (determine-severity (risk-score uint))
  (if (>= risk-score u90)
    ALERT_CRITICAL
    (if (>= risk-score u75)
      ALERT_HIGH
      (if (>= risk-score u60)
        ALERT_MEDIUM
        ALERT_LOW
      )
    )
  )
)

;; public functions
(define-public (authorize-reviewer (reviewer principal) (role (string-ascii 20)) (permissions uint))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    (map-set authorized-reviewers
      { reviewer: reviewer }
      {
        role: role,
        permissions: permissions,
        is-active: true,
        last-login: (get-current-date)
      }
    )
    (ok reviewer)
  )
)

(define-public (create-alert
  (patient-hash (buff 32))
  (alert-type (string-ascii 50))
  (description (string-ascii 200))
  (prescription-ids (list 10 uint))
)
  (let
    (
      (alert-id (var-get next-alert-id))
      (current-date (get-current-date))
      (risk-score (calculate-risk-score patient-hash))
      (severity (determine-severity risk-score))
    )
    (asserts! (var-get monitoring-enabled) ERR_UNAUTHORIZED)
    (asserts! (or (is-authorized-reviewer tx-sender) (is-contract-owner tx-sender)) ERR_UNAUTHORIZED)
    
    (map-set alert-records
      { alert-id: alert-id }
      {
        patient-hash: patient-hash,
        alert-type: alert-type,
        severity-level: severity,
        description: description,
        prescription-ids: prescription-ids,
        date-created: current-date,
        reviewed: false,
        reviewer-id: none,
        review-notes: none,
        is-active: true
      }
    )
    
    ;; Update patient risk score
    (unwrap! (update-patient-risk-score patient-hash risk-score) ERR_INVALID_ALERT)
    
    (var-set next-alert-id (+ alert-id u1))
    (ok alert-id)
  )
)

(define-public (review-alert (alert-id uint) (review-notes (string-ascii 300)) (mark-resolved bool))
  (begin
    (asserts! (is-authorized-reviewer tx-sender) ERR_UNAUTHORIZED)
    
    (match (map-get? alert-records { alert-id: alert-id })
      alert-data
      (begin
        (map-set alert-records
          { alert-id: alert-id }
          (merge alert-data {
            reviewed: true,
            reviewer-id: (some tx-sender),
            review-notes: (some review-notes),
            is-active: (not mark-resolved)
          })
        )
        (ok alert-id)
      )
      ERR_ALERT_NOT_FOUND
    )
  )
)

(define-public (blacklist-prescription (prescription-id uint) (reason (string-ascii 100)) (is-permanent bool))
  (begin
    (asserts! (or (is-authorized-reviewer tx-sender) (is-contract-owner tx-sender)) ERR_UNAUTHORIZED)
    
    (map-set blacklisted-prescriptions
      { prescription-id: prescription-id }
      {
        reason: reason,
        date-blacklisted: (get-current-date),
        blacklisted-by: tx-sender,
        is-permanent: is-permanent
      }
    )
    (ok prescription-id)
  )
)

(define-public (detect-doctor-shopping (patient-hash (buff 32)) (prescription-ids (list 10 uint)))
  (let
    (
      (unique-prescribers (len prescription-ids)) ;; Simplified - would check actual prescribers
    )
    (if (>= unique-prescribers DOCTOR_SHOPPING_THRESHOLD)
      (create-alert
        patient-hash
        "Doctor Shopping"
        "Patient visited multiple prescribers in short period"
        prescription-ids
      )
      (ok u0)
    )
  )
)

(define-public (detect-excessive-opioid-use (patient-hash (buff 32)) (daily-mme uint) (prescription-ids (list 10 uint)))
  (begin
    (if (> daily-mme MAX_OPIOID_MME_THRESHOLD)
      (create-alert
        patient-hash
        "Excessive Opioid Use"
        "Patient exceeded daily MME threshold"
        prescription-ids
      )
      (ok u0)
    )
  )
)

(define-public (generate-analytics-report (report-type (string-ascii 30)) (period-start uint) (period-end uint))
  (let
    (
      (report-id (var-get next-report-id))
      (current-date (get-current-date))
      ;; In real implementation, would calculate actual statistics
      (total-alerts u100)
      (critical-alerts u15)
      (resolved-alerts u85)
    )
    (asserts! (or (is-authorized-reviewer tx-sender) (is-contract-owner tx-sender)) ERR_UNAUTHORIZED)
    
    (map-set analytics-reports
      { report-id: report-id }
      {
        report-type: report-type,
        period-start: period-start,
        period-end: period-end,
        total-alerts: total-alerts,
        critical-alerts: critical-alerts,
        resolved-alerts: resolved-alerts,
        generated-by: tx-sender,
        generated-date: current-date,
        report-data: "Detailed analytics data would be here"
      }
    )
    
    (var-set next-report-id (+ report-id u1))
    (ok report-id)
  )
)

(define-private (update-patient-risk-score (patient-hash (buff 32)) (new-score uint))
  (let
    (
      (current-data (default-to { current-score: u50, last-updated: u0, alert-count: u0, high-risk-flags: (list) }
                                 (map-get? patient-risk-scores { patient-hash: patient-hash })))
      (new-alert-count (+ (get alert-count current-data) u1))
    )
    (map-set patient-risk-scores
      { patient-hash: patient-hash }
      {
        current-score: new-score,
        last-updated: (get-current-date),
        alert-count: new-alert-count,
        high-risk-flags: (get high-risk-flags current-data)
      }
    )
    (ok true)
  )
)

;; read-only functions
(define-read-only (get-alert (alert-id uint))
  (map-get? alert-records { alert-id: alert-id })
)

(define-read-only (get-patient-risk-profile (patient-hash (buff 32)))
  (map-get? patient-risk-scores { patient-hash: patient-hash })
)

(define-read-only (is-prescription-blacklisted (prescription-id uint))
  (is-some (map-get? blacklisted-prescriptions { prescription-id: prescription-id }))
)

(define-read-only (get-analytics-report (report-id uint))
  (map-get? analytics-reports { report-id: report-id })
)

(define-read-only (get-active-alerts-count)
  ;; In real implementation, would iterate through alerts
  u42 ;; Placeholder
)

(define-read-only (calculate-patient-risk (patient-hash (buff 32)))
  (calculate-risk-score patient-hash)
)

(define-read-only (get-reviewer-info (reviewer principal))
  (map-get? authorized-reviewers { reviewer: reviewer })
)
