(defpackage #:koya-spec/server/web/api-support
  (:use #:cl #:rove)
  (:import-from #:koya-server/usecases/schema #:replace-schema)
  (:import-from #:koya-server/web/app #:app)
  (:import-from #:koya-server/infra/db/connection #:connect-db #:exec)
  (:import-from #:koya-server/infra/db/migrations #:migrate)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-server/usecases/keys #:create-delivery-key #:create-management-key)
  (:import-from #:koya-server/usecases/webhooks #:*webhook-async*)
  (:import-from #:koya-spec/server/fake-webhooks #:*webhook-sender*)
  (:import-from #:koya-core/schema #:make-field #:make-model #:make-schema #:make-webhook)
  (:import-from #:koya-core/json #:parse-json #:json-parse-error #:to-json #:jget)
  (:import-from #:alexandria #:alist-hash-table)
  (:import-from #:babel #:string-to-octets)
  (:import-from #:flexi-streams #:make-in-memory-input-stream)
  (:import-from #:koya-spec/server/usecases/media #:*media-root* #:multipart-body)
  (:export #:*secret* #:*management-key* #:*api-key* #:*webhooks* #:test-schema #:request #:admin #:admin-upload #:delivery #:webhook-events #:setup-api #:reset-api))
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

(defun request (method path &key query body raw (content-type "application/json") headers)
  (let ((env (list :request-method method :script-name "" :path-info path :query-string query
                   :server-name "localhost" :server-port 3000 :server-protocol :http/1.1
                   :request-uri (format nil "~a~@[?~a~]" path query) :url-scheme "http" :remote-addr "127.0.0.1"
                   :headers (alist-hash-table headers :test 'equal)
                   :content-type nil :content-length nil :raw-body nil)))
    (when (or body raw)
      (let ((octets (cond (body (string-to-octets (to-json body) :encoding :utf-8))
                          ((stringp raw) (string-to-octets raw :encoding :utf-8))
                          (t raw))))
        (setf (getf env :content-type) content-type
              (getf env :content-length) (length octets)
              (getf env :raw-body) (make-in-memory-input-stream octets))))
    (destructuring-bind (status response-headers body) (funcall (app) env)
      (if (pathnamep body)
          (values status response-headers body)
          (let ((text (apply #'concatenate 'string (if (listp body) body (list body)))))
            (values status (and (plusp (length text)) (handler-case (parse-json text) (json-parse-error () nil))) text))))))

(defun admin (method path &key body query)
  (request method path :query query :body body
                       :headers `(("authorization" . ,(format nil "Bearer ~a" *management-key*)))))

(defun admin-upload (path parts)
  (multiple-value-bind (octets content-type) (multipart-body parts)
    (let ((env (list :request-method :post :script-name "" :path-info path :query-string nil
                     :server-name "localhost" :server-port 3000 :server-protocol :http/1.1
                     :request-uri path :url-scheme "http" :remote-addr "127.0.0.1"
                     :headers (alist-hash-table `(("authorization" . ,(format nil "Bearer ~a" *management-key*))) :test 'equal)
                     :content-type content-type :content-length (length octets)
                     :raw-body (make-in-memory-input-stream octets))))
      (destructuring-bind (status headers body) (funcall (app) env)
        (declare (ignore headers))
        (let ((text (apply #'concatenate 'string (if (listp body) body (list body)))))
          (values status (and (plusp (length text)) (handler-case (parse-json text) (json-parse-error () nil)))))))))

(defun delivery (path &key query (key *api-key*))
  (request :get path :query query :headers (and key `(("authorization" . ,(format nil "Bearer ~a" key))))))

(defun webhook-events () (mapcar (lambda (w) (jget (second w) "event")) (reverse *webhooks*)))

(defun setup-api ()
  (setf (uiop:getenv "KOYA_SECRET") *secret*)
  (setf (uiop:getenv "KOYA_BASE_URL") "http://localhost:3000")
  (setf (uiop:getenv "KOYA_MEDIA_DIR") (namestring *media-root*))
  (connect-db ":memory:")
  (migrate)
  (create-space "website")
  (create-space "other")
  (replace-schema "website" (test-schema))
  (setf *api-key* (create-delivery-key "website" :label "test"))
  (setf *management-key* (create-management-key "website" :label "test"))
  (setf *webhook-async* nil)
  (setf *webhook-sender* (lambda (url payload headers)
                           (push (list url (parse-json payload) headers) *webhooks*)
                           (values 200 "{\"revalidated\":true}" nil))))

(defun reset-api ()
  (exec "DELETE FROM contents")
  (exec "DELETE FROM webhook_deliveries")
  (setf *webhooks* '()))
