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
  (:import-from #:koya-core/json #:jget #:jkeys #:json-null)
  (:import-from #:koya-spec/server/domain/id #:with-drawn-ids))
(in-package #:koya-spec/server/usecases/inquiries)

(defun inbox-schema ()
  (let ((schema (test-schema)))
    (make-schema :webhooks (append (schema-webhooks schema)
                                   (list (make-webhook "inbox" "https://example.com/inbox" :on :submit)
                                         (make-webhook "contact" "https://example.com/contact" :only '("contact"))))
                 :models (append (schema-models schema)
                                 (list (make-model "contact" :inquiry
                                                   (list (make-field :email :text :required t)
                                                         (make-field :topic :select :options '("Sales" "Support"))
                                                         (make-field :reply :boolean)
                                                         (make-field :at :datetime)
                                                         (make-field :assignee :text :internal t))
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
  (let ((id (inquiry-id (submit "website" (contact) '(:email "b@example.com" :topic :null :at "2026-12-23T10:30:45.000Z")))))
    (ok (equal (inquiry-data (find id (model-inquiries "website" "contact") :key #'inquiry-id :test #'string=))
               '(:email "b@example.com" :at "2026-12-23T10:30:45.000Z"))
        "nothing is filled in or rounded, and a field sent as null is one not sent")))

(deftest an-inquiry-that-does-not-fit-is-not-kept
  (let ((refusal (handler-case (submit "website" (contact) '(:email "a@example.com" :phone :null))
                   (validation-error (e) e))))
    (ok (typep refusal 'validation-error))
    (ok (equal (mapcar (lambda (d) (getf d :code)) (validation-error-details refusal)) '("unknown_field"))
        "a key that is no field is named even when sent empty, as a content's is"))
  (let ((refusal (handler-case (submit "website" (contact) '(:email "a@example.com" :assignee 5))
                   (validation-error (e) e))))
    (ok (equal (mapcar (lambda (d) (list (getf d :field) (getf d :code))) (validation-error-details refusal))
               '(("assignee" "unknown_field")))
        "nor does a form send an internal field, which the owner fills in, whatever value it holds"))
  (ok (null (model-inquiries "website" "contact")) "and nothing is kept")
  (ok (null *webhooks*) "nor sent"))

(deftest a-taken-id-is-drawn-again
  (let ((taken (inquiry-id (submit "website" (contact) '(:email "a@example.com")))))
    (ok (string= (inquiry-id (with-drawn-ids (list taken "zzzzzzzzzzzz")
                               (lambda () (submit "website" (contact) '(:email "b@example.com")))))
                 "zzzzzzzzzzzz"))
    (ok (equal (inquiry-data (find taken (model-inquiries "website" "contact") :key #'inquiry-id :test #'string=))
               '(:email "a@example.com"))
        "and the inquiry that holds it is untouched")))

(deftest an-inquiry-is-sent-only-to-the-webhooks-on-submit
  (let* ((inquiry (submit "website" (contact) '(:email "a@example.com" :topic "Support")))
         (calls *webhooks*))
    (ok (equal (mapcar #'first calls) '("https://example.com/inbox"))
        "a webhook is sent it only when its on names submit, whatever models it covers")
    (let ((payload (second (first calls))))
      (ok (string= (jget payload "event") "submit"))
      (ok (string= (jget payload "model") "contact"))
      (ok (string= (jget payload "id") (inquiry-id inquiry)))
      (ok (eq (jget payload "contents" "old") json-null) "nothing was there before it")
      (let ((new (jget payload "contents" "new")))
        (ok (equal (sort (jkeys new) #'string<) '("createdAt" "email" "id" "status" "topic"))
            "it holds what was sent, its status and when it came")
        (ok (string= (jget new "status") "New"))
        (ok (string= (jget new "createdAt") (inquiry-created-at inquiry)))))))
