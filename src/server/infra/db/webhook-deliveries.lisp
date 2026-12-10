(defpackage #:koya-server/infra/db/webhook-deliveries
  (:use #:cl)
  (:import-from #:koya-core/data #:blank-p)
  (:import-from #:koya-server/infra/db/connection #:exec #:fetch #:fetch-value #:col)
  (:import-from #:koya-server/infra/db/sql #:sql #:bound #:fragment #:all-of)
  (:import-from #:koya-server/domain/webhook-delivery
                #:make-delivery)
  (:import-from #:koya-core/ulid
                #:make-ulid)
  (:import-from #:koya-core/time
                #:now-iso)
  (:import-from #:koya-server/usecases/ports/webhooks
                #:+deliveries-kept+ #:record-delivery #:list-deliveries #:count-deliveries
                #:delivery-labels #:delivery-models)
  (:export #:+max-response-chars+))
(in-package #:koya-server/infra/db/webhook-deliveries)

(defparameter +max-response-chars+ 4000)

(defun row->delivery (row)
  (make-delivery :id (col row "id") :space (col row "space") :label (col row "label")
                 :url (col row "url") :model (col row "model") :event (col row "event")
                 :content-id (col row "content_id")
                 :ok (plusp (or (col row "ok") 0))
                 :status (col row "status") :response (col row "response")
                 :error (col row "error") :duration-ms (col row "duration_ms")
                 :created-at (col row "created_at")))

(defun clip (text)
  (cond ((null text) "")
        ((stringp text)
         (if (> (length text) +max-response-chars+)
             (concatenate 'string (subseq text 0 +max-response-chars+)
                          (format nil "~%… (only the first ~a characters are kept)" +max-response-chars+))
             text))
        ((and (typep text 'sequence) (zerop (length text))) "")
        ((typep text 'sequence) "<not text>")
        (t (princ-to-string text))))

(defmethod record-delivery (space &key label url model event content-id ok status response error duration-ms)
  (let ((id (make-ulid)))
    (exec "INSERT INTO webhook_deliveries
             (id, space, label, url, model, event, content_id, ok, status, response, error, duration_ms, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
          id space (or label "") (or url "") (or model "") (or event "") (or content-id "")
          (if ok 1 0) status (clip response) (clip error) duration-ms (now-iso))
    (exec "DELETE FROM webhook_deliveries
            WHERE space = ?
              AND id NOT IN (SELECT id FROM webhook_deliveries WHERE space = ? ORDER BY id DESC LIMIT ?)"
          space space +deliveries-kept+)
    id))

(defun deliveries-where (space label model)
  (all-of (list (sql "space = ?" space)
                (unless (blank-p label) (sql "label = ?" label))
                (unless (blank-p model) (sql "model = ?" model)))))

(defmethod list-deliveries (space &key label model (limit 50))
  (mapcar #'row->delivery
          (fetch (fragment "SELECT * FROM webhook_deliveries WHERE ~a ORDER BY id DESC LIMIT ~a"
                           (deliveries-where space label model) (bound limit)))))

(defmethod count-deliveries (space &key label model)
  (fetch-value (fragment "SELECT COUNT(*) FROM webhook_deliveries WHERE ~a" (deliveries-where space label model))))

(defun distinct-column (space column)
  (remove "" (mapcar #'second
                     (fetch (fragment "SELECT DISTINCT ~a FROM webhook_deliveries WHERE space = ~a ORDER BY ~a"
                                      column (bound space) column)))
          :test #'string=))

(defmethod delivery-labels (space)
  (distinct-column space (sql "label")))

(defmethod delivery-models (space)
  (distinct-column space (sql "model")))
