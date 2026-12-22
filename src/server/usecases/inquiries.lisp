(defpackage #:koya-server/usecases/inquiries
  (:use #:cl)
  (:import-from #:koya-core/schema
                #:model-name #:model-fields #:model-statuses #:status-name #:status-archived-p
                #:field-name #:field-key #:field-value #:field-internal-p)
  (:import-from #:koya-core/data #:blank-p #:data-equal)
  (:import-from #:koya-server/domain/content #:comparable-data)
  (:import-from #:koya-server/domain/errors #:fail #:not-found #:conflict #:invalid-input)
  (:import-from #:koya-core/validate #:validate-fields #:validation-error)
  (:import-from #:koya-core/time #:now-iso)
  (:import-from #:koya-server/domain/id #:new-id)
  (:import-from #:koya-core/data #:without-nulls)
  (:import-from #:koya-server/domain/inquiry
                #:make-inquiry #:inquiry-id #:inquiry-status #:inquiry-data #:inquiry-updated-at)
  (:import-from #:koya-server/usecases/ports/inquiries
                #:insert-inquiry #:list-inquiries #:count-inquiries #:find-inquiry #:update-inquiry #:delete-inquiry)
  (:import-from #:koya-server/usecases/ports/spaces #:space-webhook-secret)
  (:import-from #:koya-server/usecases/webhooks #:notify-webhooks)
  (:import-from #:koya-server/usecases/schema #:resolve-inquiry-model)
  (:import-from #:koya-server/usecases/ports/store #:with-transaction)
  (:export #:submit
           #:internal-fields
           #:inquiry-page
           #:count-inquiries
           #:resolve-inquiry
           #:change-inquiry
           #:remove-inquiry
           #:change-each))
(in-package #:koya-server/usecases/inquiries)

(defun sent-errors (model data)
  (let ((internal (mapcar #'field-name (remove-if-not #'field-internal-p (model-fields model)))))
    (mapcar (lambda (error)
              (if (member (getf error :field) internal :test #'equal)
                  (list :field (getf error :field) :code "unknown_field"
                        :message "is filled in later in the admin UI, and a form does not send it")
                  error))
            (validate-fields (remove-if #'field-internal-p (model-fields model)) data nil))))

(defun receive (space model data)
  (let* ((model (nth-value 1 (resolve-inquiry-model space (model-name model))))
         (errors (sent-errors model data))
         (data (without-nulls data)))
    (when errors
      (error 'validation-error :details errors))
    (let ((now (now-iso)))
      (values (loop :for inquiry := (make-inquiry :id (new-id) :space space :model (model-name model)
                                                  :status (status-name (first (model-statuses model)))
                                                  :data data :created-at now :updated-at now)
                    :when (insert-inquiry inquiry)
                      :return inquiry)
              model))))

(defun submit (space model data)
  (multiple-value-bind (inquiry model) (with-transaction (receive space model data))
    (notify-webhooks space model (inquiry-id inquiry) :submit
                     :secret (space-webhook-secret space) :new inquiry)
    inquiry))

(defun listed-statuses (model status)
  (if status
      (list status)
      (mapcar #'status-name (remove-if #'status-archived-p (model-statuses model)))))

(defun inquiry-page (space model &key (page 1) page-size search-text status)
  (multiple-value-bind (inquiries total)
      (list-inquiries space (model-name model) model
                      :statuses (listed-statuses model status)
                      :search (unless (blank-p search-text) search-text)
                      :limit page-size :offset (* (1- page) page-size))
    (values inquiries total (max 1 (ceiling total page-size)))))

(defun resolve-inquiry (space model id)
  (or (find-inquiry space (model-name model) id)
      (fail 'not-found (format nil "Inquiry ~a does not exist" id))))

(defun check-status (model status)
  (unless (member status (mapcar #'status-name (model-statuses model)) :test #'equal)
    (fail 'invalid-input (format nil "~a has no status ~s" (model-name model) status))))

(defun internal-fields (model)
  (remove-if-not #'field-internal-p (model-fields model)))

(defun with-notes (model data notes)
  (let ((internal (mapcar #'field-key (internal-fields model))))
    (append (loop :for (key value) :on data :by #'cddr
                  :unless (member key internal) :append (list key value))
            (without-nulls notes))))

(defun notes-equal (model a b)
  (let ((a (comparable-data model a))
        (b (comparable-data model b)))
    (every (lambda (field)
             (multiple-value-bind (x x-found) (field-value a field)
               (multiple-value-bind (y y-found) (field-value b field)
                 (and (eq x-found y-found) (data-equal x y)))))
           (internal-fields model))))

(defun change-inquiry (space model id &key (status nil status-p) (notes nil notes-p) since)
  (with-transaction
    (let* ((model (nth-value 1 (resolve-inquiry-model space (model-name model))))
           (inquiry (resolve-inquiry space model id)))
      (when (and since (string/= since (inquiry-updated-at inquiry)))
        (fail 'conflict "This inquiry was changed elsewhere after it was opened" :code "changed_elsewhere"))
      (when status-p (check-status model status))
      (when notes-p
        (let ((errors (validate-fields (internal-fields model) notes nil)))
          (when errors (error 'validation-error :details errors))))
      (let ((status (if status-p status (inquiry-status inquiry)))
            (data (if notes-p (with-notes model (inquiry-data inquiry) notes) (inquiry-data inquiry))))
        (if (and (equal status (inquiry-status inquiry))
                 (notes-equal model data (inquiry-data inquiry)))
            (values inquiry :unchanged)
            (progn
              (setf (inquiry-status inquiry) status
                    (inquiry-data inquiry) data
                    (inquiry-updated-at inquiry) (now-iso))
              (update-inquiry inquiry)
              (values inquiry :saved)))))))

(defun remove-inquiry (space model id)
  (or (delete-inquiry space (model-name model) id)
      (fail 'not-found (format nil "Inquiry ~a does not exist" id))))

(defun change-each (space model ids op &key status)
  (when (equal op "status") (check-status model status))
  (let ((done 0) (failed 0) (message nil))
    (dolist (id ids (values done failed message))
      (handler-case
          (progn (if (equal op "delete")
                     (remove-inquiry space model id)
                     (change-inquiry space model id :status status))
                 (incf done))
        (error (e) (incf failed) (unless message (setf message (princ-to-string e))))))))
