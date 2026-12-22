(defpackage #:koya-server/usecases/inquiries
  (:use #:cl)
  (:import-from #:koya-core/schema
                #:model-name #:model-fields #:model-statuses #:status-name #:field-name #:field-internal-p #:field-value)
  (:import-from #:koya-core/validate #:validate-content #:validation-error)
  (:import-from #:koya-core/time #:now-iso)
  (:import-from #:koya-server/domain/id #:new-id)
  (:import-from #:koya-core/data #:without-nulls)
  (:import-from #:koya-server/domain/inquiry #:make-inquiry #:inquiry-id)
  (:import-from #:koya-server/usecases/ports/inquiries #:insert-inquiry)
  (:import-from #:koya-server/usecases/ports/spaces #:space-webhook-secret)
  (:import-from #:koya-server/usecases/webhooks #:notify-webhooks)
  (:import-from #:koya-server/usecases/schema #:resolve-inquiry-model)
  (:import-from #:koya-server/usecases/ports/store #:with-transaction)
  (:export #:submit))
(in-package #:koya-server/usecases/inquiries)

(defun internal-errors (model data)
  (loop :for field :in (model-fields model)
        :when (and (field-internal-p field) (nth-value 1 (field-value data field)))
          :collect (list :field (field-name field) :code "unknown_field"
                         :message "is filled in later in the admin UI, and a form does not send it")))

(defun receive (space model data)
  (let* ((model (nth-value 1 (resolve-inquiry-model space (model-name model))))
         (errors (append (validate-content model data) (internal-errors model data)))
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
