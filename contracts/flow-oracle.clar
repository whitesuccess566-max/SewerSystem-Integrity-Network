;; SewerSystem-Integrity-Network: Flow Oracle Contract
;; Handles sensor data processing, health monitoring, and automated alert systems

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-SENSOR-NOT-FOUND (err u201))
(define-constant ERR-INVALID-READING (err u202))
(define-constant ERR-THRESHOLD-EXCEEDED (err u203))
(define-constant ERR-ALERT-NOT-FOUND (err u204))
(define-constant ERR-INVALID-TIMESTAMP (err u205))
(define-constant ERR-DUPLICATE-READING (err u206))

;; Health status constants
(define-constant HEALTH-EXCELLENT u1)
(define-constant HEALTH-GOOD u2)
(define-constant HEALTH-FAIR u3)
(define-constant HEALTH-POOR u4)
(define-constant HEALTH-CRITICAL u5)

;; Alert priority constants
(define-constant PRIORITY-LOW u1)
(define-constant PRIORITY-MEDIUM u2)
(define-constant PRIORITY-HIGH u3)
(define-constant PRIORITY-CRITICAL u4)
(define-constant PRIORITY-EMERGENCY u5)

;; Sensor type constants
(define-constant SENSOR-FLOW u1)
(define-constant SENSOR-LEVEL u2)
(define-constant SENSOR-PRESSURE u3)
(define-constant SENSOR-TEMPERATURE u4)
(define-constant SENSOR-PH u5)
(define-constant SENSOR-TURBIDITY u6)

;; Data structures
(define-map sensor-registry
  { sensor-id: uint }
  {
    asset-id: uint,
    sensor-type: uint,
    location-description: (string-ascii 128),
    installation-date: uint,
    last-calibration: uint,
    status: uint,
    operator: principal,
    min-threshold: uint,
    max-threshold: uint,
    critical-threshold: uint
  })

(define-map sensor-readings
  { sensor-id: uint, timestamp: uint }
  {
    value: uint,
    unit: (string-ascii 32),
    quality-score: uint,
    recorded-by: principal,
    validation-status: uint
  })

(define-map system-alerts
  { alert-id: uint }
  {
    sensor-id: uint,
    asset-id: uint,
    alert-type: (string-ascii 64),
    priority: uint,
    description: (string-ascii 256),
    timestamp: uint,
    status: uint,
    acknowledged-by: (optional principal),
    resolved-by: (optional principal),
    resolution-timestamp: uint
  })

(define-map health-assessments
  { asset-id: uint, assessment-date: uint }
  {
    overall-score: uint,
    flow-score: uint,
    level-score: uint,
    pressure-score: uint,
    temperature-score: uint,
    trend: int,
    assessor: principal,
    recommendations: (string-ascii 256)
  })

;; Data variables
(define-data-var next-sensor-id uint u1)
(define-data-var next-alert-id uint u1)
(define-data-var contract-admin principal tx-sender)
(define-data-var total-sensors uint u0)
(define-data-var active-alerts uint u0)
(define-data-var health-check-interval uint u144) ;; blocks (approximately 24 hours)

;; Read-only functions
(define-read-only (get-sensor-details (sensor-id uint))
  (map-get? sensor-registry { sensor-id: sensor-id }))

(define-read-only (get-sensor-reading (sensor-id uint) (timestamp uint))
  (map-get? sensor-readings { sensor-id: sensor-id, timestamp: timestamp }))

(define-read-only (get-alert-details (alert-id uint))
  (map-get? system-alerts { alert-id: alert-id }))

(define-read-only (get-health-assessment (asset-id uint) (assessment-date uint))
  (map-get? health-assessments { asset-id: asset-id, assessment-date: assessment-date }))

(define-read-only (get-next-sensor-id)
  (var-get next-sensor-id))

(define-read-only (get-total-sensors)
  (var-get total-sensors))

(define-read-only (get-active-alerts-count)
  (var-get active-alerts))

(define-read-only (get-contract-admin)
  (var-get contract-admin))

(define-read-only (calculate-health-score (flow-value uint) (level-value uint) (pressure-value uint))
  (let ((flow-weight u40)
        (level-weight u35)
        (pressure-weight u25))
    (let ((weighted-score (+ (* flow-value flow-weight) 
                           (* level-value level-weight) 
                           (* pressure-value pressure-weight))))
      (ok (/ weighted-score u100)))))

(define-read-only (is-reading-within-threshold (sensor-id uint) (value uint))
  (let ((sensor-data (unwrap! (get-sensor-details sensor-id) (err u0))))
    (let ((min-threshold (get min-threshold sensor-data))
          (max-threshold (get max-threshold sensor-data)))
      (ok (and (>= value min-threshold) (<= value max-threshold))))))

(define-read-only (get-sensor-trend (sensor-id uint) (days uint))
  (let ((current-timestamp stacks-block-height)
        (past-timestamp (- current-timestamp (* days u144))))
    (let ((current-reading (map-get? sensor-readings { sensor-id: sensor-id, timestamp: current-timestamp }))
          (past-reading (map-get? sensor-readings { sensor-id: sensor-id, timestamp: past-timestamp })))
      (match current-reading
        current-data (match past-reading
                      past-data (ok (- (get value current-data) (get value past-data)))
                      (err u0))
        (err u0)))))

;; Admin functions
(define-public (set-contract-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    (var-set contract-admin new-admin)
    (ok true)))

(define-public (set-health-check-interval (new-interval uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (> new-interval u0) ERR-INVALID-READING)
    (var-set health-check-interval new-interval)
    (ok true)))

;; Sensor management functions
(define-public (register-sensor
  (asset-id uint)
  (sensor-type uint)
  (location-description (string-ascii 128))
  (min-threshold uint)
  (max-threshold uint)
  (critical-threshold uint)
  (operator principal))
  (let ((sensor-id (var-get next-sensor-id)))
    (begin
      (asserts! (or (is-eq tx-sender (var-get contract-admin)) (is-eq tx-sender operator)) ERR-UNAUTHORIZED)
      (asserts! (<= sensor-type SENSOR-TURBIDITY) ERR-INVALID-READING)
      (asserts! (< min-threshold max-threshold) ERR-INVALID-READING)
      (asserts! (>= critical-threshold max-threshold) ERR-INVALID-READING)
      
      (map-set sensor-registry
        { sensor-id: sensor-id }
        {
          asset-id: asset-id,
          sensor-type: sensor-type,
          location-description: location-description,
          installation-date: stacks-block-height,
          last-calibration: stacks-block-height,
          status: u1, ;; active
          operator: operator,
          min-threshold: min-threshold,
          max-threshold: max-threshold,
          critical-threshold: critical-threshold
        })
      
      (var-set next-sensor-id (+ sensor-id u1))
      (var-set total-sensors (+ (var-get total-sensors) u1))
      (ok sensor-id))))

(define-public (update-sensor-thresholds
  (sensor-id uint)
  (new-min uint)
  (new-max uint)
  (new-critical uint))
  (let ((sensor-data (unwrap! (get-sensor-details sensor-id) ERR-SENSOR-NOT-FOUND)))
    (begin
      (asserts! (or (is-eq tx-sender (get operator sensor-data)) 
                   (is-eq tx-sender (var-get contract-admin))) ERR-UNAUTHORIZED)
      (asserts! (< new-min new-max) ERR-INVALID-READING)
      (asserts! (>= new-critical new-max) ERR-INVALID-READING)
      
      (map-set sensor-registry
        { sensor-id: sensor-id }
        (merge sensor-data { 
          min-threshold: new-min,
          max-threshold: new-max,
          critical-threshold: new-critical
        }))
      (ok true))))

;; Sensor reading functions
(define-public (record-sensor-reading
  (sensor-id uint)
  (value uint)
  (unit (string-ascii 32))
  (quality-score uint))
  (let ((sensor-data (unwrap! (get-sensor-details sensor-id) ERR-SENSOR-NOT-FOUND))
        (timestamp stacks-block-height))
    (begin
      (asserts! (or (is-eq tx-sender (get operator sensor-data)) 
                   (is-eq tx-sender (var-get contract-admin))) ERR-UNAUTHORIZED)
      (asserts! (<= quality-score u100) ERR-INVALID-READING)
      
      ;; Check for duplicate readings at same timestamp
      (asserts! (is-none (get-sensor-reading sensor-id timestamp)) ERR-DUPLICATE-READING)
      
      (map-set sensor-readings
        { sensor-id: sensor-id, timestamp: timestamp }
        {
          value: value,
          unit: unit,
          quality-score: quality-score,
          recorded-by: tx-sender,
          validation-status: u1 ;; pending validation
        })
      
      ;; Check if reading exceeds thresholds and create alert if needed
      (let ((critical-threshold (get critical-threshold sensor-data))
            (max-threshold (get max-threshold sensor-data)))
        (begin
          (if (>= value critical-threshold)
            (unwrap! (create-alert sensor-id (get asset-id sensor-data) "Critical threshold exceeded" PRIORITY-EMERGENCY) ERR-INVALID-READING)
            (if (> value max-threshold)
              (unwrap! (create-alert sensor-id (get asset-id sensor-data) "Maximum threshold exceeded" PRIORITY-HIGH) ERR-INVALID-READING)
              u0))
          (ok timestamp))))))

(define-public (validate-sensor-reading
  (sensor-id uint)
  (timestamp uint)
  (validation-status uint))
  (let ((reading-data (unwrap! (get-sensor-reading sensor-id timestamp) ERR-INVALID-READING)))
    (begin
      (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
      (asserts! (<= validation-status u3) ERR-INVALID-READING) ;; 1=valid, 2=invalid, 3=flagged
      
      (map-set sensor-readings
        { sensor-id: sensor-id, timestamp: timestamp }
        (merge reading-data { validation-status: validation-status }))
      (ok true))))

;; Alert management functions
(define-public (create-alert
  (sensor-id uint)
  (asset-id uint)
  (alert-type (string-ascii 64))
  (priority uint))
  (let ((alert-id (var-get next-alert-id)))
    (begin
      (asserts! (<= priority PRIORITY-EMERGENCY) ERR-INVALID-READING)
      
      (map-set system-alerts
        { alert-id: alert-id }
        {
          sensor-id: sensor-id,
          asset-id: asset-id,
          alert-type: alert-type,
          priority: priority,
          description: "Automated system alert",
          timestamp: stacks-block-height,
          status: u1, ;; active
          acknowledged-by: none,
          resolved-by: none,
          resolution-timestamp: u0
        })
      
      (var-set next-alert-id (+ alert-id u1))
      (var-set active-alerts (+ (var-get active-alerts) u1))
      (ok alert-id))))

(define-public (acknowledge-alert
  (alert-id uint))
  (let ((alert-data (unwrap! (get-alert-details alert-id) ERR-ALERT-NOT-FOUND)))
    (begin
      (asserts! (is-eq (get status alert-data) u1) ERR-INVALID-READING) ;; must be active
      
      (map-set system-alerts
        { alert-id: alert-id }
        (merge alert-data { 
          acknowledged-by: (some tx-sender),
          status: u2 ;; acknowledged
        }))
      (ok true))))

(define-public (resolve-alert
  (alert-id uint)
  (resolution-notes (string-ascii 256)))
  (let ((alert-data (unwrap! (get-alert-details alert-id) ERR-ALERT-NOT-FOUND)))
    (begin
      (asserts! (is-some (get acknowledged-by alert-data)) ERR-INVALID-READING) ;; must be acknowledged first
      
      (map-set system-alerts
        { alert-id: alert-id }
        (merge alert-data { 
          resolved-by: (some tx-sender),
          resolution-timestamp: stacks-block-height,
          status: u3, ;; resolved
          description: resolution-notes
        }))
      
      (var-set active-alerts (- (var-get active-alerts) u1))
      (ok true))))

;; Health assessment functions
(define-public (conduct-health-assessment
  (asset-id uint)
  (flow-score uint)
  (level-score uint)
  (pressure-score uint)
  (temperature-score uint)
  (recommendations (string-ascii 256)))
  (let ((assessment-date stacks-block-height)
        (overall-score (unwrap! (calculate-health-score flow-score level-score pressure-score) ERR-INVALID-READING)))
    (begin
      (asserts! (and (<= flow-score u100) (<= level-score u100) 
                    (<= pressure-score u100) (<= temperature-score u100)) ERR-INVALID-READING)
      
      (map-set health-assessments
        { asset-id: asset-id, assessment-date: assessment-date }
        {
          overall-score: overall-score,
          flow-score: flow-score,
          level-score: level-score,
          pressure-score: pressure-score,
          temperature-score: temperature-score,
          trend: 0, ;; neutral trend initially
          assessor: tx-sender,
          recommendations: recommendations
        })
      
      ;; Create alert if health score is critical
      (if (< overall-score u30)
        (begin
          (try! (create-alert u0 asset-id "Critical health assessment" PRIORITY-CRITICAL))
          (ok assessment-date))
        (ok assessment-date)))))

;; System monitoring functions
(define-public (emergency-sensor-shutdown (sensor-id uint))
  (let ((sensor-data (unwrap! (get-sensor-details sensor-id) ERR-SENSOR-NOT-FOUND)))
    (begin
      (asserts! (or (is-eq tx-sender (get operator sensor-data)) 
                   (is-eq tx-sender (var-get contract-admin))) ERR-UNAUTHORIZED)
      
      (map-set sensor-registry
        { sensor-id: sensor-id }
        (merge sensor-data { status: u3 })) ;; emergency shutdown status
      
      ;; Create emergency alert
      (try! (create-alert sensor-id (get asset-id sensor-data) "Emergency sensor shutdown" PRIORITY-EMERGENCY))
      (ok true))))

(define-public (calibrate-sensor (sensor-id uint))
  (let ((sensor-data (unwrap! (get-sensor-details sensor-id) ERR-SENSOR-NOT-FOUND)))
    (begin
      (asserts! (or (is-eq tx-sender (get operator sensor-data)) 
                   (is-eq tx-sender (var-get contract-admin))) ERR-UNAUTHORIZED)
      
      (map-set sensor-registry
        { sensor-id: sensor-id }
        (merge sensor-data { 
          last-calibration: stacks-block-height,
          status: u1 ;; active after calibration
        }))
      (ok true))))

