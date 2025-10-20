;; SewerSystem-Integrity-Network: Sewer Asset Registry Contract
;; Manages infrastructure inventory, asset specifications, and maintenance records

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-ASSET-NOT-FOUND (err u101))
(define-constant ERR-ASSET-EXISTS (err u102))
(define-constant ERR-INVALID-CAPACITY (err u103))
(define-constant ERR-INVALID-STATUS (err u104))
(define-constant ERR-MAINTENANCE-NOT-FOUND (err u105))
(define-constant ERR-INVALID-COORDINATES (err u106))

;; Asset status constants
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-MAINTENANCE u2)
(define-constant STATUS-INACTIVE u3)
(define-constant STATUS-DECOMMISSIONED u4)

;; Asset type constants
(define-constant TYPE-MANHOLE u1)
(define-constant TYPE-COLLECTION-LINE u2)
(define-constant TYPE-PUMP-STATION u3)
(define-constant TYPE-LIFT-STATION u4)
(define-constant TYPE-TREATMENT-FACILITY u5)

;; Data structures
(define-map sewer-assets
  { asset-id: uint }
  {
    name: (string-ascii 128),
    asset-type: uint,
    capacity-specs: uint,
    installation-date: uint,
    last-inspection: uint,
    status: uint,
    latitude: int,
    longitude: int,
    depth: uint,
    material: (string-ascii 64),
    diameter: uint,
    condition-score: uint,
    owner: principal,
    operator: principal
  })

(define-map maintenance-records
  { record-id: uint }
  {
    asset-id: uint,
    maintenance-type: (string-ascii 64),
    scheduled-date: uint,
    completed-date: uint,
    technician: principal,
    description: (string-ascii 256),
    cost: uint,
    priority: uint,
    status: uint
  })

(define-map asset-capacity-history
  { asset-id: uint, timestamp: uint }
  {
    utilization-rate: uint,
    flow-volume: uint,
    pressure: uint,
    temperature: uint
  })

;; Data variables
(define-data-var next-asset-id uint u1)
(define-data-var next-record-id uint u1)
(define-data-var contract-admin principal tx-sender)
(define-data-var total-assets uint u0)
(define-data-var maintenance-threshold uint u75)

;; Read-only functions
(define-read-only (get-asset-details (asset-id uint))
  (map-get? sewer-assets { asset-id: asset-id }))

(define-read-only (get-maintenance-record (record-id uint))
  (map-get? maintenance-records { record-id: record-id }))

(define-read-only (get-capacity-data (asset-id uint) (timestamp uint))
  (map-get? asset-capacity-history { asset-id: asset-id, timestamp: timestamp }))

(define-read-only (get-next-asset-id)
  (var-get next-asset-id))

(define-read-only (get-total-assets)
  (var-get total-assets))

(define-read-only (get-contract-admin)
  (var-get contract-admin))

(define-read-only (get-maintenance-threshold)
  (var-get maintenance-threshold))

(define-read-only (is-asset-due-maintenance (asset-id uint))
  (let ((asset-data (unwrap! (get-asset-details asset-id) (err u0))))
    (let ((condition-score (get condition-score asset-data))
          (threshold (var-get maintenance-threshold)))
      (ok (< condition-score threshold)))))

(define-read-only (calculate-asset-utilization (asset-id uint) (flow-volume uint) (capacity uint))
  (if (> capacity u0)
    (ok (/ (* flow-volume u100) capacity))
    (err u0)))

;; Admin functions
(define-public (set-contract-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    (var-set contract-admin new-admin)
    (ok true)))

(define-public (set-maintenance-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
    (asserts! (and (>= new-threshold u0) (<= new-threshold u100)) ERR-INVALID-STATUS)
    (var-set maintenance-threshold new-threshold)
    (ok true)))

;; Asset management functions
(define-public (register-asset 
  (name (string-ascii 128))
  (asset-type uint)
  (capacity-specs uint)
  (latitude int)
  (longitude int)
  (depth uint)
  (material (string-ascii 64))
  (diameter uint)
  (operator principal))
  (let ((asset-id (var-get next-asset-id)))
    (begin
      (asserts! (or (is-eq tx-sender (var-get contract-admin)) (is-eq tx-sender operator)) ERR-UNAUTHORIZED)
      (asserts! (> capacity-specs u0) ERR-INVALID-CAPACITY)
      (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR-INVALID-COORDINATES)
      (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR-INVALID-COORDINATES)
      (asserts! (<= asset-type TYPE-TREATMENT-FACILITY) ERR-INVALID-STATUS)
      
      (map-set sewer-assets
        { asset-id: asset-id }
        {
          name: name,
          asset-type: asset-type,
          capacity-specs: capacity-specs,
          installation-date: stacks-block-height,
          last-inspection: stacks-block-height,
          status: STATUS-ACTIVE,
          latitude: latitude,
          longitude: longitude,
          depth: depth,
          material: material,
          diameter: diameter,
          condition-score: u100,
          owner: tx-sender,
          operator: operator
        })
      
      (var-set next-asset-id (+ asset-id u1))
      (var-set total-assets (+ (var-get total-assets) u1))
      (ok asset-id))))

(define-public (update-asset-status (asset-id uint) (new-status uint))
  (let ((asset-data (unwrap! (get-asset-details asset-id) ERR-ASSET-NOT-FOUND)))
    (begin
      (asserts! (or (is-eq tx-sender (get owner asset-data)) 
                   (is-eq tx-sender (get operator asset-data)) 
                   (is-eq tx-sender (var-get contract-admin))) ERR-UNAUTHORIZED)
      (asserts! (<= new-status STATUS-DECOMMISSIONED) ERR-INVALID-STATUS)
      
      (map-set sewer-assets
        { asset-id: asset-id }
        (merge asset-data { status: new-status }))
      (ok true))))

(define-public (update-condition-score (asset-id uint) (new-score uint))
  (let ((asset-data (unwrap! (get-asset-details asset-id) ERR-ASSET-NOT-FOUND)))
    (begin
      (asserts! (or (is-eq tx-sender (get operator asset-data)) 
                   (is-eq tx-sender (var-get contract-admin))) ERR-UNAUTHORIZED)
      (asserts! (<= new-score u100) ERR-INVALID-STATUS)
      
      (map-set sewer-assets
        { asset-id: asset-id }
        (merge asset-data { 
          condition-score: new-score,
          last-inspection: stacks-block-height
        }))
      (ok true))))

(define-public (update-asset-operator (asset-id uint) (new-operator principal))
  (let ((asset-data (unwrap! (get-asset-details asset-id) ERR-ASSET-NOT-FOUND)))
    (begin
      (asserts! (or (is-eq tx-sender (get owner asset-data)) 
                   (is-eq tx-sender (var-get contract-admin))) ERR-UNAUTHORIZED)
      
      (map-set sewer-assets
        { asset-id: asset-id }
        (merge asset-data { operator: new-operator }))
      (ok true))))

;; Maintenance functions
(define-public (schedule-maintenance 
  (asset-id uint)
  (maintenance-type (string-ascii 64))
  (scheduled-date uint)
  (description (string-ascii 256))
  (priority uint)
  (estimated-cost uint))
  (let ((record-id (var-get next-record-id))
        (asset-data (unwrap! (get-asset-details asset-id) ERR-ASSET-NOT-FOUND)))
    (begin
      (asserts! (or (is-eq tx-sender (get operator asset-data)) 
                   (is-eq tx-sender (var-get contract-admin))) ERR-UNAUTHORIZED)
      (asserts! (> scheduled-date stacks-block-height) ERR-INVALID-STATUS)
      (asserts! (<= priority u5) ERR-INVALID-STATUS)
      
      (map-set maintenance-records
        { record-id: record-id }
        {
          asset-id: asset-id,
          maintenance-type: maintenance-type,
          scheduled-date: scheduled-date,
          completed-date: u0,
          technician: tx-sender,
          description: description,
          cost: estimated-cost,
          priority: priority,
          status: STATUS-ACTIVE
        })
      
      (var-set next-record-id (+ record-id u1))
      (ok record-id))))

(define-public (complete-maintenance 
  (record-id uint)
  (actual-cost uint)
  (final-condition-score uint))
  (let ((record-data (unwrap! (get-maintenance-record record-id) ERR-MAINTENANCE-NOT-FOUND))
        (asset-id (get asset-id record-data)))
    (begin
      (asserts! (or (is-eq tx-sender (get technician record-data)) 
                   (is-eq tx-sender (var-get contract-admin))) ERR-UNAUTHORIZED)
      (asserts! (is-eq (get status record-data) STATUS-ACTIVE) ERR-INVALID-STATUS)
      (asserts! (<= final-condition-score u100) ERR-INVALID-STATUS)
      
      ;; Update maintenance record
      (map-set maintenance-records
        { record-id: record-id }
        (merge record-data { 
          completed-date: stacks-block-height,
          cost: actual-cost,
          status: u3
        }))
      
      ;; Update asset condition
      (try! (update-condition-score asset-id final-condition-score))
      (ok true))))

;; Capacity monitoring functions
(define-public (record-capacity-data 
  (asset-id uint)
  (utilization-rate uint)
  (flow-volume uint)
  (pressure uint)
  (temperature uint))
  (let ((asset-data (unwrap! (get-asset-details asset-id) ERR-ASSET-NOT-FOUND)))
    (begin
      (asserts! (or (is-eq tx-sender (get operator asset-data)) 
                   (is-eq tx-sender (var-get contract-admin))) ERR-UNAUTHORIZED)
      (asserts! (<= utilization-rate u100) ERR-INVALID-STATUS)
      
      (map-set asset-capacity-history
        { asset-id: asset-id, timestamp: stacks-block-height }
        {
          utilization-rate: utilization-rate,
          flow-volume: flow-volume,
          pressure: pressure,
          temperature: temperature
        })
      (ok true))))

;; Emergency functions
(define-public (emergency-shutdown (asset-id uint))
  (let ((asset-data (unwrap! (get-asset-details asset-id) ERR-ASSET-NOT-FOUND)))
    (begin
      (asserts! (or (is-eq tx-sender (get operator asset-data)) 
                   (is-eq tx-sender (var-get contract-admin))) ERR-UNAUTHORIZED)
      
      (try! (update-asset-status asset-id STATUS-INACTIVE))
      (ok true))))

(define-public (emergency-activation (asset-id uint))
  (let ((asset-data (unwrap! (get-asset-details asset-id) ERR-ASSET-NOT-FOUND)))
    (begin
      (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-UNAUTHORIZED)
      (try! (update-asset-status asset-id STATUS-ACTIVE))
      (ok true))))

