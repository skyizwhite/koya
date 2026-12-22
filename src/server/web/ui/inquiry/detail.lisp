(defpackage #:koya-server/web/ui/inquiry/detail
  (:use #:cl #:hsx)
  (:import-from #:koya-core/schema
                #:model-name #:model-fields #:field-name #:field-value #:field-internal-p)
  (:import-from #:koya-core/validate #:validation-error #:validation-error-details)
  (:import-from #:koya-server/domain/inquiry
                #:inquiry-id #:inquiry-status #:inquiry-data #:inquiry-created-at #:inquiry-updated-at
                #:inquiry-label)
  (:import-from #:koya-server/domain/errors #:koya-error #:koya-error-code #:not-found)
  (:import-from #:koya-server/usecases/inquiries #:resolve-inquiry #:change-inquiry #:remove-inquiry #:internal-fields)
  (:import-from #:koya-server/web/lib/http #:param #:param-sent-p #:send-to #:set-response-status)
  (:import-from #:koya-server/web/lib/forms #:form->fields)
  (:import-from #:koya-server/web/lib/urls #:model-url #:content-url)
  (:import-from #:koya-server/web/lib/display #:short-time)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout)
  (:import-from #:koya-server/web/ui/elements #:~confirm-dialog #:~errors)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/content/field-input #:~field-input #:~field-error)
  (:import-from #:koya-server/web/ui/toast #:~toast #:set-toast #:action-refusal #:action-refused #:form-missing)
  (:import-from #:koya-server/web/ui/inquiry/values #:inquiry-value-text #:~status-options #:target-inquiry-model)
  (:import-from #:ningle-actions #:defaction)
  (:export #:show-inquiry
           #:edit-inquiry))
(in-package #:koya-server/web/ui/inquiry/detail)

(defun field-error (errors field)
  (getf (find (field-name field) errors :key (lambda (e) (getf e :field)) :test #'equal) :message))

(defcomp ~sent-field (&key field data)
  (let ((text (inquiry-value-text field data)))
    (hsx
     (div :class "space-y-1.5"
       (div :class "label" (field-name field))
       (p :class (clsx "whitespace-pre-wrap break-words rounded-md bg-base px-3 py-2 text-sm" (if text "" "text-muted"))
         (or text "—"))))))

(defcomp ~inquiry (&key space model inquiry)
  (let ((model-name (model-name model))
        (id (inquiry-id inquiry))
        (data (inquiry-data inquiry)))
    (hsx
     (div :id "inquiry" :n-scope t
       (div :class "sticky top-0 z-10 -mx-4 -mt-3 mb-8 flex items-center justify-between gap-3 border-b border-line px-4 py-3 before:absolute before:inset-0 before:-z-10 before:bg-base/95 before:backdrop-blur"
         (div :class "flex min-w-0 flex-wrap items-baseline gap-x-3 gap-y-1"
           (h1 :class "flex min-w-0 flex-wrap items-baseline gap-x-3 text-2xl font-bold" model-name
             (span :class "font-mono text-sm font-normal text-muted" id))
           (span :class "text-sm text-muted" "received at " (short-time (inquiry-created-at inquiry))))
         (button :type "submit" :form "inquiry-form" :class "btn btn-primary shrink-0" :n-bind-disabled "$fetching"
           (~icon :name :save) "Save"))
       (~errors :id "inquiry-errors" :errors nil)
       (form :id "inquiry-form" :method "post" :class "space-y-6"
             :action (edit-inquiry :space space :model model-name :id id :op "save")
             :n-on-submit.prevent "$submit(e)"
         (div
           (label :for "inquiry-status" :class "label" "Status")
           (select :id "inquiry-status" :name "status" :class "mt-1.5 text-sm"
             (~status-options :model model :selected (inquiry-status inquiry))))
         (div :class "space-y-6 rounded-md border border-line bg-panel px-4 py-4"
           (loop :for field :in (model-fields model)
                 :collect (if (field-internal-p field)
                              (multiple-value-bind (value found) (field-value data field)
                                (hsx (div :class "-mx-2 rounded-md border border-accent/30 bg-accent/5 px-2 py-2"
                                       (~field-input :space space :field field :value (and found value)))))
                              (hsx (~sent-field :field field :data data)))))
         (input :type "hidden" :name "updated-at" :value (inquiry-updated-at inquiry)))
       (div :class "mt-12 flex flex-wrap items-center justify-between gap-4 border-t border-line pt-6 text-sm"
         (div
           (p :class "font-medium text-danger" "Danger zone")
           (p :class "text-muted" "Deleting removes the inquiry for good."))
         (button :type "button" :class "btn btn-danger" :commandfor "confirm-delete" :command "show-modal"
           (~icon :name :delete) "Delete")
         (~confirm-dialog :id "confirm-delete" :title "Delete inquiry"
                          :message "Delete this inquiry? This cannot be undone."
           (button :type "button" :class "btn btn-danger"
                   :data-action (edit-inquiry :space space :model model-name :id id :op "delete")
                   :n-on-click "$post(action)" :n-bind-disabled "$fetching"
             (~icon :name :delete) "Delete")))))))

(defun show-inquiry (space model inquiry)
  (let ((model-name (model-name model)))
    (set-title (format nil "~a · ~a · koya" model-name space))
    (hsx (~layout :space space
                  :crumbs (list (cons model-name (model-url space model-name))
                                (cons (inquiry-label inquiry model) nil))
           (~inquiry :space space :model model :inquiry inquiry)))))

(defun changed-elsewhere (url)
  (set-response-status 409)
  (hsx (~toast :kind :error :clickable t
               :message (hsx (<> "This inquiry was changed elsewhere after you opened it. "
                                 (a :href url :class "font-semibold underline" "Open it again")
                                 " to see the change; what you typed stays here until you do.")))))

(defun refused-fields (model errors)
  (set-response-status 422)
  (hsx (<> (~errors :id "inquiry-errors" :errors errors)
           (loop :for field :in (internal-fields model)
                 :collect (hsx (~field-error :field field :error (field-error errors field)))))))

(defun target-inquiry (params model)
  (and model (handler-case (resolve-inquiry (param params "space") model (or (param params "id") ""))
               (not-found () nil))))

(defaction edit-inquiry :post (params)
  (let* ((space (param params "space"))
         (op (param params "op"))
         (model (target-inquiry-model params))
         (inquiry (target-inquiry params model)))
    (cond
      ((null model) (action-refusal "Unknown model." 404))
      ((not (member op '("save" "delete") :test #'equal)) (action-refusal "Unknown action." 404))
      ((null inquiry) (action-refusal "Inquiry not found." 404))
      ((and (equal op "save") (not (and (param-sent-p params "updated-at") (param-sent-p params "status"))))
       (form-missing))
      (t
       (let ((model-name (model-name model))
             (id (inquiry-id inquiry)))
         (handler-case
             (if (equal op "delete")
                 (progn (remove-inquiry space model id)
                        (set-toast "Inquiry deleted.")
                        (send-to (model-url space model-name)))
                 (multiple-value-bind (saved outcome)
                     (change-inquiry space model id :status (param params "status")
                                                    :notes (form->fields (internal-fields model) params nil)
                                                    :since (param params "updated-at"))
                   (hsx (<> (~inquiry :space space :model model :inquiry saved)
                            (~toast :message (if (eq outcome :unchanged) "Nothing to save." "Saved."))))))
           (validation-error (e) (refused-fields model (validation-error-details e)))
           (koya-error (e)
             (if (equal (koya-error-code e) "changed_elsewhere")
                 (changed-elsewhere (content-url space model-name id))
                 (action-refused e)))))))))
