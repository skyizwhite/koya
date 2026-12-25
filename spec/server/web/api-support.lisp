(defpackage #:koya-spec/server/web/api-support
  (:use #:cl #:rove)
  (:import-from #:koya-server/usecases/schema #:replace-schema)
  (:import-from #:koya-spec/server/web/requests #:send)
  (:import-from #:koya-server/infra/db/connection #:connect-db #:disconnect-db #:exec)
  (:import-from #:koya-server/infra/db/migrations #:migrate)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-server/usecases/keys #:create-delivery-key #:create-management-key)
  (:import-from #:koya-server/usecases/webhooks #:*webhook-async*)
  (:import-from #:koya-spec/server/fake-webhooks #:*webhook-sender*)
  (:import-from #:koya-spec/server/overrides #:override #:restore-overrides)
  (:import-from #:koya-server/web/app #:*app*)
  (:import-from #:koya-core/schema #:make-field #:make-model #:make-schema #:make-webhook)
  (:import-from #:koya-core/json #:parse-json #:json-parse-error #:to-json #:jget)
  (:import-from #:koya-spec/server/usecases/media #:media-root #:multipart-body)
  (:export #:*secret* #:*management-key* #:*api-key* #:*webhooks* #:test-schema #:request #:admin #:admin-upload #:delivery #:webhook-events #:setup-api #:teardown-api #:reset-api))
(in-package #:koya-spec/server/web/api-support)

(defparameter *secret* "test-secret-long-enough-to-log-in-with")

(defvar *management-key* nil)

(defvar *api-key* nil)

(defvar *webhooks* '())

(defun test-schema ()
  (make-schema :webhooks (list (make-webhook "hook" "https://example.com/hook"))
               :models (list (make-model "blog" :list (list (make-field :title :text :required t :unique t)
                                                            (make-field :body :richtext)
                                                            (make-field :featured :boolean :default t)
                                                            (make-field :tags :reference :model "tag" :many t)
                                                            (make-field :cover :media)))
                             (make-model "tag" :list (list (make-field :name :text :required t)))
                             (make-model "about" :object (list (make-field :body :richtext))))))

(defun json-of (text)
  (and (plusp (length text)) (handler-case (parse-json text) (json-parse-error () nil))))

(defun request (method path &key query body raw (content-type "application/json") headers)
  (let ((content (if body (to-json body) raw)))
    (multiple-value-bind (status answer response-headers)
        (send method path :query query :headers headers :content content :content-type (and content content-type))
      (if (pathnamep answer)
          (values status response-headers answer)
          (values status (json-of answer) answer)))))

(defun admin (method path &key body query)
  (request method path :query query :body body
                       :headers `(("authorization" . ,(format nil "Bearer ~a" *management-key*)))))

(defun admin-upload (path parts)
  (multiple-value-bind (octets content-type) (multipart-body parts)
    (multiple-value-bind (status text)
        (send :post path :content octets :content-type content-type
                         :headers `(("authorization" . ,(format nil "Bearer ~a" *management-key*))))
      (values status (json-of text)))))

(defun delivery (path &key query (key *api-key*))
  (request :get path :query query :headers (and key `(("authorization" . ,(format nil "Bearer ~a" key))))))

(defun webhook-events () (mapcar (lambda (w) (jget (second w) "event")) (reverse *webhooks*)))

(defun setup-api ()
  (override "KOYA_SECRET" *secret*)
  (override "KOYA_BASE_URL" "http://localhost:3000")
  (override "KOYA_MEDIA_DIR" (namestring (media-root)))
  (setf *app* nil)
  (connect-db ":memory:")
  (migrate)
  (create-space "website")
  (create-space "other")
  (replace-schema "website" (test-schema))
  (setf *api-key* (create-delivery-key "website" :label "test"))
  (setf *management-key* (create-management-key "website" :label "test"))
  (override '*webhook-async* nil)
  (override '*webhook-sender* (lambda (url payload headers)
                               (push (list url (parse-json payload) headers) *webhooks*)
                               (values 200 "{\"revalidated\":true}" nil))))

(defun teardown-api ()
  (disconnect-db)
  (setf *app* nil)
  (restore-overrides))

(defun reset-api ()
  (exec "DELETE FROM contents")
  (exec "DELETE FROM webhook_deliveries")
  (setf *webhooks* '()))
