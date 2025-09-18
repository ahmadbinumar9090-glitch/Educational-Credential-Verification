;; Educational Credential Issuance Smart Contract
;; Manages the secure issuance and storage of educational certificates and achievements
;; on the Stacks blockchain with comprehensive authorization and audit functionality

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_CREDENTIAL_EXISTS (err u101))
(define-constant ERR_CREDENTIAL_NOT_FOUND (err u102))
(define-constant ERR_INVALID_INPUT (err u103))
(define-constant ERR_INSTITUTION_NOT_AUTHORIZED (err u104))
(define-constant ERR_CREDENTIAL_REVOKED (err u105))
(define-constant ERR_BATCH_SIZE_EXCEEDED (err u106))
(define-constant MAX_BATCH_SIZE u50)
(define-constant MAX_STRING_LENGTH u256)

;; Data Variables
(define-data-var credential-counter uint u0)
(define-data-var contract-initialized bool false)

;; Data Maps
;; Authorized institutions mapping
(define-map authorized-institutions
    principal
    {
        institution-name: (string-ascii 256),
        registration-date: uint,
        is-active: bool,
        credentials-issued: uint,
        authority-level: uint
    }
)

;; Credentials storage with comprehensive metadata
(define-map credentials
    uint  ;; credential-id
    {
        student-principal: principal,
        issuer-institution: principal,
        credential-type: (string-ascii 128),
        subject-area: (string-ascii 128),
        achievement-level: (string-ascii 64),
        grade-score: (string-ascii 32),
        issue-date: uint,
        expiry-date: (optional uint),
        is-revoked: bool,
        metadata-hash: (string-ascii 256),
        verification-count: uint
    }
)

;; Student credentials index for quick lookup
(define-map student-credentials
    principal
    (list 100 uint)
)

;; Institution credentials index
(define-map institution-credentials
    principal
    (list 1000 uint)
)

;; Audit trail for all credential operations
(define-map audit-trail
    uint  ;; operation-id
    {
        operation-type: (string-ascii 32),
        credential-id: (optional uint),
        actor: principal,
        timestamp: uint,
        details: (string-ascii 256)
    }
)

(define-data-var audit-counter uint u0)

;; Private Functions

;; Validate string length
(define-private (is-valid-string (input (string-ascii 256)))
    (and
        (> (len input) u0)
        (<= (len input) MAX_STRING_LENGTH)
    )
)

;; Check if institution is authorized and active
(define-private (is-authorized-institution (institution principal))
    (match (map-get? authorized-institutions institution)
        institution-data (get is-active institution-data)
        false
    )
)

;; Generate next credential ID
(define-private (get-next-credential-id)
    (begin
        (var-set credential-counter (+ (var-get credential-counter) u1))
        (var-get credential-counter)
    )
)

;; Add audit entry
(define-private (add-audit-entry (operation (string-ascii 32)) (cred-id (optional uint)) (details (string-ascii 256)))
    (let
        (
            (audit-id (+ (var-get audit-counter) u1))
        )
        (begin
            (var-set audit-counter audit-id)
            (map-set audit-trail audit-id {
                operation-type: operation,
                credential-id: cred-id,
                actor: tx-sender,
                timestamp: stacks-block-height,
                details: details
            })
            (ok audit-id)
        )
    )
)

;; Update student credential list
(define-private (add-credential-to-student (student principal) (credential-id uint))
    (let
        (
            (current-list (default-to (list) (map-get? student-credentials student)))
        )
        (map-set student-credentials student (unwrap-panic (as-max-len? (append current-list credential-id) u100)))
    )
)

;; Update institution credential list
(define-private (add-credential-to-institution (institution principal) (credential-id uint))
    (let
        (
            (current-list (default-to (list) (map-get? institution-credentials institution)))
        )
        (map-set institution-credentials institution (unwrap-panic (as-max-len? (append current-list credential-id) u1000)))
    )
)

;; Public Functions

;; Initialize contract (can only be called once by contract owner)
(define-public (initialize-contract)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (not (var-get contract-initialized)) ERR_UNAUTHORIZED)
        (var-set contract-initialized true)
        (unwrap-panic (add-audit-entry "INIT" none "Contract initialized"))
        (ok true)
    )
)

;; Authorize educational institution
(define-public (authorize-institution (institution principal) (name (string-ascii 256)) (authority-level uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (is-valid-string name) ERR_INVALID_INPUT)
        (asserts! (and (>= authority-level u1) (<= authority-level u5)) ERR_INVALID_INPUT)
        
        (map-set authorized-institutions institution {
            institution-name: name,
            registration-date: stacks-block-height,
            is-active: true,
            credentials-issued: u0,
            authority-level: authority-level
        })
        
        (unwrap-panic (add-audit-entry "AUTH_INST" none 
            "Institution authorization granted"))
        (ok true)
    )
)

;; Revoke institution authorization
(define-public (revoke-institution (institution principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (is-some (map-get? authorized-institutions institution)) ERR_CREDENTIAL_NOT_FOUND)
        
        (map-set authorized-institutions institution 
            (merge (unwrap-panic (map-get? authorized-institutions institution)) 
                   { is-active: false }))
        
        (unwrap-panic (add-audit-entry "REVOKE_INST" none "Institution authorization revoked"))
        (ok true)
    )
)

;; Issue single credential
(define-public (issue-credential 
    (student-principal principal)
    (credential-type (string-ascii 128))
    (subject-area (string-ascii 128))
    (achievement-level (string-ascii 64))
    (grade-score (string-ascii 32))
    (expiry-date (optional uint))
    (metadata-hash (string-ascii 256))
)
    (let
        (
            (credential-id (get-next-credential-id))
            (issuer tx-sender)
        )
        (begin
            (asserts! (is-authorized-institution issuer) ERR_INSTITUTION_NOT_AUTHORIZED)
            (asserts! (and 
                (is-valid-string credential-type)
                (is-valid-string subject-area)
                (is-valid-string achievement-level)
                (is-valid-string metadata-hash)
            ) ERR_INVALID_INPUT)
            
            ;; Store credential
            (map-set credentials credential-id {
                student-principal: student-principal,
                issuer-institution: issuer,
                credential-type: credential-type,
                subject-area: subject-area,
                achievement-level: achievement-level,
                grade-score: grade-score,
                issue-date: stacks-block-height,
                expiry-date: expiry-date,
                is-revoked: false,
                metadata-hash: metadata-hash,
                verification-count: u0
            })
            
            ;; Update indexes
            (add-credential-to-student student-principal credential-id)
            (add-credential-to-institution issuer credential-id)
            
            ;; Update institution stats
            (map-set authorized-institutions issuer
                (merge (unwrap-panic (map-get? authorized-institutions issuer))
                       { credentials-issued: (+ (get credentials-issued (unwrap-panic (map-get? authorized-institutions issuer))) u1) }))
            
            ;; Add audit entry
            (unwrap-panic (add-audit-entry "ISSUE" (some credential-id) 
                "Credential successfully issued"))
            
            (ok credential-id)
        )
    )
)

;; Verify credential and increment verification count
(define-public (verify-credential (credential-id uint))
    (match (map-get? credentials credential-id)
        credential
        (begin
            (asserts! (not (get is-revoked credential)) ERR_CREDENTIAL_REVOKED)
            
            ;; Check expiry if set
            (match (get expiry-date credential)
                expiry (asserts! (< stacks-block-height expiry) ERR_CREDENTIAL_REVOKED)
                true
            )
            
            ;; Update verification count
            (map-set credentials credential-id
                (merge credential { verification-count: (+ (get verification-count credential) u1) }))
            
            (unwrap-panic (add-audit-entry "VERIFY" (some credential-id) "Credential verified"))
            (ok credential)
        )
        ERR_CREDENTIAL_NOT_FOUND
    )
)

;; Revoke credential
(define-public (revoke-credential (credential-id uint) (reason (string-ascii 256)))
    (match (map-get? credentials credential-id)
        credential
        (begin
            (asserts! (is-eq tx-sender (get issuer-institution credential)) ERR_UNAUTHORIZED)
            (asserts! (not (get is-revoked credential)) ERR_CREDENTIAL_REVOKED)
            
            (map-set credentials credential-id
                (merge credential { is-revoked: true }))
            
            (unwrap-panic (add-audit-entry "REVOKE" (some credential-id) reason))
            (ok true)
        )
        ERR_CREDENTIAL_NOT_FOUND
    )
)

;; Read-only Functions

;; Get credential details
(define-read-only (get-credential (credential-id uint))
    (map-get? credentials credential-id)
)

;; Get student credentials
(define-read-only (get-student-credentials (student principal))
    (default-to (list) (map-get? student-credentials student))
)

;; Get institution details
(define-read-only (get-institution-info (institution principal))
    (map-get? authorized-institutions institution)
)

;; Get institution credentials
(define-read-only (get-institution-credentials (institution principal))
    (default-to (list) (map-get? institution-credentials institution))
)

;; Get audit entry
(define-read-only (get-audit-entry (audit-id uint))
    (map-get? audit-trail audit-id)
)

;; Get contract stats
(define-read-only (get-contract-stats)
    {
        total-credentials: (var-get credential-counter),
        total-audit-entries: (var-get audit-counter),
        contract-initialized: (var-get contract-initialized)
    }
)

