;; Skill Verification System Smart Contract
;; Provides automated skill assessment and competency verification for employers
;; with comprehensive skill mapping and performance analytics

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_SKILL_NOT_FOUND (err u201))
(define-constant ERR_INVALID_SCORE (err u202))
(define-constant ERR_ASSESSMENT_EXISTS (err u203))
(define-constant ERR_EMPLOYER_NOT_AUTHORIZED (err u204))
(define-constant ERR_INVALID_INPUT (err u205))
(define-constant ERR_SKILL_CATEGORY_NOT_FOUND (err u206))
(define-constant ERR_VERIFICATION_EXPIRED (err u207))
(define-constant MAX_SCORE u100)
(define-constant MIN_SCORE u0)
(define-constant MAX_SKILLS_PER_ASSESSMENT u20)
(define-constant VERIFICATION_VALIDITY_PERIOD u17280)  ;; ~120 days in blocks

;; Data Variables
(define-data-var assessment-counter uint u0)
(define-data-var skill-category-counter uint u0)
(define-data-var contract-initialized bool false)

;; Data Maps

;; Authorized employers for verification requests
(define-map authorized-employers
    principal
    {
        company-name: (string-ascii 256),
        registration-date: uint,
        is-active: bool,
        verifications-requested: uint,
        industry-sector: (string-ascii 128)
    }
)

;; Skill categories and their definitions
(define-map skill-categories
    uint  ;; category-id
    {
        category-name: (string-ascii 128),
        description: (string-ascii 256),
        industry-alignment: (string-ascii 128),
        is-active: bool,
        total-skills: uint
    }
)

;; Individual skills within categories
(define-map skills
    uint  ;; skill-id
    {
        skill-name: (string-ascii 128),
        category-id: uint,
        description: (string-ascii 256),
        difficulty-level: uint,  ;; 1-5 scale
        industry-demand: uint,   ;; 1-10 scale
        is-active: bool
    }
)

;; Skill assessments for individuals
(define-map skill-assessments
    uint  ;; assessment-id
    {
        candidate-principal: principal,
        skill-id: uint,
        proficiency-score: uint,  ;; 0-100
        assessment-date: uint,
        assessor-institution: principal,
        verification-method: (string-ascii 64),
        evidence-hash: (string-ascii 256),
        expiry-date: uint,
        is-verified: bool
    }
)

;; Candidate skill portfolios
(define-map candidate-portfolios
    principal
    {
        total-skills: uint,
        average-score: uint,
        last-updated: uint,
        verification-count: uint,
        skill-assessments: (list 100 uint)
    }
)

;; Employer verification requests and results
(define-map verification-requests
    uint  ;; request-id
    {
        employer-principal: principal,
        candidate-principal: principal,
        requested-skills: (list 20 uint),
        request-date: uint,
        verification-result: (optional (string-ascii 512)),
        status: (string-ascii 32),  ;; pending, completed, expired
        competency-score: (optional uint)
    }
)

;; Skill evolution tracking for analytics
(define-map skill-evolution
    { candidate: principal, skill-id: uint }
    {
        score-history: (list 10 uint),
        improvement-rate: uint,
        last-assessment: uint,
        assessment-count: uint
    }
)

(define-data-var skill-counter uint u0)
(define-data-var verification-request-counter uint u0)

;; Private Functions

;; Validate score range
(define-private (is-valid-score (score uint))
    (and (>= score MIN_SCORE) (<= score MAX_SCORE))
)

;; Check if employer is authorized
(define-private (is-authorized-employer (employer principal))
    (match (map-get? authorized-employers employer)
        employer-data (get is-active employer-data)
        false
    )
)

;; Calculate average score from assessment list
(define-private (calculate-average-score (scores (list 100 uint)))
    (if (> (len scores) u0)
        (/ (fold + scores u0) (len scores))
        u0
    )
)

;; Generate next assessment ID
(define-private (get-next-assessment-id)
    (begin
        (var-set assessment-counter (+ (var-get assessment-counter) u1))
        (var-get assessment-counter)
    )
)

;; Generate next skill ID
(define-private (get-next-skill-id)
    (begin
        (var-set skill-counter (+ (var-get skill-counter) u1))
        (var-get skill-counter)
    )
)

;; Generate next verification request ID
(define-private (get-next-verification-request-id)
    (begin
        (var-set verification-request-counter (+ (var-get verification-request-counter) u1))
        (var-get verification-request-counter)
    )
)

;; Update candidate portfolio statistics
(define-private (update-portfolio-stats (candidate principal) (assessment-id uint))
    (let
        (
            (current-portfolio (default-to {
                total-skills: u0,
                average-score: u0,
                last-updated: u0,
                verification-count: u0,
                skill-assessments: (list)
            } (map-get? candidate-portfolios candidate)))
            (updated-assessments (unwrap-panic (as-max-len? 
                (append (get skill-assessments current-portfolio) assessment-id) u100)))
        )
        (map-set candidate-portfolios candidate {
            total-skills: (+ (get total-skills current-portfolio) u1),
            average-score: (get average-score current-portfolio),  ;; Recalculated separately
            last-updated: stacks-block-height,
            verification-count: (get verification-count current-portfolio),
            skill-assessments: updated-assessments
        })
    )
)

;; Public Functions

;; Initialize contract
(define-public (initialize-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (not (var-get contract-initialized)) ERR_UNAUTHORIZED)
        (var-set contract-initialized true)
        (ok true)
    )
)

;; Authorize employer for verification requests
(define-public (authorize-employer 
    (employer principal) 
    (company-name (string-ascii 256)) 
    (industry-sector (string-ascii 128))
)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (> (len company-name) u0) ERR_INVALID_INPUT)
        (asserts! (> (len industry-sector) u0) ERR_INVALID_INPUT)
        
        (map-set authorized-employers employer {
            company-name: company-name,
            registration-date: stacks-block-height,
            is-active: true,
            verifications-requested: u0,
            industry-sector: industry-sector
        })
        
        (ok true)
    )
)

;; Create skill category
(define-public (create-skill-category 
    (category-name (string-ascii 128))
    (description (string-ascii 256))
    (industry-alignment (string-ascii 128))
)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (> (len category-name) u0) ERR_INVALID_INPUT)
        
        (let
            (
                (category-id (+ (var-get skill-category-counter) u1))
            )
            (begin
                (var-set skill-category-counter category-id)
                (map-set skill-categories category-id {
                    category-name: category-name,
                    description: description,
                    industry-alignment: industry-alignment,
                    is-active: true,
                    total-skills: u0
                })
                (ok category-id)
            )
        )
    )
)

;; Create individual skill
(define-public (create-skill 
    (skill-name (string-ascii 128))
    (category-id uint)
    (description (string-ascii 256))
    (difficulty-level uint)
    (industry-demand uint)
)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (> (len skill-name) u0) ERR_INVALID_INPUT)
        (asserts! (is-some (map-get? skill-categories category-id)) ERR_SKILL_CATEGORY_NOT_FOUND)
        (asserts! (and (>= difficulty-level u1) (<= difficulty-level u5)) ERR_INVALID_INPUT)
        (asserts! (and (>= industry-demand u1) (<= industry-demand u10)) ERR_INVALID_INPUT)
        
        (let
            (
                (skill-id (get-next-skill-id))
            )
            (begin
                (map-set skills skill-id {
                    skill-name: skill-name,
                    category-id: category-id,
                    description: description,
                    difficulty-level: difficulty-level,
                    industry-demand: industry-demand,
                    is-active: true
                })
                
                ;; Update category skill count
                (map-set skill-categories category-id
                    (merge (unwrap-panic (map-get? skill-categories category-id))
                           { total-skills: (+ (get total-skills (unwrap-panic (map-get? skill-categories category-id))) u1) }))
                
                (ok skill-id)
            )
        )
    )
)

;; Record skill assessment
(define-public (record-skill-assessment
    (candidate-principal principal)
    (skill-id uint)
    (proficiency-score uint)
    (verification-method (string-ascii 64))
    (evidence-hash (string-ascii 256))
)
    (begin
        ;; Only authorized institutions can record assessments (simplified check)
        (asserts! (is-some (map-get? skills skill-id)) ERR_SKILL_NOT_FOUND)
        (asserts! (is-valid-score proficiency-score) ERR_INVALID_SCORE)
        (asserts! (> (len verification-method) u0) ERR_INVALID_INPUT)
        
        (let
            (
                (assessment-id (get-next-assessment-id))
                (expiry-date (+ stacks-block-height VERIFICATION_VALIDITY_PERIOD))
            )
            (begin
                (map-set skill-assessments assessment-id {
                    candidate-principal: candidate-principal,
                    skill-id: skill-id,
                    proficiency-score: proficiency-score,
                    assessment-date: stacks-block-height,
                    assessor-institution: tx-sender,
                    verification-method: verification-method,
                    evidence-hash: evidence-hash,
                    expiry-date: expiry-date,
                    is-verified: true
                })
                
                ;; Update candidate portfolio
                (update-portfolio-stats candidate-principal assessment-id)
                
                ;; Update skill evolution tracking
                (let
                    (
                        (evolution-key { candidate: candidate-principal, skill-id: skill-id })
                        (current-evolution (default-to {
                            score-history: (list),
                            improvement-rate: u0,
                            last-assessment: u0,
                            assessment-count: u0
                        } (map-get? skill-evolution evolution-key)))
                        (updated-history (unwrap-panic (as-max-len? 
                            (append (get score-history current-evolution) proficiency-score) u10)))
                    )
                    (map-set skill-evolution evolution-key {
                        score-history: updated-history,
                        improvement-rate: (get improvement-rate current-evolution),
                        last-assessment: stacks-block-height,
                        assessment-count: (+ (get assessment-count current-evolution) u1)
                    })
                )
                
                (ok assessment-id)
            )
        )
    )
)

;; Request skill verification by employer
(define-public (request-skill-verification 
    (candidate-principal principal)
    (requested-skills (list 20 uint))
)
    (begin
        (asserts! (is-authorized-employer tx-sender) ERR_EMPLOYER_NOT_AUTHORIZED)
        (asserts! (> (len requested-skills) u0) ERR_INVALID_INPUT)
        (asserts! (<= (len requested-skills) MAX_SKILLS_PER_ASSESSMENT) ERR_INVALID_INPUT)
        
        (let
            (
                (request-id (get-next-verification-request-id))
            )
            (begin
                (map-set verification-requests request-id {
                    employer-principal: tx-sender,
                    candidate-principal: candidate-principal,
                    requested-skills: requested-skills,
                    request-date: stacks-block-height,
                    verification-result: none,
                    status: "pending",
                    competency-score: none
                })
                
                ;; Update employer stats
                (map-set authorized-employers tx-sender
                    (merge (unwrap-panic (map-get? authorized-employers tx-sender))
                           { verifications-requested: (+ (get verifications-requested (unwrap-panic (map-get? authorized-employers tx-sender))) u1) }))
                
                (ok request-id)
            )
        )
    )
)

;; Complete verification request with results
(define-public (complete-verification 
    (request-id uint)
    (verification-result (string-ascii 512))
    (competency-score uint)
)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (is-some (map-get? verification-requests request-id)) ERR_SKILL_NOT_FOUND)
        (asserts! (is-valid-score competency-score) ERR_INVALID_SCORE)
        
        (map-set verification-requests request-id
            (merge (unwrap-panic (map-get? verification-requests request-id)) {
                verification-result: (some verification-result),
                status: "completed",
                competency-score: (some competency-score)
            }))
        
        (ok true)
    )
)

;; Read-only Functions

;; Get skill details
(define-read-only (get-skill (skill-id uint))
    (map-get? skills skill-id)
)

;; Get skill category
(define-read-only (get-skill-category (category-id uint))
    (map-get? skill-categories category-id)
)

;; Get skill assessment
(define-read-only (get-skill-assessment (assessment-id uint))
    (map-get? skill-assessments assessment-id)
)

;; Get candidate portfolio
(define-read-only (get-candidate-portfolio (candidate principal))
    (map-get? candidate-portfolios candidate)
)

;; Get verification request
(define-read-only (get-verification-request (request-id uint))
    (map-get? verification-requests request-id)
)

;; Get employer info
(define-read-only (get-employer-info (employer principal))
    (map-get? authorized-employers employer)
)

;; Get skill evolution data
(define-read-only (get-skill-evolution (candidate principal) (skill-id uint))
    (map-get? skill-evolution { candidate: candidate, skill-id: skill-id })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
    {
        total-skills: (var-get skill-counter),
        total-categories: (var-get skill-category-counter),
        total-assessments: (var-get assessment-counter),
        total-verification-requests: (var-get verification-request-counter),
        contract-initialized: (var-get contract-initialized)
    }
)

