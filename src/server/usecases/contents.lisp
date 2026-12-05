(defpackage #:koya-server/usecases/contents
  (:use #:cl)
  (:import-from #:koya-core/schema
                #:model-kind #:model-fields #:field-name #:field-unique-p #:model-name #:model-slug-field
                #:field-value #:model-history-p #:field-option)
  (:import-from #:koya-core/validate
                #:validate-content #:unknown-fields #:validation-error #:blank-value-p #:datetime-string-p
                #:validation-error-details)
  (:import-from #:koya-core/time #:parse-iso #:format-iso)
  (:import-from #:koya-server/domain/errors
                #:fail #:conflict #:invalid-input #:not-found #:koya-error #:koya-error-message)
  (:import-from #:koya-server/usecases/ports/store #:with-transaction)
  (:import-from #:koya-server/usecases/ports/spaces
                #:space-webhook-secret #:load-schema)
  (:import-from #:koya-server/usecases/ports/contents
                #:insert-content #:update-content #:delete-content #:record-revision
                #:find-object-content #:find-object-content-id #:unique-value-taken-p #:slug-taken-p #:find-content
                #:find-contents-by-slug #:find-content-ids-by-slug #:contents-mentioning)
  (:import-from #:koya-server/domain/content
                #:content-id #:content-space #:content-updated-at #:content-published #:content-draft #:content-draft-key #:content-data
                #:content-published-p
                #:merge-data #:comparable-data #:initial-data #:to-the-minute #:new-content #:drafted #:published
                #:unpublished #:discarded #:keyed #:content-status #:next-status #:check-transition #:content-slugs #:only-one)
  (:import-from #:koya-server/domain/id #:new-id)
  (:import-from #:koya-server/usecases/delivery #:deliver)
  (:import-from #:koya-server/usecases/webhooks #:notify-webhooks)
  (:import-from #:koya-server/usecases/actor #:*actor*)
  (:import-from #:koya-server/usecases/schema #:resolve-model)
  (:import-from #:koya-server/domain/references #:reference-fields #:refers-p #:referrers #:held-references)
  (:import-from #:koya-server/usecases/held #:read-referenced #:usable-id-p)
  (:import-from #:koya-core/data #:data-equal)
  (:export #:check-content
           #:create
           #:update-draft
           #:publish
           #:unpublish
           #:discard
           #:destroy
           #:draft-key
           #:object-content
           #:object-content-id
           #:update-object
           #:publish-object
           #:resolve-content
           #:content-by-slug
           #:content-id-by-slug
           #:value-taken-p
           #:find-content
           #:bulk-action-p
           #:apply-to-each
           #:content-references))
(in-package #:koya-server/usecases/contents)

(defun value-taken-p (space-name model field value &key exclude-id)
  (if (eq field (model-slug-field model))
      (slug-taken-p space-name (model-name model) value :exclude-id exclude-id)
      (unique-value-taken-p space-name (model-name model) (field-name field) value :exclude-id exclude-id)))

(defun refuse-unknown-fields (model data)
  (let ((errors (unknown-fields model data)))
    (when errors
      (error 'validation-error :details errors))))

(defun reference-errors (space-name model data)
  (let ((held (held-references (model-fields model) data))
        (references (make-hash-table :test 'equal)))
    (loop :for (nil field ids) :in held
          :for target := (field-option field :model)
          :do (setf (gethash target references) (append ids (gethash target references))))
    (let ((contents (read-referenced space-name references)))
      (loop :for (path field ids) :in held
            :for refused := (remove-if (lambda (id) (usable-id-p nil contents field id)) ids)
            :when refused
              :collect (list :field path :code "reference"
                             :message (format nil "must refer to published contents of ~a, not ~{~a~^, ~}"
                                              (field-option field :model) refused))))))

(defun check-content (space-name model data &key partial exclude-id)
  (let* ((errors (validate-content model data :partial partial))
         (errors (append errors
                         (remove-if (lambda (error) (find (getf error :field) errors :key (lambda (e) (getf e :field)) :test #'equal))
                                    (reference-errors space-name model data)))))
    (dolist (field (model-fields model))
      (when (field-unique-p field)
        (multiple-value-bind (value found) (field-value data field)
          (when (and found (not (blank-value-p value))
                     (value-taken-p space-name model field value :exclude-id exclude-id))
            (setf errors (append errors (list (list :field (field-name field) :code "unique"
                                                    :message "must be unique"))))))))
    (when errors
      (error 'validation-error :details errors))
    data))

(defun check-timestamp (name value)
  (cond ((null value) nil)
        ((datetime-string-p value) (format-iso (parse-iso value)))
        (t (fail 'invalid-input (format nil "\"~a\" must be an ISO 8601 datetime" name)))))

(defun check-published-at (value)
  (check-timestamp "publishedAt" value))

(defun published-view (space model content)
  (and (content-published-p content)
       (deliver content model space)))

(defun draft-view (space model content)
  (deliver content model space :draft t))

(defun notify (space model id event &key old new)
  (notify-webhooks space model id event
                   :secret (space-webhook-secret space)
                   :old old
                   :new new))

(defun keep (model content event data)
  (when (model-history-p model)
    (record-revision (content-space content) (content-id content) event data :by *actor*)))

(defun store (model content event data)
  (apply #'update-content content (content-slugs model content))
  (keep model content event data)
  content)

(defun stored-model (space model)
  (nth-value 1 (resolve-model space (model-name model))))

(defun create (space model data &key publish created-at updated-at published-at revised-at)
  (let ((space-name space)
        (model-name (model-name model)))
    (multiple-value-bind (content model)
        (with-transaction
          (let ((model (stored-model space model)))
            (refuse-unknown-fields model data)
            (let ((created-at (check-timestamp "createdAt" created-at))
                  (updated-at (check-timestamp "updatedAt" updated-at))
                  (published-at (check-published-at published-at))
                  (revised-at (check-timestamp "revisedAt" revised-at))
                  (data (initial-data model data)))
              (when (and (eq (model-kind model) :object) (find-object-content-id space-name model-name))
                (fail 'conflict (format nil "~a already has its content; change that one instead" model-name)
                      :code "object_exists"))
              (check-content space-name model data)
              (let ((content (loop :for content := (new-content (new-id) space-name model-name data
                                                                :publish publish
                                                                :created-at created-at :updated-at updated-at
                                                                :published-at published-at :revised-at revised-at)
                                   :when (apply #'insert-content content (content-slugs model content))
                                     :return content)))
                (keep model content (if publish "publish" "draft") data)
                (values content model)))))
      (if publish
          (notify space model (content-id content) :publish :new (published-view space model content))
          (notify space model (content-id content) :draft :new (draft-view space model content)))
      content)))

(defun check-unchanged-since (content since)
  (when (and since (string/= since (content-updated-at content)))
    (fail 'conflict "This content was changed elsewhere after it was opened" :code "changed_elsewhere")))

(defun update-draft (space model id patch &key replace since)
  (multiple-value-bind (saved outcome old model)
      (with-transaction (update-draft-now space (stored-model space model) id patch replace since))
    (case outcome
      (:saved (notify space model id :draft :old (published-view space model saved) :new (draft-view space model saved)))
      (:published (notify space model id :discard :old old :new (published-view space model saved))))
    (values saved outcome)))

(defun update-draft-now (space model id patch replace since)
  (let* ((content (resolve-content space (model-name model) id))
         (current (content-data content :draft t))
         (live (content-published content)))
    (check-unchanged-since content since)
    (refuse-unknown-fields model patch)
    (let* ((data (to-the-minute model (if replace patch (merge-data current patch))))
           (comparable (comparable-data model data)))
      (cond ((data-equal comparable (comparable-data model current)) (values content :unchanged nil model))
            ((and (nth-value 1 (next-status (content-status content) :discard))
                  (data-equal comparable (comparable-data model live)))
             (values (store model (discarded content) "discard" live) :published (draft-view space model content) model))
            (t
             (check-transition content :save)
             (check-content space model data :exclude-id id)
             (values (store model (drafted content data) "draft" data) :saved nil model))))))

(defun publish (space model id &key (data nil data-p) published-at since skip-if-done)
  (let ((published-at (check-published-at published-at)))
    (multiple-value-bind (live old model)
        (with-transaction (publish-now space (stored-model space model) id data data-p published-at since skip-if-done))
      (cond ((eq live :skipped) :skipped)
            (t (notify space model id :publish :old old :new (published-view space model live))
               live)))))

(defun publish-now (space model id data data-p published-at since skip-if-done)
  (let ((content (resolve-content space (model-name model) id)))
    (when (and skip-if-done (done-p content :publish))
      (return-from publish-now :skipped))
    (check-unchanged-since content since)
    (check-transition content :publish)
    (when data-p (refuse-unknown-fields model data))
    (let ((data (to-the-minute model (if data-p data (content-data content :draft t)))))
      (check-content space model data :exclude-id id)
      (values (store model (published content data :published-at published-at) "publish" data)
              (published-view space model content)
              model))))

(defun check-unreferenced (space-name model-name id verb)
  (let ((references (length (content-references space-name model-name id))))
    (when (plusp references)
      (fail 'conflict (format nil "This content is referenced by ~a other content~:p; remove ~:*~[~;that reference~:;those references~] before you ~a it"
                              references verb)
            :code "in_use"))))

(defun unpublish (space model id &key skip-if-done)
  (let ((space-name space)
        (model-name (model-name model)))
    (multiple-value-bind (next old)
        (with-transaction
          (let ((model (stored-model space model))
                (content (resolve-content space-name model-name id)))
            (if (and skip-if-done (done-p content :unpublish))
                :skipped
                (progn
                  (check-transition content :unpublish)
                  (check-unreferenced space-name model-name (content-id content) "unpublish")
                  (let ((next (unpublished content)))
                    (values (store model next "unpublish" (content-draft next))
                            (published-view space model content)))))))
      (cond ((eq next :skipped) :skipped)
            (t (notify space model id :unpublish :old old)
               next)))))

(defun discard (space model id &key since)
  (let ((space-name space)
        (model-name (model-name model)))
    (multiple-value-bind (next old model)
        (with-transaction
          (let ((model (stored-model space model))
                (content (resolve-content space-name model-name id)))
            (check-unchanged-since content since)
            (check-transition content :discard (model-kind model))
            (values (store model (discarded content) "discard" (content-published content))
                    (draft-view space model content)
                    model)))
      (notify space model id :discard :old old :new (published-view space model next))
      next)))

(defun destroy (space model id)
  (let ((space-name space)
        (model-name (model-name model)))
    (multiple-value-bind (live draft)
        (with-transaction
          (let ((model (stored-model space model)))
            (when (eq (model-kind model) :object)
              (fail 'conflict (format nil "The content of ~a goes only with its model; unpublish it instead" model-name)
                    :code "object_stays"))
            (let ((content (resolve-content space-name model-name id)))
              (check-transition content :delete)
              (check-unreferenced space-name model-name (content-id content) "delete")
              (let ((live (published-view space model content))
                    (draft (draft-view space model content)))
                (delete-content space-name id)
                (values live draft)))))
      (if live
          (notify space model id :delete :old live)
          (notify space model id :discard :old draft))
      t)))

(defun no-object-content (model)
  (fail 'not-found (format nil "~a has no content yet" (model-name model))))

(defun object-content (space model)
  (or (find-object-content space (model-name model))
      (no-object-content model)))

(defun object-content-id (space model)
  (or (find-object-content-id space (model-name model))
      (no-object-content model)))

(defun update-object (space model data &key replace since)
  (let ((id (find-object-content-id space (model-name model))))
    (if id
        (update-draft space model id data :replace replace :since since)
        (create space model data))))

(defun publish-object (space model &key (data nil data-p) published-at since)
  (let ((id (find-object-content-id space (model-name model))))
    (cond (id (apply #'publish space model id :published-at published-at :since since
                     (and data-p (list :data data))))
          (data-p (create space model data :publish t :published-at published-at))
          (t (no-object-content model)))))

(defun draft-key (space model id)
  (with-transaction
    (let* ((model (stored-model space model))
           (content (resolve-content space (model-name model) id))
           (keyed (keyed content)))
      (unless (eq keyed content) (apply #'update-content keyed (content-slugs model keyed)))
      (content-draft-key keyed))))

(defun resolve-content (space-name model-name id)
  (or (find-content space-name model-name id)
      (fail 'not-found (format nil "Content ~a does not exist" id))))

(defun no-slug-content (slug)
  (fail 'not-found (format nil "No content has the slug ~a" slug)))

(defun content-by-slug (space-name model-name slug)
  (or (only-one (find-contents-by-slug space-name model-name slug))
      (no-slug-content slug)))

(defun content-id-by-slug (space-name model-name slug)
  (or (only-one (find-content-ids-by-slug space-name model-name slug))
      (no-slug-content slug)))

(defun done-p (content op)
  (let ((status (content-status content)))
    (multiple-value-bind (next allowed) (next-status status op)
      (or (not allowed) (equal next status)))))

(defun bulk-action-function (action)
  (cond ((equal action "publish") (lambda (space model id) (publish space model id :skip-if-done t)))
        ((equal action "unpublish") (lambda (space model id) (unpublish space model id :skip-if-done t)))
        ((equal action "delete") #'destroy)))

(defun bulk-action-p (action)
  (and (bulk-action-function action) t))

(defun failure-message (condition)
  (typecase condition
    (validation-error
     (format nil "~{~a~^, ~}"
             (mapcar (lambda (e) (format nil "~a ~a" (getf e :field) (getf e :message)))
                     (validation-error-details condition))))
    (koya-error (koya-error-message condition))
    (t (princ-to-string condition))))

(defun apply-to-each (space model ids action)
  (let ((function (bulk-action-function action))
        (done 0)
        (skipped 0)
        (failed 0)
        (message nil))
    (dolist (id ids (values done skipped failed message))
      (handler-case
          (if (eq (funcall function space model id) :skipped)
              (incf skipped)
              (incf done))
        (error (e) (incf failed) (unless message (setf message (failure-message e))))))))

(defun content-references (space model id)
  (let* ((schema (load-schema space))
         (fields (reference-fields schema model)))
    (unless (zerop (hash-table-count fields))
      (referrers schema (remove-if-not (lambda (content) (refers-p content fields id))
                                       (contents-mentioning space id :exclude-id id))))))
