(defpackage #:koya-spec/server/web/api/inquiries
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/web/api-support
                #:*api-key* #:*management-key* #:test-schema #:request #:setup-api #:reset-api)
  (:import-from #:koya-server/infra/db/connection #:disconnect-db #:exec)
  (:import-from #:koya-server/usecases/schema #:replace-schema)
  (:import-from #:koya-server/usecases/keys #:create-inquiry-key)
  (:import-from #:koya-server/usecases/ports/inquiries #:model-inquiries)
  (:import-from #:koya-server/domain/inquiry #:inquiry-id)
  (:import-from #:koya-core/schema #:make-field #:make-model #:make-schema #:schema-models)
  (:import-from #:koya-core/json #:jobject #:jget #:jkeys))
(in-package #:koya-spec/server/web/api/inquiries)

(defvar *inquiry-key*)

(setup
  (setup-api)
  (replace-schema "website"
                  (make-schema :models (append (schema-models (test-schema))
                                               (list (make-model "contact" :inquiry
                                                                 (list (make-field :email :text :required t))
                                                                 :statuses '("New"))))))
  (setf *inquiry-key* (create-inquiry-key "website" :label "form")))

(teardown (disconnect-db))

(defhook :before (reset-api) (exec "DELETE FROM inquiries"))

(defun bearer (key) `(("authorization" . ,(format nil "Bearer ~a" key))))

(defun send-inquiry (path data &key (key *inquiry-key*))
  (request :post path :body (jobject "data" data) :headers (and key (bearer key))))

(deftest a-site-sends-an-inquiry
  (multiple-value-bind (status json) (send-inquiry "/api/v1/website/inquiries/contact" (jobject "email" "a@example.com"))
    (ok (= status 201))
    (ok (equal (jkeys json) '("id")) "the answer is the id alone")
    (ok (string= (jget json "id") (inquiry-id (first (model-inquiries "website" "contact"))))))
  (multiple-value-bind (status json) (send-inquiry "/api/v1/website/inquiries/contact" (jobject "email" ""))
    (ok (= status 422))
    (ok (string= (jget (aref (jget json "error" "details") 0) "field") "email") "one that does not fit names its fields"))
  (multiple-value-bind (status json) (send-inquiry "/api/v1/website/inquiries/blog" (jobject "title" "Hi"))
    (ok (= status 404) "a model that is no inquiry model takes none")
    (ok (string= (jget json "error" "code") "not_found"))))

(deftest only-an-inquiry-key-sends-an-inquiry
  (let ((path "/api/v1/website/inquiries/contact")
        (data (jobject "email" "a@example.com")))
    (multiple-value-bind (status json) (send-inquiry path data :key nil)
      (ok (= status 401))
      (ok (search "inquiry key" (jget json "error" "message")) "it says which key it takes"))
    (ok (= 401 (send-inquiry path data :key *api-key*)) "a delivery key reads, and sends nothing")
    (ok (= 401 (send-inquiry path data :key *management-key*)) "nor does a management key")
    (multiple-value-bind (status json) (send-inquiry "/api/v1/other/inquiries/contact" data)
      (ok (= status 403) "an inquiry key sends to its own space only")
      (ok (string= (jget json "error" "code") "forbidden")))
    (ok (null (model-inquiries "website" "contact")) "and none of them is kept"))
  (ok (= 401 (request :get "/api/v1/website/lists/blog" :headers (bearer *inquiry-key*)))
      "while an inquiry key reads nothing"))
