(defpackage #:koya-server/web/ui/inquiry/detail
  (:use #:cl #:hsx)
  (:import-from #:koya-core/schema
                #:model-name #:model-fields #:field-name #:field-value #:field-internal-p)
  (:import-from #:koya-core/validate #:validation-error #:validation-error-details)
  (:import-from #:koya-server/domain/inquiry
                #:inquiry-id #:inquiry-status #:inquiry-data #:inquiry-created-at #:inquiry-updated-at)
  (:import-from #:koya-server/domain/errors #:koya-error #:koya-error-code #:not-found)
  (:import-from #:koya-server/usecases/inquiries #:resolve-inquiry #:change-inquiry #:remove-inquiry #:internal-fields)
  (:import-from #:koya-server/web/lib/http #:param #:param-sent-p #:send-to #:set-response-status)
  (:import-from #:koya-server/web/lib/forms #:form->fields)
  (:import-from #:koya-server/web/lib/urls #:model-url #:content-url)
  (:import-from #:koya-server/web/lib/display #:short-time)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout)
  (:import-from #:koya-server/web/ui/elements #:~confirm-dialog #:~errors #:~sticky-header)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/content/field-input #:~field-input #:~field-error)
  (:import-from #:koya-server/web/ui/toast #:~toast #:set-toast #:action-refusal #:action-refused #:form-missing
                #:changed-elsewhere)
  (:import-from #:koya-server/web/ui/inquiry/values #:inquiry-value-text #:~status-options #:target-inquiry-model)
  (:import-from #:ningle-actions #:defaction)
  (:import-from #:koya-server/web/lib/i18n #:say #:say-text)
  (:export #:show-inquiry
           #:edit-inquiry))
(in-package #:koya-server/web/ui/inquiry/detail)

(defun field-error (errors field)
  (say-text (getf (find (field-name field) errors :key (lambda (e) (getf e :field)) :test #'equal) :message)))

(defcomp ~sent-field (&key field data)
  (let ((text (inquiry-value-text field data)))
    (hsx
     (div :class "space-y-1.5"
       (div :class "label" (field-name field))
       (p :class (clsx "whitespace-pre-wrap break-words rounded-md bg-base px-3 py-2 text-sm" (if text "" "text-muted"))
         (or text "—"))))))

(defcomp ~updated-at (&key inquiry)
  (hsx (input :type "hidden" :id "inquiry-updated-at" :n-ref "updated" :name "updated-at" :value (inquiry-updated-at inquiry))))

(defcomp ~inquiry (&key space model inquiry)
  (let ((model-name (model-name model))
        (id (inquiry-id inquiry))
        (data (inquiry-data inquiry)))
    (hsx
     (div :id "inquiry" :n-scope t
       (~sticky-header
         (div :class "flex items-center justify-between gap-3"
           (div :class "flex min-w-0 flex-wrap items-baseline gap-x-3 gap-y-1"
             (h1 :class "flex min-w-0 flex-wrap items-baseline gap-x-3 text-2xl font-bold" model-name
               (span :class "font-mono text-sm font-normal text-muted" id))
             (span :class "text-sm text-muted" (say "received at ~a" (short-time (inquiry-created-at inquiry)))))
           (when (internal-fields model)
             (hsx (button :type "submit" :form "inquiry-form" :class "btn btn-primary shrink-0" :n-bind-disabled "$fetching"
                    (~icon :name :save) (say "Save"))))))
       (~errors :id "inquiry-errors" :errors nil)
       (form :id "inquiry-form" :method "post" :class "space-y-6"
             :action (edit-inquiry :space space :model model-name :id id :op "save")
             :n-on-submit.prevent "$submit(e)"
         (div
           (label :for "inquiry-status" :class "label" (say "Status"))
           (select :id "inquiry-status" :class "mt-1.5 text-sm" :autocomplete "off"
                   :data-action (edit-inquiry :space space :model model-name :id id :op "status")
                   :n-on-change "$post(action, { to: $el.value, 'updated-at': $refs.updated.value }).then(koya.settling($el))"
                   :n-bind-disabled "$fetching"
             (~status-options :model model :selected (inquiry-status inquiry))))
         (div :class "space-y-6 rounded-md border border-line bg-panel px-4 py-4"
           (loop :for field :in (model-fields model)
                 :collect (if (field-internal-p field)
                              (multiple-value-bind (value found) (field-value data field)
                                (hsx (div :class "-mx-2 rounded-md border border-accent/30 bg-accent/5 px-2 py-2"
                                       (~field-input :space space :field field :value (and found value)))))
                              (hsx (~sent-field :field field :data data)))))
         (~updated-at :inquiry inquiry))
       (div :class "mt-12 flex flex-wrap items-center justify-between gap-4 border-t border-line pt-6 text-sm"
         (div
           (p :class "font-medium text-danger" (say "Danger zone"))
           (p :class "text-muted" (say "Deleting removes the inquiry for good.")))
         (button :type "button" :class "btn btn-danger" :commandfor "confirm-delete" :command "show-modal"
           (~icon :name :delete) (say "Delete"))
         (~confirm-dialog :id "confirm-delete" :title (say "Delete inquiry")
                          :message (say "Delete this inquiry? This cannot be undone.")
           (button :type "button" :class "btn btn-danger"
                   :data-action (edit-inquiry :space space :model model-name :id id :op "delete")
                   :n-on-click "$post(action)" :n-bind-disabled "$fetching"
             (~icon :name :delete) (say "Delete"))))))))

(defun show-inquiry (space model inquiry)
  (let ((model-name (model-name model)))
    (set-title (format nil "~a · ~a · koya" model-name space))
    (hsx (~layout :space space :here model-name
           (~inquiry :space space :model model :inquiry inquiry)))))

(defun refused-fields (model errors)
  (set-response-status 422)
  (hsx (<> (~errors :id "inquiry-errors" :errors errors)
           (loop :for field :in (internal-fields model)
                 :collect (hsx (~field-error :field field :error (field-error errors field)))))))

(defun target-inquiry (params model)
  (and model (handler-case (resolve-inquiry (param params "space") model (or (param params "id") ""))
               (not-found () nil))))

(defun save-status (space model id params)
  (let ((saved (change-inquiry space model id :status (param params "to") :since (param params "updated-at"))))
    (hsx (<> (~updated-at :inquiry saved)
             (~toast :message (say "Status changed."))))))

(defun save-fields (space model id params)
  (multiple-value-bind (saved outcome)
      (change-inquiry space model id :notes (form->fields (internal-fields model) params nil)
                                     :since (param params "updated-at"))
    (hsx (<> (~inquiry :space space :model model :inquiry saved)
             (~toast :message (if (eq outcome :unchanged) (say "Nothing to save.") (say "Saved.")))))))

(defaction edit-inquiry :post (params)
  (let* ((space (param params "space"))
         (op (param params "op"))
         (model (target-inquiry-model params))
         (inquiry (target-inquiry params model)))
    (cond
      ((null model) (action-refusal (say "Unknown model.") 404))
      ((not (member op '("save" "status" "delete") :test #'equal)) (action-refusal (say "Unknown action.") 404))
      ((null inquiry) (action-refusal (say "Inquiry not found.") 404))
      ((notevery (lambda (name) (param-sent-p params name))
                 (cond ((equal op "save") '("updated-at"))
                       ((equal op "status") '("updated-at" "to"))))
       (form-missing))
      (t
       (let ((model-name (model-name model))
             (id (inquiry-id inquiry)))
         (handler-case
             (cond ((equal op "delete")
                    (remove-inquiry space model id)
                    (set-toast (say "Inquiry deleted."))
                    (send-to (model-url space model-name)))
                   ((equal op "status") (save-status space model id params))
                   (t (save-fields space model id params)))
           (validation-error (e) (refused-fields model (validation-error-details e)))
           (koya-error (e)
             (if (equal (koya-error-code e) "changed_elsewhere")
                 (changed-elsewhere "This inquiry was changed elsewhere after you opened it. ~a to see the change; what you typed stays here until you do."
                                    (content-url space model-name id))
                 (action-refused e)))))))))
