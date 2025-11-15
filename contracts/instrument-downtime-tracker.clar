;; Instrument Downtime Tracker Smart Contract
;; Document equipment failures, track downtime, coordinate repairs, implement backup testing, and minimize service disruption

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-input (err u105))
(define-constant err-not-certified (err u106))
(define-constant err-downtime-active (err u107))
(define-constant err-downtime-not-active (err u108))
(define-constant err-contingency-active (err u109))

;; Status Constants
(define-constant status-operational u1)
(define-constant status-down u2)
(define-constant status-under-repair u3)
(define-constant status-validation u4)

;; Severity Levels
(define-constant severity-critical u1)
(define-constant severity-high u2)
(define-constant severity-medium u3)
(define-constant severity-low u4)

;; Repair Status
(define-constant repair-pending u1)
(define-constant repair-in-progress u2)
(define-constant repair-completed u3)
(define-constant repair-validation-failed u4)

;; Data Variables
(define-data-var instrument-counter uint u0)
(define-data-var downtime-counter uint u0)
(define-data-var repair-counter uint u0)
(define-data-var technician-counter uint u0)
(define-data-var contingency-counter uint u0)

;; Data Maps

;; Instruments: Laboratory equipment registry
(define-map instruments
  { instrument-id: uint }
  {
    lab-manager: principal,
    instrument-name: (string-ascii 100),
    manufacturer: (string-ascii 100),
    model-number: (string-ascii 50),
    serial-number: (string-ascii 50),
    location: (string-ascii 100),
    status: uint,
    total-downtime-hours: uint,
    last-maintenance: uint,
    active: bool
  }
)

;; Downtime Events: Equipment failure records
(define-map downtime-events
  { event-id: uint }
  {
    instrument-id: uint,
    reported-by: principal,
    start-time: uint,
    end-time: uint,
    severity: uint,
    failure-description: (string-ascii 300),
    affected-tests: (string-ascii 200),
    is-active: bool,
    impact-score: uint
  }
)

;; Repair Records: Service and repair documentation
(define-map repair-records
  { repair-id: uint }
  {
    event-id: uint,
    technician-id: uint,
    repair-status: uint,
    start-time: uint,
    completion-time: uint,
    actions-performed: (string-ascii 300),
    parts-replaced: (string-ascii 200),
    repair-cost: uint,
    validation-passed: bool,
    notes: (string-ascii 200)
  }
)

;; Technicians: Service provider registry
(define-map technicians
  { technician-id: uint }
  {
    technician-address: principal,
    name: (string-ascii 100),
    specialization: (string-ascii 100),
    certification-number: (string-ascii 50),
    is-vendor: bool,
    certified: bool,
    total-repairs: uint,
    average-response-time: uint
  }
)

;; Contingency Plans: Backup testing protocols
(define-map contingency-plans
  { plan-id: uint }
  {
    instrument-id: uint,
    event-id: uint,
    activated-by: principal,
    activation-time: uint,
    deactivation-time: uint,
    alternative-method: (string-ascii 200),
    specimen-routing: (string-ascii 200),
    expected-tat-hours: uint,
    is-active: bool,
    tests-redirected: uint
  }
)

;; Lab Manager Authorization
(define-map lab-managers
  { manager: principal, instrument-id: uint }
  { authorized: bool }
)

;; Technician Principal Mapping
(define-map technician-principals
  { technician: principal }
  { technician-id: uint }
)

;; Instrument Test Types
(define-map instrument-test-types
  { instrument-id: uint, test-name: (string-ascii 100) }
  { enabled: bool }
)

;; Public Functions

;; Register a new laboratory instrument
(define-public (register-instrument
    (instrument-name (string-ascii 100))
    (manufacturer (string-ascii 100))
    (model-number (string-ascii 50))
    (serial-number (string-ascii 50))
    (location (string-ascii 100)))
  (let
    (
      (new-instrument-id (+ (var-get instrument-counter) u1))
    )
    (map-set instruments
      { instrument-id: new-instrument-id }
      {
        lab-manager: tx-sender,
        instrument-name: instrument-name,
        manufacturer: manufacturer,
        model-number: model-number,
        serial-number: serial-number,
        location: location,
        status: status-operational,
        total-downtime-hours: u0,
        last-maintenance: block-height,
        active: true
      }
    )
    
    (map-set lab-managers
      { manager: tx-sender, instrument-id: new-instrument-id }
      { authorized: true }
    )
    
    (var-set instrument-counter new-instrument-id)
    (ok new-instrument-id)
  )
)

;; Register a technician
(define-public (register-technician
    (name (string-ascii 100))
    (specialization (string-ascii 100))
    (certification-number (string-ascii 50))
    (is-vendor bool))
  (let
    (
      (new-technician-id (+ (var-get technician-counter) u1))
    )
    (asserts! (is-none (map-get? technician-principals { technician: tx-sender })) err-already-exists)
    
    (map-set technicians
      { technician-id: new-technician-id }
      {
        technician-address: tx-sender,
        name: name,
        specialization: specialization,
        certification-number: certification-number,
        is-vendor: is-vendor,
        certified: false,
        total-repairs: u0,
        average-response-time: u0
      }
    )
    
    (map-set technician-principals
      { technician: tx-sender }
      { technician-id: new-technician-id }
    )
    
    (var-set technician-counter new-technician-id)
    (ok new-technician-id)
  )
)

;; Certify a technician (owner only)
(define-public (certify-technician (technician-id uint))
  (let
    (
      (technician (unwrap! (map-get? technicians { technician-id: technician-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set technicians
      { technician-id: technician-id }
      (merge technician { certified: true })
    )
    (ok true)
  )
)

;; Report equipment failure and create downtime event
(define-public (report-equipment-failure
    (instrument-id uint)
    (severity uint)
    (failure-description (string-ascii 300))
    (affected-tests (string-ascii 200))
    (impact-score uint))
  (let
    (
      (new-event-id (+ (var-get downtime-counter) u1))
      (instrument (unwrap! (map-get? instruments { instrument-id: instrument-id }) err-not-found))
    )
    (asserts! (is-authorized-manager tx-sender instrument-id) err-unauthorized)
    (asserts! (and (>= severity severity-critical) (<= severity severity-low)) err-invalid-input)
    (asserts! (<= impact-score u100) err-invalid-input)
    
    (map-set downtime-events
      { event-id: new-event-id }
      {
        instrument-id: instrument-id,
        reported-by: tx-sender,
        start-time: block-height,
        end-time: u0,
        severity: severity,
        failure-description: failure-description,
        affected-tests: affected-tests,
        is-active: true,
        impact-score: impact-score
      }
    )
    
    ;; Update instrument status
    (map-set instruments
      { instrument-id: instrument-id }
      (merge instrument { status: status-down })
    )
    
    (var-set downtime-counter new-event-id)
    (ok new-event-id)
  )
)

;; Assign repair task to technician
(define-public (assign-repair
    (event-id uint)
    (technician-id uint))
  (let
    (
      (new-repair-id (+ (var-get repair-counter) u1))
      (event (unwrap! (map-get? downtime-events { event-id: event-id }) err-not-found))
      (technician (unwrap! (map-get? technicians { technician-id: technician-id }) err-not-found))
      (instrument (unwrap! (map-get? instruments { instrument-id: (get instrument-id event) }) err-not-found))
    )
    (asserts! (is-authorized-manager tx-sender (get instrument-id event)) err-unauthorized)
    (asserts! (get certified technician) err-not-certified)
    (asserts! (get is-active event) err-downtime-not-active)
    
    (map-set repair-records
      { repair-id: new-repair-id }
      {
        event-id: event-id,
        technician-id: technician-id,
        repair-status: repair-pending,
        start-time: u0,
        completion-time: u0,
        actions-performed: "",
        parts-replaced: "",
        repair-cost: u0,
        validation-passed: false,
        notes: ""
      }
    )
    
    ;; Update instrument status
    (map-set instruments
      { instrument-id: (get instrument-id event) }
      (merge instrument { status: status-under-repair })
    )
    
    (var-set repair-counter new-repair-id)
    (ok new-repair-id)
  )
)

;; Start repair work
(define-public (start-repair (repair-id uint))
  (let
    (
      (repair (unwrap! (map-get? repair-records { repair-id: repair-id }) err-not-found))
      (technician-data (unwrap! (map-get? technician-principals { technician: tx-sender }) err-not-found))
    )
    (asserts! (is-eq (get technician-id repair) (get technician-id technician-data)) err-unauthorized)
    (asserts! (is-eq (get repair-status repair) repair-pending) err-invalid-status)
    
    (map-set repair-records
      { repair-id: repair-id }
      (merge repair {
        repair-status: repair-in-progress,
        start-time: block-height
      })
    )
    (ok true)
  )
)

;; Complete repair with documentation
(define-public (complete-repair
    (repair-id uint)
    (actions-performed (string-ascii 300))
    (parts-replaced (string-ascii 200))
    (repair-cost uint)
    (notes (string-ascii 200)))
  (let
    (
      (repair (unwrap! (map-get? repair-records { repair-id: repair-id }) err-not-found))
      (technician-data (unwrap! (map-get? technician-principals { technician: tx-sender }) err-not-found))
      (technician (unwrap! (map-get? technicians { technician-id: (get technician-id repair) }) err-not-found))
      (event (unwrap! (map-get? downtime-events { event-id: (get event-id repair) }) err-not-found))
      (instrument (unwrap! (map-get? instruments { instrument-id: (get instrument-id event) }) err-not-found))
    )
    (asserts! (is-eq (get technician-id repair) (get technician-id technician-data)) err-unauthorized)
    (asserts! (is-eq (get repair-status repair) repair-in-progress) err-invalid-status)
    
    (map-set repair-records
      { repair-id: repair-id }
      (merge repair {
        repair-status: repair-completed,
        completion-time: block-height,
        actions-performed: actions-performed,
        parts-replaced: parts-replaced,
        repair-cost: repair-cost,
        notes: notes
      })
    )
    
    ;; Update instrument to validation status
    (map-set instruments
      { instrument-id: (get instrument-id event) }
      (merge instrument { status: status-validation })
    )
    
    ;; Update technician stats
    (map-set technicians
      { technician-id: (get technician-id repair) }
      (merge technician { total-repairs: (+ (get total-repairs technician) u1) })
    )
    
    (ok true)
  )
)

;; Validate repaired equipment and close downtime
(define-public (validate-repair
    (repair-id uint)
    (validation-passed bool))
  (let
    (
      (repair (unwrap! (map-get? repair-records { repair-id: repair-id }) err-not-found))
      (event (unwrap! (map-get? downtime-events { event-id: (get event-id repair) }) err-not-found))
      (instrument (unwrap! (map-get? instruments { instrument-id: (get instrument-id event) }) err-not-found))
      (downtime-duration (- block-height (get start-time event)))
    )
    (asserts! (is-authorized-manager tx-sender (get instrument-id event)) err-unauthorized)
    (asserts! (is-eq (get repair-status repair) repair-completed) err-invalid-status)
    
    (map-set repair-records
      { repair-id: repair-id }
      (merge repair { validation-passed: validation-passed })
    )
    
    (if validation-passed
      (begin
        ;; Close downtime event
        (map-set downtime-events
          { event-id: (get event-id repair) }
          (merge event {
            end-time: block-height,
            is-active: false
          })
        )
        
        ;; Update instrument to operational
        (map-set instruments
          { instrument-id: (get instrument-id event) }
          (merge instrument {
            status: status-operational,
            total-downtime-hours: (+ (get total-downtime-hours instrument) downtime-duration)
          })
        )
        (ok true)
      )
      (begin
        ;; Validation failed - back to under repair
        (map-set repair-records
          { repair-id: repair-id }
          (merge repair { repair-status: repair-validation-failed })
        )
        
        (map-set instruments
          { instrument-id: (get instrument-id event) }
          (merge instrument { status: status-under-repair })
        )
        (ok false)
      )
    )
  )
)

;; Activate contingency plan for backup testing
(define-public (activate-contingency-plan
    (instrument-id uint)
    (event-id uint)
    (alternative-method (string-ascii 200))
    (specimen-routing (string-ascii 200))
    (expected-tat-hours uint))
  (let
    (
      (new-plan-id (+ (var-get contingency-counter) u1))
      (event (unwrap! (map-get? downtime-events { event-id: event-id }) err-not-found))
    )
    (asserts! (is-authorized-manager tx-sender instrument-id) err-unauthorized)
    (asserts! (is-eq (get instrument-id event) instrument-id) err-invalid-input)
    (asserts! (get is-active event) err-downtime-not-active)
    
    (map-set contingency-plans
      { plan-id: new-plan-id }
      {
        instrument-id: instrument-id,
        event-id: event-id,
        activated-by: tx-sender,
        activation-time: block-height,
        deactivation-time: u0,
        alternative-method: alternative-method,
        specimen-routing: specimen-routing,
        expected-tat-hours: expected-tat-hours,
        is-active: true,
        tests-redirected: u0
      }
    )
    
    (var-set contingency-counter new-plan-id)
    (ok new-plan-id)
  )
)

;; Deactivate contingency plan
(define-public (deactivate-contingency-plan
    (plan-id uint)
    (tests-redirected uint))
  (let
    (
      (plan (unwrap! (map-get? contingency-plans { plan-id: plan-id }) err-not-found))
    )
    (asserts! (is-authorized-manager tx-sender (get instrument-id plan)) err-unauthorized)
    (asserts! (get is-active plan) err-invalid-status)
    
    (map-set contingency-plans
      { plan-id: plan-id }
      (merge plan {
        deactivation-time: block-height,
        is-active: false,
        tests-redirected: tests-redirected
      })
    )
    (ok true)
  )
)

;; Authorize additional lab manager
(define-public (authorize-manager (manager principal) (instrument-id uint))
  (let
    (
      (instrument (unwrap! (map-get? instruments { instrument-id: instrument-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get lab-manager instrument)) err-unauthorized)
    
    (map-set lab-managers
      { manager: manager, instrument-id: instrument-id }
      { authorized: true }
    )
    (ok true)
  )
)

;; Update preventive maintenance timestamp
(define-public (record-maintenance (instrument-id uint))
  (let
    (
      (instrument (unwrap! (map-get? instruments { instrument-id: instrument-id }) err-not-found))
    )
    (asserts! (is-authorized-manager tx-sender instrument-id) err-unauthorized)
    
    (map-set instruments
      { instrument-id: instrument-id }
      (merge instrument { last-maintenance: block-height })
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get instrument details
(define-read-only (get-instrument (instrument-id uint))
  (map-get? instruments { instrument-id: instrument-id })
)

;; Get downtime event details
(define-read-only (get-downtime-event (event-id uint))
  (map-get? downtime-events { event-id: event-id })
)

;; Get repair record details
(define-read-only (get-repair-record (repair-id uint))
  (map-get? repair-records { repair-id: repair-id })
)

;; Get technician details
(define-read-only (get-technician (technician-id uint))
  (map-get? technicians { technician-id: technician-id })
)

;; Get technician by principal
(define-read-only (get-technician-id (technician principal))
  (map-get? technician-principals { technician: technician })
)

;; Get contingency plan details
(define-read-only (get-contingency-plan (plan-id uint))
  (map-get? contingency-plans { plan-id: plan-id })
)

;; Check if manager is authorized
(define-read-only (is-authorized-manager (manager principal) (instrument-id uint))
  (default-to false
    (get authorized (map-get? lab-managers { manager: manager, instrument-id: instrument-id }))
  )
)

;; Get total counts
(define-read-only (get-instrument-count)
  (ok (var-get instrument-counter))
)

(define-read-only (get-downtime-count)
  (ok (var-get downtime-counter))
)

(define-read-only (get-repair-count)
  (ok (var-get repair-counter))
)

(define-read-only (get-technician-count)
  (ok (var-get technician-counter))
)

(define-read-only (get-contingency-count)
  (ok (var-get contingency-counter))
)


;; title: instrument-downtime-tracker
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

