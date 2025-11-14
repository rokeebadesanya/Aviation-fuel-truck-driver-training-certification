;; title: fuel-truck-trainer
;; version: 1.0.0
;; summary: Aviation fuel truck driver training and certification management system
;; description: Train fueling personnel, conduct competency testing, certify drivers, track qualifications, and ensure safe fuel handling

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-not-found (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-expired (err u105))
(define-constant err-insufficient-score (err u106))
(define-constant err-already-certified (err u107))
(define-constant err-training-incomplete (err u108))

;; Training status types
(define-constant status-enrolled u1)
(define-constant status-in-progress u2)
(define-constant status-completed u3)
(define-constant status-failed u4)

;; Certification status types
(define-constant cert-active u1)
(define-constant cert-expired u2)
(define-constant cert-suspended u3)
(define-constant cert-revoked u4)

;; Data Variables
(define-data-var program-id-nonce uint u0)
(define-data-var test-id-nonce uint u0)
(define-data-var cert-id-nonce uint u0)
(define-data-var incident-id-nonce uint u0)

;; Data Maps

;; Training Programs
(define-map training-programs
  { program-id: uint }
  {
    program-name: (string-ascii 100),
    duration-days: uint,
    passing-score: uint,
    is-active: bool,
    created-at: uint,
    created-by: principal
  }
)

;; Driver Profiles
(define-map driver-profiles
  { driver: principal }
  {
    registered-at: uint,
    total-trainings: uint,
    total-certifications: uint,
    safety-incidents: uint,
    status: uint
  }
)

;; Training Enrollments
(define-map training-enrollments
  { driver: principal, program-id: uint }
  {
    enrolled-at: uint,
    completed-at: uint,
    status: uint,
    progress-percentage: uint
  }
)

;; Competency Tests
(define-map competency-tests
  { test-id: uint }
  {
    driver: principal,
    program-id: uint,
    test-date: uint,
    score: uint,
    passed: bool,
    administered-by: principal
  }
)

;; Certifications
(define-map certifications
  { cert-id: uint }
  {
    driver: principal,
    program-id: uint,
    issue-date: uint,
    expiration-date: uint,
    status: uint,
    issued-by: principal
  }
)

;; Driver Certifications Lookup
(define-map driver-current-cert
  { driver: principal }
  { cert-id: uint }
)

;; Safety Incidents
(define-map safety-incidents
  { incident-id: uint }
  {
    driver: principal,
    incident-date: uint,
    severity: uint,
    description: (string-ascii 500),
    reported-by: principal
  }
)

;; Authorization roles
(define-map authorized-officers
  { officer: principal }
  { role: (string-ascii 50), authorized-at: uint }
)

;; Public Functions

;; Register a new training program
(define-public (register-training-program (program-name (string-ascii 100)) (duration-days uint) (passing-score uint))
  (let
    (
      (new-program-id (+ (var-get program-id-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> duration-days u0) (err u109))
    (asserts! (and (>= passing-score u0) (<= passing-score u100)) (err u110))
    
    (map-set training-programs
      { program-id: new-program-id }
      {
        program-name: program-name,
        duration-days: duration-days,
        passing-score: passing-score,
        is-active: true,
        created-at: block-height,
        created-by: tx-sender
      }
    )
    (var-set program-id-nonce new-program-id)
    (ok new-program-id)
  )
)

;; Register a driver profile
(define-public (register-driver)
  (let
    (
      (existing-profile (map-get? driver-profiles { driver: tx-sender }))
    )
    (asserts! (is-none existing-profile) err-already-exists)
    
    (map-set driver-profiles
      { driver: tx-sender }
      {
        registered-at: block-height,
        total-trainings: u0,
        total-certifications: u0,
        safety-incidents: u0,
        status: status-enrolled
      }
    )
    (ok true)
  )
)

;; Enroll driver in training program
(define-public (enroll-in-training (program-id uint))
  (let
    (
      (program (unwrap! (map-get? training-programs { program-id: program-id }) err-not-found))
      (existing-enrollment (map-get? training-enrollments { driver: tx-sender, program-id: program-id }))
    )
    (asserts! (get is-active program) err-invalid-status)
    (asserts! (is-none existing-enrollment) err-already-exists)
    
    ;; Create driver profile if doesn't exist
    (match (map-get? driver-profiles { driver: tx-sender })
      profile true
      (try! (register-driver))
    )
    
    (map-set training-enrollments
      { driver: tx-sender, program-id: program-id }
      {
        enrolled-at: block-height,
        completed-at: u0,
        status: status-in-progress,
        progress-percentage: u0
      }
    )
    (ok true)
  )
)

;; Complete training
(define-public (complete-training (driver principal) (program-id uint))
  (let
    (
      (enrollment (unwrap! (map-get? training-enrollments { driver: driver, program-id: program-id }) err-not-found))
      (driver-profile (unwrap! (map-get? driver-profiles { driver: driver }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status enrollment) status-in-progress) err-invalid-status)
    
    (map-set training-enrollments
      { driver: driver, program-id: program-id }
      (merge enrollment { completed-at: block-height, status: status-completed, progress-percentage: u100 })
    )
    
    (map-set driver-profiles
      { driver: driver }
      (merge driver-profile { total-trainings: (+ (get total-trainings driver-profile) u1) })
    )
    (ok true)
  )
)

;; Administer competency test
(define-public (administer-test (driver principal) (program-id uint) (score uint))
  (let
    (
      (new-test-id (+ (var-get test-id-nonce) u1))
      (enrollment (unwrap! (map-get? training-enrollments { driver: driver, program-id: program-id }) err-not-found))
      (program (unwrap! (map-get? training-programs { program-id: program-id }) err-not-found))
      (passed (>= score (get passing-score program)))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status enrollment) status-completed) err-training-incomplete)
    (asserts! (<= score u100) (err u111))
    
    (map-set competency-tests
      { test-id: new-test-id }
      {
        driver: driver,
        program-id: program-id,
        test-date: block-height,
        score: score,
        passed: passed,
        administered-by: tx-sender
      }
    )
    (var-set test-id-nonce new-test-id)
    (ok passed)
  )
)

;; Issue certification
(define-public (issue-certification (driver principal) (program-id uint) (validity-period uint))
  (let
    (
      (new-cert-id (+ (var-get cert-id-nonce) u1))
      (enrollment (unwrap! (map-get? training-enrollments { driver: driver, program-id: program-id }) err-not-found))
      (driver-profile (unwrap! (map-get? driver-profiles { driver: driver }) err-not-found))
      (expiration-date (+ block-height validity-period))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status enrollment) status-completed) err-training-incomplete)
    
    (map-set certifications
      { cert-id: new-cert-id }
      {
        driver: driver,
        program-id: program-id,
        issue-date: block-height,
        expiration-date: expiration-date,
        status: cert-active,
        issued-by: tx-sender
      }
    )
    
    (map-set driver-current-cert
      { driver: driver }
      { cert-id: new-cert-id }
    )
    
    (map-set driver-profiles
      { driver: driver }
      (merge driver-profile { total-certifications: (+ (get total-certifications driver-profile) u1) })
    )
    
    (var-set cert-id-nonce new-cert-id)
    (ok new-cert-id)
  )
)

;; Suspend certification
(define-public (suspend-certification (cert-id uint))
  (let
    (
      (cert (unwrap! (map-get? certifications { cert-id: cert-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status cert) cert-active) err-invalid-status)
    
    (map-set certifications
      { cert-id: cert-id }
      (merge cert { status: cert-suspended })
    )
    (ok true)
  )
)

;; Record safety incident
(define-public (record-incident (driver principal) (severity uint) (description (string-ascii 500)))
  (let
    (
      (new-incident-id (+ (var-get incident-id-nonce) u1))
      (driver-profile (unwrap! (map-get? driver-profiles { driver: driver }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (>= severity u1) (<= severity u5)) (err u112))
    
    (map-set safety-incidents
      { incident-id: new-incident-id }
      {
        driver: driver,
        incident-date: block-height,
        severity: severity,
        description: description,
        reported-by: tx-sender
      }
    )
    
    (map-set driver-profiles
      { driver: driver }
      (merge driver-profile { safety-incidents: (+ (get safety-incidents driver-profile) u1) })
    )
    
    (var-set incident-id-nonce new-incident-id)
    (ok new-incident-id)
  )
)

;; Read-only functions

(define-read-only (get-training-program (program-id uint))
  (map-get? training-programs { program-id: program-id })
)

(define-read-only (get-driver-profile (driver principal))
  (map-get? driver-profiles { driver: driver })
)

(define-read-only (get-training-enrollment (driver principal) (program-id uint))
  (map-get? training-enrollments { driver: driver, program-id: program-id })
)

(define-read-only (get-test-result (test-id uint))
  (map-get? competency-tests { test-id: test-id })
)

(define-read-only (get-certification (cert-id uint))
  (map-get? certifications { cert-id: cert-id })
)

(define-read-only (get-driver-current-certification (driver principal))
  (match (map-get? driver-current-cert { driver: driver })
    cert-lookup (map-get? certifications { cert-id: (get cert-id cert-lookup) })
    none
  )
)

(define-read-only (is-certification-valid (cert-id uint))
  (match (map-get? certifications { cert-id: cert-id })
    cert (and 
           (is-eq (get status cert) cert-active)
           (> (get expiration-date cert) block-height)
         )
    false
  )
)

(define-read-only (get-safety-incident (incident-id uint))
  (map-get? safety-incidents { incident-id: incident-id })
)

(define-read-only (get-total-programs)
  (ok (var-get program-id-nonce))
)

(define-read-only (get-total-certifications)
  (ok (var-get cert-id-nonce))
)

