(defpackage #:koya-spec/server/usecases/inquiries
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/web/api-support #:*webhooks* #:test-schema #:setup-api #:reset-api)
  (:import-from #:koya-server/infra/db/connection #:disconnect-db #:exec)
  (:import-from #:koya-server/usecases/schema #:replace-schema #:find-model)
  (:import-from #:koya-server/usecases/inquiries #:submit)
  (:import-from #:koya-server/usecases/ports/inquiries #:model-inquiries)
  (:import-from #:koya-server/domain/inquiry
                #:inquiry-id #:inquiry-status #:inquiry-data #:inquiry-created-at #:inquiry-updated-at)
  (:import-from #:koya-core/schema
                #:make-field #:make-model #:make-schema #:make-webhook #:schema-models #:schema-webhooks)
  (:import-from #:koya-core/validate #:validation-error #:validation-error-details)
  (:import-from #:koya-core/json #:jget #:jkeys #:json-null))
(in-package #:koya-spec/server/usecases/inquiries)

(defun inbox-schema ()
  (let ((schema (test-schema)))
    (make-schema :webhooks (append (schema-webhooks schema)
                                   (list (make-webhook "inbox" "https://example.com/inbox" :only '("contact"))
                                         (make-webhook "blog" "https://example.com/blog" :only '("blog"))))
                 :models (append (schema-models schema)
                                 (list (make-model "contact" :inquiry
                                                   (list (make-field :email :text :required t)
                                                         (make-field :topic :select :options '("Sales" "Support"))
                                                         (make-field :reply :boolean :default t))
                                                   :label :email :statuses '("New" "Done")))))))

(setup (setup-api) (replace-schema "website" (inbox-schema)))

(teardown (disconnect-db))

(defhook :before (reset-api) (exec "DELETE FROM inquiries"))

(defun contact () (find-model "website" "contact"))

(deftest an-inquiry-is-kept-as-sent-at-the-first-status
  (let ((inquiry (submit "website" (contact) '(:email "a@example.com" :topic "Sales" :reply nil))))
    (ok (string= (inquiry-status inquiry) "New") "a new inquiry starts at the model's first status")
    (let ((stored (first (model-inquiries "website" "contact"))))
      (ok (string= (inquiry-id stored) (inquiry-id inquiry)))
      (ok (equal (inquiry-data stored) '(:email "a@example.com" :topic "Sales" :reply nil)))
      (ok (string= (inquiry-created-at stored) (inquiry-updated-at stored)) "and is received when it is written")))
  (let ((id (inquiry-id (submit "website" (contact) '(:email "b@example.com" :topic :null)))))
    (ok (let ((data (inquiry-data (find id (model-inquiries "website" "contact") :key #'inquiry-id :test #'string=))))
          (and (equal (getf data :email) "b@example.com") (eq (getf data :reply) t)
               (null (nth-value 1 (get-properties data '(:topic))))))
      "a field left out starts at its default, and one sent as null is not kept, as for a content")))

(deftest an-inquiry-that-does-not-fit-is-not-kept
  (dolist (case '(((:topic "Sales") "email" "required")
                  ((:email "a@example.com" :topic "Other") "topic" "option")
                  ((:email "a@example.com" :phone "123") "phone" "unknown_field")))
    (destructuring-bind (data field code) case
      (let ((refusal (handler-case (submit "website" (contact) data) (validation-error (e) e))))
        (ok (typep refusal 'validation-error))
        (ok (find-if (lambda (d) (and (string= (getf d :field) field) (string= (getf d :code) code)))
                     (validation-error-details refusal))
            (format nil "~a is named as ~a" field code)))))
  (ok (null (model-inquiries "website" "contact")) "and nothing is kept of any of them")
  (ok (null *webhooks*) "nor sent"))

(deftest an-inquiry-is-sent-only-to-the-webhooks-that-name-its-model
  (let* ((inquiry (submit "website" (contact) '(:email "a@example.com" :topic "Support")))
         (calls *webhooks*))
    (ok (equal (mapcar #'first calls) '("https://example.com/inbox"))
        "neither a webhook of every model nor one of another model is sent it")
    (let ((payload (second (first calls))))
      (ok (string= (jget payload "event") "submit"))
      (ok (string= (jget payload "model") "contact"))
      (ok (string= (jget payload "id") (inquiry-id inquiry)))
      (ok (eq (jget payload "contents" "old") json-null) "nothing was there before it")
      (let ((new (jget payload "contents" "new")))
        (ok (equal (sort (jkeys new) #'string<) '("createdAt" "email" "id" "reply" "status" "topic"))
            "it holds what was sent, its status and when it came, and no memo")
        (ok (string= (jget new "status") "New"))
        (ok (string= (jget new "createdAt") (inquiry-created-at inquiry)))))))
