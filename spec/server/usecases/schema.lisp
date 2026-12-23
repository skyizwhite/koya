(defpackage #:koya-spec/server/usecases/schema
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/schema #:turn-on-two-factor)
  (:import-from #:koya-server/infra/db/connection #:connect-db #:disconnect-db)
  (:import-from #:koya-server/infra/db/migrations #:migrate)
  (:import-from #:koya-server/domain/errors #:conflict #:not-found #:koya-error-code #:koya-error-details)
  (:import-from #:koya-server/usecases/spaces #:create-space #:remove-space)
  (:import-from #:koya-server/usecases/schema #:deploy #:replace-schema #:resolve-list-model #:resolve-object-model)
  (:import-from #:koya-server/usecases/ports/settings #:delete-setting)
  (:import-from #:koya-server/usecases/contents #:create)
  (:import-from #:koya-server/usecases/ports/spaces #:find-model)
  (:import-from #:koya-server/usecases/ports/contents #:space-contents)
  (:import-from #:koya-core/schema
                #:make-schema #:make-model #:make-field #:model-fields #:field-name #:field-required-p #:make-webhook)
  (:import-from #:koya-server/usecases/ports/inquiries #:insert-inquiry #:model-inquiries)
  (:import-from #:koya-server/domain/inquiry #:make-inquiry #:inquiry-status)
  (:import-from #:koya-server/domain/id #:new-id)
  (:import-from #:koya-spec/server/threads #:at-once)
  (:import-from #:koya-spec/server/usecases/media #:media-root)
  (:import-from #:koya-server/usecases/webhooks #:*webhook-async*)
  (:import-from #:koya-spec/server/fake-webhooks #:*webhook-sender*))
(in-package #:koya-spec/server/usecases/schema)

(setup
  (setf (uiop:getenv "KOYA_MEDIA_DIR") (namestring (media-root)))
  (setf *webhook-async* nil)
  (setf *webhook-sender* (lambda (&rest args) (declare (ignore args)) (values 200 "" nil)))
  (connect-db ":memory:")
  (migrate)
  (turn-on-two-factor))

(teardown
  (disconnect-db))

(defun models (&rest names)
  (make-schema :models (mapcar (lambda (name) (make-model name :list (list (make-field "title" :text)))) names)))

(defun refused-as (outcome code)
  (and (typep outcome 'conflict) (equal (koya-error-code outcome) code)))

(deftest deploys-at-once-are-checked-as-one-after-the-other
  (dotimes (run 20)
    (let ((space (format nil "two-deploys-~a" run)))
      (create-space space)
      (deploy space (models "post"))
      (let* ((schemas (list (models "post" "tag") (models "post" "page")))
             (lock (bt2:make-lock))
             (outcomes (at-once 2 (lambda () (deploy space (bt2:with-lock-held (lock) (pop schemas)))))))
        (ok (= 1 (count-if #'listp outcomes)) "one deploy is stored")
        (ok (= 1 (count-if (lambda (o) (refused-as o "destructive_changes")) outcomes))
            "the other is checked against the schema the first stored, whose model it would remove")))))

(deftest a-deploy-to-a-space-removed-at-once-finds-it-or-not
  (dotimes (run 300)
    (let ((space (format nil "removed-~a" run)))
      (create-space space)
      (let* ((thunks (list (lambda () (deploy space (models "post")))
                           (lambda () (remove-space space))))
             (lock (bt2:make-lock))
             (outcomes (at-once 2 (lambda () (funcall (bt2:with-lock-held (lock) (pop thunks)))))))
        (ok (notany (lambda (o) (and (typep o 'error) (not (typep o 'not-found)))) outcomes)
            "the deploy is stored before the space is removed, or finds no space")))))

(defun body-required (required)
  (make-schema :models (list (make-model "post" :list (list (make-field "title" :text)
                                                            (make-field "body" :text :required required))))))

(deftest a-content-saved-during-a-deploy-is-checked-by-it-or-against-it
  (dotimes (run 60)
    (let ((space (format nil "deploy-and-save-~a" run)))
      (create-space space)
      (deploy space (body-required nil))
      (let* ((model (find-model space "post"))
             (thunks (list (lambda () (deploy space (body-required t)))
                           (lambda () (create space model (list :title "no body") :publish t))))
             (lock (bt2:make-lock))
             (outcomes (at-once 2 (lambda () (funcall (bt2:with-lock-held (lock) (pop thunks))))))
             (required (field-required-p (find "body" (model-fields (find-model space "post"))
                                               :key #'field-name :test #'equal))))
        (ok (not (and required (space-contents space)))
            "a content without the body is never stored under a schema that requires it")
        (ok (= 1 (count-if (lambda (o) (typep o 'error)) outcomes))
            "either the deploy finds the content, or the content is checked against the body the deploy requires")))))

(defun inbox (&key (statuses '("New" "Done")) (email '()) assignee webhooks)
  (make-schema :webhooks webhooks
               :models (list (make-model "contact" :inquiry
                                         (cons (apply #'make-field :email :text email)
                                               (and assignee (list (apply #'make-field :assignee :select assignee))))
                                         :label :email :statuses statuses))))

(defun receive (space status email &optional assignee)
  (let ((inquiry (make-inquiry :id (new-id) :space space :model "contact" :status status
                               :data (append (and email (list :email email)) (and assignee (list :assignee assignee)))
                               :created-at "2026-12-23T00:00:00.000Z" :updated-at "2026-12-23T00:00:00.000Z")))
    (insert-inquiry inquiry)
    inquiry))

(deftest a-status-in-use-is-not-taken-away
  (create-space "inbox")
  (deploy "inbox" (inbox))
  (let ((done (receive "inbox" "Done" "a@example.com")))
    (receive "inbox" "New" nil)
    (let ((outcome (handler-case (deploy "inbox" (inbox :statuses '("New")) :force t)
                     (conflict (c) c))))
      (ok (refused-as outcome "contents_do_not_fit") "a deploy that drops a status an inquiry is at stops, forced or not")
      (let ((misfits (loop :for change :in (koya-error-details outcome) :append (getf change :misfits))))
        (ok (equal (mapcar (lambda (m) (getf m :id)) misfits) (list (koya-server/domain/inquiry:inquiry-id done)))
            "and names each inquiry at it")
        (ok (equal (getf (first misfits) :label) "a@example.com") "by its label")
        (ok (equal (getf (first misfits) :field) "status"))
        (ng (getf (first misfits) :version) "an inquiry has no versions")))
    (ok (deploy "inbox" (inbox :statuses '("New" ("Closed" :was "Done")))) "a status renamed takes its inquiries along")
    (ok (equal (sort (mapcar #'inquiry-status (model-inquiries "inbox" "contact")) #'string<) '("Closed" "New"))))
  (remove-space "inbox"))

(deftest an-inquiry-stays-as-it-was-sent
  (create-space "sent")
  (deploy "sent" (inbox))
  (receive "sent" "New" nil)
  (receive "sent" "New" "a-long-address@example.com")
  (ok (deploy "sent" (inbox :email '(:required t :max-length 5)))
      "a field made stricter holds for what is sent next, not for what was")
  (ok (= 2 (length (model-inquiries "sent" "contact"))))
  (remove-space "sent"))

(deftest an-internal-field-is-checked-as-a-content-s
  (create-space "notes")
  (deploy "notes" (inbox :assignee '(:options ("Sato" "Suzuki") :internal t)))
  (let ((sato (receive "notes" "New" "a@example.com" "Sato")))
    (receive "notes" "New" "b@example.com" "Suzuki")
    (let ((outcome (handler-case (deploy "notes" (inbox :assignee '(:options ("Suzuki") :internal t)) :force t)
                     (conflict (c) c))))
      (ok (refused-as outcome "contents_do_not_fit")
          "an internal field is edited on the admin UI, so one made stricter stops a deploy while a value does not fit")
      (let ((misfits (loop :for change :in (koya-error-details outcome) :append (getf change :misfits))))
        (ok (equal (mapcar (lambda (m) (list (getf m :id) (getf m :field))) misfits)
                   (list (list (koya-server/domain/inquiry:inquiry-id sato) "assignee")))
            "and names each inquiry whose value does not fit"))))
  (remove-space "notes"))

(deftest an-internal-field-turned-either-way-starts-empty
  (create-space "turned")
  (deploy "turned" (inbox :assignee '(:options ("Sato"))))
  (receive "turned" "New" "a@example.com" "Sato")
  (ok (equal (koya-error-code (handler-case (deploy "turned" (inbox :assignee '(:options ("Sato") :internal t)))
                                (conflict (c) c)))
             "destructive_changes")
      "what was sent does not become the owner's to edit, so turning a field internal takes its values")
  (deploy "turned" (inbox :assignee '(:options ("Sato") :internal t)) :force t)
  (ok (equal (koya-server/domain/inquiry:inquiry-data (first (model-inquiries "turned" "contact")))
             '(:email "a@example.com"))
      "and the forced deploy drops them")
  (remove-space "turned"))

(deftest an-inquiry-model-has-no-contents
  (create-space "no-contents")
  (deploy "no-contents" (inbox))
  (ok (signals (resolve-list-model "no-contents" "contact") 'not-found) "none to list")
  (ok (signals (resolve-object-model "no-contents" "contact") 'not-found) "and no object")
  (remove-space "no-contents"))

(deftest a-deploy-sends-nothing-for-what-is-never-served
  (create-space "unserved")
  (let ((sent '())
        (hooks (list (make-webhook "hook" "https://example.com/hook"))))
    (setf *webhook-sender* (lambda (url payload headers) (declare (ignore url headers)) (push payload sent) (values 200 "" nil)))
    (unwind-protect
         (progn
           (deploy "unserved" (inbox :webhooks hooks))
           (deploy "unserved" (make-schema :webhooks hooks
                                           :models (list (make-model "contact" :inquiry (list (make-field :address :text :was :email))
                                                                     :statuses '("New")))))
           (ok (null sent) "a field of an inquiry model renamed changes no answer of the delivery API")
           (deploy "unserved" (make-schema :webhooks hooks) :force t)
           (ok (null sent) "nor does an inquiry model removed")
           (deploy "unserved" (make-schema :webhooks hooks
                                           :models (list (make-model "contact" :inquiry (list (make-field :address :text))
                                                                     :statuses '("New")))))
           (deploy "unserved" (make-schema :webhooks hooks
                                           :models (list (make-model "contact" :list (list (make-field :address :text)))))
                   :force t)
           (ok (= 1 (length sent)) "while a model turned into a list starts being served"))
      (setf *webhook-sender* (lambda (&rest args) (declare (ignore args)) (values 200 "" nil)))))
  (remove-space "unserved"))

(deftest an-inquiry-model-needs-two-factor-login
  (create-space "unguarded")
  (delete-setting "totp_secret")
  (unwind-protect
       (flet ((refusal (thunk)
                (handler-case (progn (funcall thunk) nil)
                  (conflict (e) (koya-error-code e)))))
         (ok (equal (refusal (lambda () (deploy "unguarded" (inbox)))) "two_factor_required")
             "a deploy with an inquiry model is refused while two-factor login is off")
         (ok (equal (refusal (lambda () (koya-server/usecases/schema:plan "unguarded" (inbox)))) "two_factor_required")
             "and its plan says so before")
         (ok (equal (refusal (lambda () (replace-schema "unguarded" (inbox)))) "two_factor_required")
             "as does a schema an import or a duplicate brings")
         (ok (null (find-model "unguarded" "contact")))
         (ok (deploy "unguarded" (make-schema :models (list (make-model "post" :list (list (make-field :title :text))))))
             "a schema with no inquiry model needs none"))
    (turn-on-two-factor))
  (ok (deploy "unguarded" (inbox) :force t) "and with it on, the inquiry model is deployed"))
