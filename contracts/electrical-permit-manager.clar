;; Electrical Permit Manager Smart Contract
;; Manages electrical permit applications, inspection scheduling, and code violation tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-input (err u105))
(define-constant err-permit-not-approved (err u106))
(define-constant err-inspection-not-found (err u107))
(define-constant err-violation-not-found (err u108))

;; Data Variables
(define-data-var permit-nonce uint u0)
(define-data-var inspection-nonce uint u0)
(define-data-var violation-nonce uint u0)

;; Permit status constants
(define-constant status-pending u0)
(define-constant status-approved u1)
(define-constant status-rejected u2)
(define-constant status-expired u3)

;; Inspection status constants
(define-constant inspection-scheduled u0)
(define-constant inspection-passed u1)
(define-constant inspection-failed u2)
(define-constant inspection-cancelled u3)

;; Violation severity constants
(define-constant severity-minor u0)
(define-constant severity-major u1)
(define-constant severity-critical u2)

;; Violation status constants
(define-constant violation-open u0)
(define-constant violation-in-progress u1)
(define-constant violation-resolved u2)

;; Data Maps

;; Permit Application Storage
(define-map permits
  { permit-id: uint }
  {
    contractor: principal,
    property-address: (string-ascii 256),
    work-description: (string-ascii 512),
    estimated-cost: uint,
    application-date: uint,
    status: uint,
    approved-by: (optional principal),
    approval-date: (optional uint),
    permit-fee: uint,
    fee-paid: bool,
    expiration-date: (optional uint)
  }
)

;; Inspection Records
(define-map inspections
  { inspection-id: uint }
  {
    permit-id: uint,
    inspector: principal,
    scheduled-date: uint,
    actual-date: (optional uint),
    status: uint,
    notes: (string-ascii 512),
    nec-codes-checked: (list 10 (string-ascii 20)),
    passed: bool
  }
)

;; Code Violation Tracking
(define-map violations
  { violation-id: uint }
  {
    inspection-id: uint,
    permit-id: uint,
    nec-code: (string-ascii 50),
    description: (string-ascii 512),
    severity: uint,
    status: uint,
    reported-date: uint,
    corrected-date: (optional uint),
    verified-by: (optional principal)
  }
)

;; Contractor Permits Index
(define-map contractor-permits
  { contractor: principal }
  { permit-ids: (list 100 uint) }
)

;; Inspector Assignments
(define-map inspector-assignments
  { inspector: principal }
  { inspection-ids: (list 100 uint) }
)

;; Permit Inspections Index
(define-map permit-inspections
  { permit-id: uint }
  { inspection-ids: (list 20 uint) }
)

;; Permit Violations Index
(define-map permit-violations
  { permit-id: uint }
  { violation-ids: (list 50 uint) }
)

;; Read-only functions

(define-read-only (get-permit (permit-id uint))
  (map-get? permits { permit-id: permit-id })
)

(define-read-only (get-inspection (inspection-id uint))
  (map-get? inspections { inspection-id: inspection-id })
)

(define-read-only (get-violation (violation-id uint))
  (map-get? violations { violation-id: violation-id })
)

(define-read-only (get-contractor-permits (contractor principal))
  (default-to 
    { permit-ids: (list) }
    (map-get? contractor-permits { contractor: contractor })
  )
)

(define-read-only (get-inspector-assignments (inspector principal))
  (default-to
    { inspection-ids: (list) }
    (map-get? inspector-assignments { inspector: inspector })
  )
)

(define-read-only (get-permit-inspections (permit-id uint))
  (default-to
    { inspection-ids: (list) }
    (map-get? permit-inspections { permit-id: permit-id })
  )
)

(define-read-only (get-permit-violations (permit-id uint))
  (default-to
    { violation-ids: (list) }
    (map-get? permit-violations { permit-id: permit-id })
  )
)

(define-read-only (get-permit-nonce)
  (var-get permit-nonce)
)

(define-read-only (get-inspection-nonce)
  (var-get inspection-nonce)
)

(define-read-only (get-violation-nonce)
  (var-get violation-nonce)
)

;; Public functions

;; Submit a new permit application
(define-public (submit-permit-application 
  (property-address (string-ascii 256))
  (work-description (string-ascii 512))
  (estimated-cost uint)
  (permit-fee uint))
  (let
    (
      (new-permit-id (+ (var-get permit-nonce) u1))
      (current-permits (get permit-ids (get-contractor-permits tx-sender)))
    )
    (asserts! (> estimated-cost u0) err-invalid-input)
    (asserts! (> permit-fee u0) err-invalid-input)
    
    ;; Create permit record
    (map-set permits
      { permit-id: new-permit-id }
      {
        contractor: tx-sender,
        property-address: property-address,
        work-description: work-description,
        estimated-cost: estimated-cost,
        application-date: stacks-block-height,
        status: status-pending,
        approved-by: none,
        approval-date: none,
        permit-fee: permit-fee,
        fee-paid: false,
        expiration-date: none
      }
    )
    
    ;; Update contractor permits index
    (map-set contractor-permits
      { contractor: tx-sender }
      { permit-ids: (unwrap! (as-max-len? (append current-permits new-permit-id) u100) err-invalid-input) }
    )
    
    (var-set permit-nonce new-permit-id)
    (ok new-permit-id)
  )
)

;; Approve a permit application (owner only)
(define-public (approve-permit (permit-id uint) (expiration-blocks uint))
  (let
    (
      (permit (unwrap! (get-permit permit-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status permit) status-pending) err-invalid-status)
    
    (map-set permits
      { permit-id: permit-id }
      (merge permit {
        status: status-approved,
        approved-by: (some tx-sender),
        approval-date: (some stacks-block-height),
        expiration-date: (some (+ stacks-block-height expiration-blocks))
      })
    )
    (ok true)
  )
)

;; Reject a permit application (owner only)
(define-public (reject-permit (permit-id uint))
  (let
    (
      (permit (unwrap! (get-permit permit-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status permit) status-pending) err-invalid-status)
    
    (map-set permits
      { permit-id: permit-id }
      (merge permit { status: status-rejected })
    )
    (ok true)
  )
)

;; Pay permit fee
(define-public (pay-permit-fee (permit-id uint))
  (let
    (
      (permit (unwrap! (get-permit permit-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get contractor permit)) err-unauthorized)
    (asserts! (not (get fee-paid permit)) err-invalid-status)
    
    (map-set permits
      { permit-id: permit-id }
      (merge permit { fee-paid: true })
    )
    (ok true)
  )
)

;; Schedule an inspection
(define-public (schedule-inspection
  (permit-id uint)
  (inspector principal)
  (scheduled-date uint)
  (nec-codes (list 10 (string-ascii 20))))
  (let
    (
      (permit (unwrap! (get-permit permit-id) err-not-found))
      (new-inspection-id (+ (var-get inspection-nonce) u1))
      (current-inspections (get inspection-ids (get-permit-inspections permit-id)))
      (inspector-current (get inspection-ids (get-inspector-assignments inspector)))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status permit) status-approved) err-permit-not-approved)
    
    ;; Create inspection record
    (map-set inspections
      { inspection-id: new-inspection-id }
      {
        permit-id: permit-id,
        inspector: inspector,
        scheduled-date: scheduled-date,
        actual-date: none,
        status: inspection-scheduled,
        notes: "",
        nec-codes-checked: nec-codes,
        passed: false
      }
    )
    
    ;; Update permit inspections index
    (map-set permit-inspections
      { permit-id: permit-id }
      { inspection-ids: (unwrap! (as-max-len? (append current-inspections new-inspection-id) u20) err-invalid-input) }
    )
    
    ;; Update inspector assignments
    (map-set inspector-assignments
      { inspector: inspector }
      { inspection-ids: (unwrap! (as-max-len? (append inspector-current new-inspection-id) u100) err-invalid-input) }
    )
    
    (var-set inspection-nonce new-inspection-id)
    (ok new-inspection-id)
  )
)

;; Record inspection result
(define-public (record-inspection-result
  (inspection-id uint)
  (passed bool)
  (notes (string-ascii 512)))
  (let
    (
      (inspection (unwrap! (get-inspection inspection-id) err-inspection-not-found))
    )
    (asserts! (is-eq tx-sender (get inspector inspection)) err-unauthorized)
    
    (map-set inspections
      { inspection-id: inspection-id }
      (merge inspection {
        actual-date: (some stacks-block-height),
        status: (if passed inspection-passed inspection-failed),
        notes: notes,
        passed: passed
      })
    )
    (ok true)
  )
)

;; Report a code violation
(define-public (report-violation
  (inspection-id uint)
  (nec-code (string-ascii 50))
  (description (string-ascii 512))
  (severity uint))
  (let
    (
      (inspection (unwrap! (get-inspection inspection-id) err-inspection-not-found))
      (new-violation-id (+ (var-get violation-nonce) u1))
      (permit-id (get permit-id inspection))
      (current-violations (get violation-ids (get-permit-violations permit-id)))
    )
    (asserts! (is-eq tx-sender (get inspector inspection)) err-unauthorized)
    (asserts! (or (is-eq severity severity-minor) 
                  (or (is-eq severity severity-major) 
                      (is-eq severity severity-critical))) err-invalid-input)
    
    ;; Create violation record
    (map-set violations
      { violation-id: new-violation-id }
      {
        inspection-id: inspection-id,
        permit-id: permit-id,
        nec-code: nec-code,
        description: description,
        severity: severity,
        status: violation-open,
        reported-date: stacks-block-height,
        corrected-date: none,
        verified-by: none
      }
    )
    
    ;; Update permit violations index
    (map-set permit-violations
      { permit-id: permit-id }
      { violation-ids: (unwrap! (as-max-len? (append current-violations new-violation-id) u50) err-invalid-input) }
    )
    
    (var-set violation-nonce new-violation-id)
    (ok new-violation-id)
  )
)

;; Update violation status
(define-public (update-violation-status (violation-id uint) (new-status uint))
  (let
    (
      (violation (unwrap! (get-violation violation-id) err-violation-not-found))
      (permit (unwrap! (get-permit (get permit-id violation)) err-not-found))
    )
    (asserts! (is-eq tx-sender (get contractor permit)) err-unauthorized)
    (asserts! (or (is-eq new-status violation-open)
                  (or (is-eq new-status violation-in-progress)
                      (is-eq new-status violation-resolved))) err-invalid-input)
    
    (map-set violations
      { violation-id: violation-id }
      (merge violation { status: new-status })
    )
    (ok true)
  )
)

;; Verify violation correction (inspector only)
(define-public (verify-violation-correction (violation-id uint))
  (let
    (
      (violation (unwrap! (get-violation violation-id) err-violation-not-found))
      (inspection (unwrap! (get-inspection (get inspection-id violation)) err-inspection-not-found))
    )
    (asserts! (is-eq tx-sender (get inspector inspection)) err-unauthorized)
    
    (map-set violations
      { violation-id: violation-id }
      (merge violation {
        status: violation-resolved,
        corrected-date: (some stacks-block-height),
        verified-by: (some tx-sender)
      })
    )
    (ok true)
  )
)

;; Cancel inspection
(define-public (cancel-inspection (inspection-id uint))
  (let
    (
      (inspection (unwrap! (get-inspection inspection-id) err-inspection-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set inspections
      { inspection-id: inspection-id }
      (merge inspection { status: inspection-cancelled })
    )
    (ok true)
  )
)

