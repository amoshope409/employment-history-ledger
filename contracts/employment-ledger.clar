;; Employment History Ledger
;; A verifiable employment history and skill endorsement system
;; Workers can accumulate verified employment records and skill validations from employers

;; Constants for error handling
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-EMPLOYER-NOT-REGISTERED (err u101))
(define-constant ERR-ALREADY-REGISTERED (err u102))
(define-constant ERR-RECORD-NOT-FOUND (err u103))
(define-constant ERR-INVALID-DATES (err u104))
(define-constant ERR-WORKER-NOT-FOUND (err u105))
(define-constant ERR-SKILL-NOT-FOUND (err u106))
(define-constant ERR-INVALID-PROFICIENCY (err u107))
(define-constant ERR-EMPLOYMENT-EXISTS (err u108))
(define-constant ERR-INVALID-STATUS (err u109))
(define-constant ERR-ENDORSEMENT-EXISTS (err u110))

;; Contract owner for administrative functions
(define-constant CONTRACT-OWNER tx-sender)

;; Proficiency level constants
(define-constant PROFICIENCY-BEGINNER u1)
(define-constant PROFICIENCY-INTERMEDIATE u2)
(define-constant PROFICIENCY-ADVANCED u3)
(define-constant PROFICIENCY-EXPERT u4)

;; Employment status constants
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-COMPLETED u2)
(define-constant STATUS-TERMINATED u3)
(define-constant STATUS-CONTRACT u4)

;; Data variables for tracking system state
(define-data-var total-employers uint u0)
(define-data-var total-employment-records uint u0)
(define-data-var total-skill-endorsements uint u0)
(define-data-var system-paused bool false)

;; Employer registration data
;; Maps employer principal to registration details
(define-map employers
  principal
  {
    company-name: (string-ascii 100),
    registration-date: uint,
    verified: bool,
    active: bool,
    total-records-created: uint
  }
)

;; Employment records mapping
;; Combines worker and employer principals with record ID for unique identification
(define-map employment-records
  { worker: principal, employer: principal, record-id: uint }
  {
    position-title: (string-ascii 100),
    department: (string-ascii 50),
    start-date: uint,
    end-date: uint,
    employment-status: uint,
    responsibilities: (string-ascii 500),
    created-at: uint,
    last-updated: uint,
    visible: bool
  }
)

;; Worker employment counter
;; Tracks how many employment records each worker has
(define-map worker-record-count
  principal
  uint
)

;; Skill endorsements mapping
;; Links skills to specific employment records
(define-map skill-endorsements
  { worker: principal, employer: principal, skill-name: (string-ascii 50) }
  {
    proficiency-level: uint,
    endorsed-date: uint,
    employment-record-id: uint,
    verification-notes: (string-ascii 200),
    active: bool
  }
)

;; Worker skills count for tracking total endorsements
(define-map worker-skills-count
  principal
  uint
)

;; Employer verification status tracking
(define-map employer-verifications
  principal
  {
    verified-by: principal,
    verification-date: uint,
    verification-notes: (string-ascii 200)
  }
)

;; Worker profile for additional metadata
(define-map worker-profiles
  principal
  {
    profile-created: uint,
    total-employers: uint,
    visibility-setting: bool,
    last-activity: uint
  }
)

;; Public function to register a new employer
(define-public (register-employer (company-name (string-ascii 100)))
  (let
    (
      (caller tx-sender)
    )
    ;; Check if already registered
    (asserts! (is-none (map-get? employers caller)) ERR-ALREADY-REGISTERED)
    
    ;; Register the employer
    (map-set employers
      caller
      {
        company-name: company-name,
        registration-date: stacks-block-height,
        verified: false,
        active: true,
        total-records-created: u0
      }
    )
    
    ;; Increment total employers
    (var-set total-employers (+ (var-get total-employers) u1))
    
    (ok true)
  )
)

;; Public function to add employment record
(define-public (add-employment-record
    (worker principal)
    (position-title (string-ascii 100))
    (department (string-ascii 50))
    (start-date uint)
    (end-date uint)
    (employment-status uint)
    (responsibilities (string-ascii 500))
  )
  (let
    (
      (employer tx-sender)
      (record-count (default-to u0 (map-get? worker-record-count worker)))
      (new-record-id (+ record-count u1))
      (employer-data (unwrap! (map-get? employers employer) ERR-EMPLOYER-NOT-REGISTERED))
    )
    ;; Validate employer is registered and active
    (asserts! (get active employer-data) ERR-NOT-AUTHORIZED)
    
    ;; Validate dates
    (asserts! (<= start-date end-date) ERR-INVALID-DATES)
    
    ;; Validate employment status
    (asserts! (and (>= employment-status u1) (<= employment-status u4)) ERR-INVALID-STATUS)
    
    ;; Check if record already exists
    (asserts! (is-none (map-get? employment-records { worker: worker, employer: employer, record-id: new-record-id })) 
              ERR-EMPLOYMENT-EXISTS)
    
    ;; Create employment record
    (map-set employment-records
      { worker: worker, employer: employer, record-id: new-record-id }
      {
        position-title: position-title,
        department: department,
        start-date: start-date,
        end-date: end-date,
        employment-status: employment-status,
        responsibilities: responsibilities,
        created-at: stacks-block-height,
        last-updated: stacks-block-height,
        visible: true
      }
    )
    
    ;; Update worker record count
    (map-set worker-record-count worker new-record-id)
    
    ;; Update employer stats
    (map-set employers
      employer
      (merge employer-data { total-records-created: (+ (get total-records-created employer-data) u1) })
    )
    
    ;; Initialize or update worker profile
    (match (map-get? worker-profiles worker)
      existing-profile
        (map-set worker-profiles
          worker
          (merge existing-profile 
            { 
              total-employers: (+ (get total-employers existing-profile) u1),
              last-activity: stacks-block-height
            }
          )
        )
      (map-set worker-profiles
        worker
        {
          profile-created: stacks-block-height,
          total-employers: u1,
          visibility-setting: true,
          last-activity: stacks-block-height
        }
      )
    )
    
    ;; Increment total records
    (var-set total-employment-records (+ (var-get total-employment-records) u1))
    
    (ok new-record-id)
  )
)

;; Public function to add skill endorsement
(define-public (add-skill-endorsement
    (worker principal)
    (skill-name (string-ascii 50))
    (proficiency-level uint)
    (record-id uint)
    (verification-notes (string-ascii 200))
  )
  (let
    (
      (employer tx-sender)
      (employer-data (unwrap! (map-get? employers employer) ERR-EMPLOYER-NOT-REGISTERED))
      (employment-record (unwrap! 
        (map-get? employment-records { worker: worker, employer: employer, record-id: record-id })
        ERR-RECORD-NOT-FOUND
      ))
      (skills-count (default-to u0 (map-get? worker-skills-count worker)))
    )
    ;; Validate employer
    (asserts! (get active employer-data) ERR-NOT-AUTHORIZED)
    
    ;; Validate proficiency level
    (asserts! (and (>= proficiency-level u1) (<= proficiency-level u4)) ERR-INVALID-PROFICIENCY)
    
    ;; Check if endorsement already exists
    (asserts! (is-none (map-get? skill-endorsements { worker: worker, employer: employer, skill-name: skill-name }))
              ERR-ENDORSEMENT-EXISTS)
    
    ;; Add skill endorsement
    (map-set skill-endorsements
      { worker: worker, employer: employer, skill-name: skill-name }
      {
        proficiency-level: proficiency-level,
        endorsed-date: stacks-block-height,
        employment-record-id: record-id,
        verification-notes: verification-notes,
        active: true
      }
    )
    
    ;; Update worker skills count
    (map-set worker-skills-count worker (+ skills-count u1))
    
    ;; Increment total endorsements
    (var-set total-skill-endorsements (+ (var-get total-skill-endorsements) u1))
    
    (ok true)
  )
)

;; Public function to update employment record visibility
(define-public (set-record-visibility
    (employer principal)
    (record-id uint)
    (visible bool)
  )
  (let
    (
      (worker tx-sender)
      (record-key { worker: worker, employer: employer, record-id: record-id })
      (existing-record (unwrap! (map-get? employment-records record-key) ERR-RECORD-NOT-FOUND))
    )
    ;; Update visibility
    (map-set employment-records
      record-key
      (merge existing-record { visible: visible, last-updated: stacks-block-height })
    )
    
    (ok true)
  )
)

;; Public function to update worker profile visibility
(define-public (set-profile-visibility (visible bool))
  (let
    (
      (worker tx-sender)
      (existing-profile (unwrap! (map-get? worker-profiles worker) ERR-WORKER-NOT-FOUND))
    )
    (map-set worker-profiles
      worker
      (merge existing-profile { visibility-setting: visible, last-activity: stacks-block-height })
    )
    
    (ok true)
  )
)

;; Read-only function to verify current employment
(define-read-only (verify-employment (worker principal) (employer principal))
  (let
    (
      (record-count (default-to u0 (map-get? worker-record-count worker)))
    )
    (if (> record-count u0)
      (match (map-get? employment-records { worker: worker, employer: employer, record-id: record-count })
        record (ok (get employment-status record))
        ERR-RECORD-NOT-FOUND
      )
      ERR-WORKER-NOT-FOUND
    )
  )
)

;; Read-only function to get employment record details
(define-read-only (get-employment-record (worker principal) (employer principal) (record-id uint))
  (ok (map-get? employment-records { worker: worker, employer: employer, record-id: record-id }))
)

;; Read-only function to get worker's total employment records
(define-read-only (get-worker-record-count (worker principal))
  (ok (default-to u0 (map-get? worker-record-count worker)))
)

;; Read-only function to get skill endorsement
(define-read-only (get-skill-endorsement (worker principal) (employer principal) (skill-name (string-ascii 50)))
  (ok (map-get? skill-endorsements { worker: worker, employer: employer, skill-name: skill-name }))
)

;; Read-only function to get worker's total skills
(define-read-only (get-worker-skills-count (worker principal))
  (ok (default-to u0 (map-get? worker-skills-count worker)))
)

;; Read-only function to get employer details
(define-read-only (get-employer-info (employer principal))
  (ok (map-get? employers employer))
)

;; Read-only function to check if employer is registered
(define-read-only (is-employer-registered (employer principal))
  (ok (is-some (map-get? employers employer)))
)

;; Read-only function to get worker profile
(define-read-only (get-worker-profile (worker principal))
  (ok (map-get? worker-profiles worker))
)

;; Read-only function to get system statistics
(define-read-only (get-system-stats)
  (ok {
    total-employers: (var-get total-employers),
    total-employment-records: (var-get total-employment-records),
    total-skill-endorsements: (var-get total-skill-endorsements),
    system-paused: (var-get system-paused)
  })
)

;; Read-only function to validate proficiency level
(define-read-only (is-valid-proficiency (level uint))
  (ok (and (>= level u1) (<= level u4)))
)

;; Read-only function to validate employment status
(define-read-only (is-valid-employment-status (status uint))
  (ok (and (>= status u1) (<= status u4)))
)

;; Read-only function to get proficiency level name
(define-read-only (get-proficiency-name (level uint))
  (if (is-eq level PROFICIENCY-BEGINNER)
    (ok "Beginner")
    (if (is-eq level PROFICIENCY-INTERMEDIATE)
      (ok "Intermediate")
      (if (is-eq level PROFICIENCY-ADVANCED)
        (ok "Advanced")
        (if (is-eq level PROFICIENCY-EXPERT)
          (ok "Expert")
          ERR-INVALID-PROFICIENCY
        )
      )
    )
  )
)

;; Read-only function to get employment status name
(define-read-only (get-employment-status-name (status uint))
  (if (is-eq status STATUS-ACTIVE)
    (ok "Active")
    (if (is-eq status STATUS-COMPLETED)
      (ok "Completed")
      (if (is-eq status STATUS-TERMINATED)
        (ok "Terminated")
        (if (is-eq status STATUS-CONTRACT)
          (ok "Contract")
          ERR-INVALID-STATUS
        )
      )
    )
  )
)

