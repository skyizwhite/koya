(defpackage #:koya-spec/server/usecases/schema
  (:use #:cl #:rove)
  (:import-from #:koya-server/infra/db/connection #:connect-db #:disconnect-db)
  (:import-from #:koya-server/infra/db/migrations #:migrate)
  (:import-from #:koya-server/domain/errors #:conflict #:not-found #:koya-error-code)
  (:import-from #:koya-server/usecases/spaces #:create-space #:remove-space)
  (:import-from #:koya-server/usecases/schema #:deploy)
  (:import-from #:koya-server/usecases/contents #:create)
  (:import-from #:koya-server/usecases/ports/spaces #:find-model)
  (:import-from #:koya-server/usecases/ports/contents #:space-contents)
  (:import-from #:koya-core/schema
                #:make-schema #:make-model #:make-field #:model-fields #:field-name #:field-required-p)
  (:import-from #:koya-spec/server/threads #:at-once)
  (:import-from #:koya-spec/server/usecases/media #:*media-root*)
  (:import-from #:koya-server/usecases/webhooks #:*webhook-async*)
  (:import-from #:koya-spec/server/fake-webhooks #:*webhook-sender*))
(in-package #:koya-spec/server/usecases/schema)

(setup
  (setf (uiop:getenv "KOYA_MEDIA_DIR") (namestring *media-root*))
  (setf *webhook-async* nil)
  (setf *webhook-sender* (lambda (&rest args) (declare (ignore args)) (values 200 "" nil)))
  (connect-db ":memory:")
  (migrate))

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
