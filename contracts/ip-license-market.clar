;; IP License Market
;; Decentralized marketplace for intellectual property licensing
;; Enables inventors to monetize patents, trademarks, and copyrights
;; with automated royalty distribution and secure transactions

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_AMOUNT (err u400))
(define-constant ERR_INSUFFICIENT_FUNDS (err u402))
(define-constant ERR_EXPIRED_LICENSE (err u410))
(define-constant ERR_INVALID_TERRITORY (err u411))
(define-constant ERR_IP_NOT_ACTIVE (err u412))

;; Platform fees (in basis points, 100 = 1%)
(define-constant PLATFORM_FEE u250) ;; 2.5%

;; Data Variables
(define-data-var next-ip-id uint u1)
(define-data-var next-license-id uint u1)
(define-data-var total-platform-fees uint u0)

;; IP Asset Structure
(define-map ip-assets uint {
  owner: principal,
  title: (string-ascii 256),
  category: (string-ascii 64),
  description: (string-ascii 1024),
  license-fee: uint,
  royalty-rate: uint, ;; in basis points
  territory: (string-ascii 64),
  duration: uint, ;; in blocks
  is-active: bool,
  created-at: uint,
  total-earnings: uint,
  license-count: uint
})

;; License Structure
(define-map licenses uint {
  ip-id: uint,
  licensee: principal,
  territory: (string-ascii 64),
  start-block: uint,
  end-block: uint,
  fee-paid: uint,
  royalties-paid: uint,
  is-active: bool
})

;; Royalty Tracking
(define-map royalty-balances { ip-id: uint, licensee: principal } uint)

;; User IP Count
(define-map user-ip-count principal uint)

;; User License Count  
(define-map user-license-count principal uint)

;; Territory validation
(define-map valid-territories (string-ascii 64) bool)

;; Category validation
(define-map valid-categories (string-ascii 64) bool)

;; Private Functions

(define-private (is-valid-territory (territory (string-ascii 64)))
  (default-to false (map-get? valid-territories territory))
)

(define-private (is-valid-category (category (string-ascii 64)))
  (default-to false (map-get? valid-categories category))
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM_FEE) u10000)
)

(define-private (increment-ip-count (user principal))
  (let ((current-count (default-to u0 (map-get? user-ip-count user))))
    (map-set user-ip-count user (+ current-count u1))
  )
)

(define-private (increment-license-count (user principal))
  (let ((current-count (default-to u0 (map-get? user-license-count user))))
    (map-set user-license-count user (+ current-count u1))
  )
)

(define-private (is-license-valid (license-id uint))
  (let ((license-data (map-get? licenses license-id)))
    (match license-data
      license (and 
        (get is-active license)
        (<= block-height (get end-block license))
      )
      false
    )
  )
)

;; Public Functions

;; Initialize valid territories and categories
(define-public (initialize-platform)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    ;; Set valid territories
    (map-set valid-territories "Global" true)
    (map-set valid-territories "US" true)
    (map-set valid-territories "EU" true)
    (map-set valid-territories "Asia" true)
    (map-set valid-territories "Americas" true)
    
    ;; Set valid categories
    (map-set valid-categories "Technology" true)
    (map-set valid-categories "Pharmaceutical" true)
    (map-set valid-categories "Entertainment" true)
    (map-set valid-categories "Industrial" true)
    (map-set valid-categories "Software" true)
    
    (ok true)
  )
)

;; Register new IP asset
(define-public (register-ip 
  (title (string-ascii 256))
  (category (string-ascii 64))
  (description (string-ascii 1024))
  (license-fee uint)
  (royalty-rate uint)
  (territory (string-ascii 64))
  (duration uint)
)
  (let ((ip-id (var-get next-ip-id)))
    (asserts! (> license-fee u0) ERR_INVALID_AMOUNT)
    (asserts! (<= royalty-rate u10000) ERR_INVALID_AMOUNT) ;; Max 100%
    (asserts! (is-valid-territory territory) ERR_INVALID_TERRITORY)
    (asserts! (is-valid-category category) ERR_INVALID_AMOUNT)
    (asserts! (> duration u0) ERR_INVALID_AMOUNT)
    
    (map-set ip-assets ip-id {
      owner: tx-sender,
      title: title,
      category: category,
      description: description,
      license-fee: license-fee,
      royalty-rate: royalty-rate,
      territory: territory,
      duration: duration,
      is-active: true,
      created-at: block-height,
      total-earnings: u0,
      license-count: u0
    })
    
    (increment-ip-count tx-sender)
    (var-set next-ip-id (+ ip-id u1))
    
    (print {
      event: "ip-registered",
      ip-id: ip-id,
      owner: tx-sender,
      title: title,
      category: category
    })
    
    (ok ip-id)
  )
)

;; License an IP asset
(define-public (license-ip 
  (ip-id uint)
  (territory (string-ascii 64))
  (duration uint)
)
  (let (
    (ip-data (unwrap! (map-get? ip-assets ip-id) ERR_NOT_FOUND))
    (license-id (var-get next-license-id))
    (license-fee (get license-fee ip-data))
    (platform-fee (calculate-platform-fee license-fee))
    (owner-payment (- license-fee platform-fee))
  )
    (asserts! (get is-active ip-data) ERR_IP_NOT_ACTIVE)
    (asserts! (not (is-eq tx-sender (get owner ip-data))) ERR_UNAUTHORIZED)
    (asserts! (is-valid-territory territory) ERR_INVALID_TERRITORY)
    (asserts! (> duration u0) ERR_INVALID_AMOUNT)
    
    ;; Transfer license fee
    (try! (stx-transfer? license-fee tx-sender (as-contract tx-sender)))
    
    ;; Transfer payment to IP owner
    (try! (as-contract (stx-transfer? owner-payment tx-sender (get owner ip-data))))
    
    ;; Update platform fees
    (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
    
    ;; Create license
    (map-set licenses license-id {
      ip-id: ip-id,
      licensee: tx-sender,
      territory: territory,
      start-block: block-height,
      end-block: (+ block-height duration),
      fee-paid: license-fee,
      royalties-paid: u0,
      is-active: true
    })
    
    ;; Update IP asset stats
    (map-set ip-assets ip-id (merge ip-data {
      total-earnings: (+ (get total-earnings ip-data) owner-payment),
      license-count: (+ (get license-count ip-data) u1)
    }))
    
    (increment-license-count tx-sender)
    (var-set next-license-id (+ license-id u1))
    
    (print {
      event: "ip-licensed",
      ip-id: ip-id,
      license-id: license-id,
      licensee: tx-sender,
      fee-paid: license-fee
    })
    
    (ok license-id)
  )
)

;; Pay royalties
(define-public (pay-royalties (license-id uint) (amount uint))
  (let (
    (license-data (unwrap! (map-get? licenses license-id) ERR_NOT_FOUND))
    (ip-data (unwrap! (map-get? ip-assets (get ip-id license-data)) ERR_NOT_FOUND))
    (platform-fee (calculate-platform-fee amount))
    (owner-payment (- amount platform-fee))
  )
    (asserts! (is-eq tx-sender (get licensee license-data)) ERR_UNAUTHORIZED)
    (asserts! (is-license-valid license-id) ERR_EXPIRED_LICENSE)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    ;; Transfer royalty payment
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Transfer payment to IP owner
    (try! (as-contract (stx-transfer? owner-payment tx-sender (get owner ip-data))))
    
    ;; Update platform fees
    (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
    
    ;; Update license royalties
    (map-set licenses license-id (merge license-data {
      royalties-paid: (+ (get royalties-paid license-data) amount)
    }))
    
    ;; Update IP earnings
    (map-set ip-assets (get ip-id license-data) (merge ip-data {
      total-earnings: (+ (get total-earnings ip-data) owner-payment)
    }))
    
    ;; Update royalty balance tracking
    (let ((current-balance (default-to u0 (map-get? royalty-balances {
      ip-id: (get ip-id license-data),
      licensee: tx-sender
    }))))
      (map-set royalty-balances {
        ip-id: (get ip-id license-data),
        licensee: tx-sender
      } (+ current-balance amount))
    )
    
    (print {
      event: "royalties-paid",
      license-id: license-id,
      amount: amount,
      licensee: tx-sender
    })
    
    (ok true)
  )
)

;; Deactivate IP asset (only owner)
(define-public (deactivate-ip (ip-id uint))
  (let ((ip-data (unwrap! (map-get? ip-assets ip-id) ERR_NOT_FOUND)))
    (asserts! (is-eq tx-sender (get owner ip-data)) ERR_UNAUTHORIZED)
    
    (map-set ip-assets ip-id (merge ip-data { is-active: false }))
    
    (print {
      event: "ip-deactivated",
      ip-id: ip-id,
      owner: tx-sender
    })
    
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-ip-asset (ip-id uint))
  (map-get? ip-assets ip-id)
)

(define-read-only (get-license (license-id uint))
  (map-get? licenses license-id)
)

(define-read-only (get-user-ip-count (user principal))
  (default-to u0 (map-get? user-ip-count user))
)

(define-read-only (get-user-license-count (user principal))
  (default-to u0 (map-get? user-license-count user))
)

(define-read-only (get-royalty-balance (ip-id uint) (licensee principal))
  (default-to u0 (map-get? royalty-balances { ip-id: ip-id, licensee: licensee }))
)

(define-read-only (get-platform-stats)
  {
    total-ips: (- (var-get next-ip-id) u1),
    total-licenses: (- (var-get next-license-id) u1),
    total-platform-fees: (var-get total-platform-fees)
  }
)

(define-read-only (is-territory-valid (territory (string-ascii 64)))
  (is-valid-territory territory)
)

(define-read-only (is-category-valid (category (string-ascii 64)))
  (is-valid-category category)
)

