(defpackage #:koya-server/web/pages/s/<space>/webhooks
  (:use #:cl #:hsx)
  (:import-from #:koya-core/data #:blank-p)
  (:import-from #:ningle-actions #:defaction)
  (:import-from #:koya-core/schema
                #:schema-models #:schema-webhooks #:model-name #:model-kind #:model-fields
                #:field-name #:field-internal-p
                #:webhook-label #:webhook-url #:webhook-fields-of #:+webhook-events+
                #:webhook-takes-p #:webhook-covers-p #:webhook-sends-contents-p)
  (:import-from #:koya-server/usecases/webhooks
                #:list-deliveries #:count-deliveries #:delivery-labels #:delivery-models
                #:+deliveries-kept+)
  (:import-from #:koya-server/domain/webhook-delivery
                #:delivery-label #:delivery-url #:delivery-model #:delivery-event
                #:delivery-content-id #:delivery-ok #:delivery-status #:delivery-response
                #:delivery-error #:delivery-duration-ms #:delivery-created-at)
  (:import-from #:koya-server/web/lib/http #:path-param #:param #:replace-url)
  (:import-from #:koya-server/web/lib/display #:short-time)
  (:import-from #:koya-server/web/lib/urls #:space-url #:content-url #:editor-url #:webhook-log-url)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout #:~missing)
  (:import-from #:koya-server/web/ui/elements #:~empty-state #:~search-form)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/toast #:action-refusal)
  (:import-from #:koya-server/usecases/schema #:load-schema #:find-model)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:@get #:browse-deliveries))
(in-package #:koya-server/web/pages/s/<space>/webhooks)

(defun filtered-p (label model) (not (and (blank-p label) (blank-p model))))

(defcomp ~outcome (&key delivery)
  (let* ((status (delivery-status delivery))
         (ok (delivery-ok delivery))
         (class (cond (ok "bg-ok/10 text-ok")
                      (status "bg-danger/10 text-danger")
                      (t "bg-warn/10 text-warn"))))
    (hsx (span :class (clsx "badge whitespace-nowrap" class)
           (cond (status (format nil "~a" status))
                 (t (say "no response")))))))

(defun union-options (current logged selected)
  (let ((options (append current
                         (sort (remove-if (lambda (value) (member value current :test #'string=)) logged)
                               #'string<))))
    (if (or (blank-p selected) (member selected options :test #'string=))
        options
        (append options (list selected)))))

(defun model-names (schema)
  (and schema (mapcar #'model-name (schema-models schema))))

(defun webhook-labels (schema)
  (and schema
       (remove-duplicates (mapcar #'webhook-label (schema-webhooks schema))
                          :test #'string= :from-end t)))

(defcomp ~filter-select (&key name label all options selected)
  (hsx
   (span :class "flex items-center gap-2"
     (label :for name :class "text-sm text-muted" label)
     (select :id name :name name :class "text-sm"
       (option :value "" :selected (blank-p selected) all)
       (loop :for value :in options :collect
         (hsx (option :value value :selected (equal value selected) value)))))))

(defcomp ~filters-clear (&key space label model)
  (hsx
   (span :id "filters-clear" :class "inline-flex min-h-[2.125rem] items-center"
     (when (filtered-p label model)
       (hsx (button :type "button" :class "btn"
                    :data-action (browse-deliveries :space space :clear "1") :n-on-click "$get(action)"
              (say "Clear")))))))

(defcomp ~filters (&key space schema label model)
  (let ((labels (union-options (webhook-labels schema) (delivery-labels space) label))
        (models (union-options (model-names schema) (delivery-models space) model)))
    (hsx
     (<> (unless (and (null labels) (null models))
           (hsx
            (~search-form :id "filters" :action (format nil "~a/webhooks" (space-url space))
                  :url (browse-deliveries :space space) :changes-only t
                  :class "mb-6 flex flex-wrap items-center gap-x-4 gap-y-2 rounded-md border border-line bg-panel px-4 py-3"
              (~filter-select :name "label" :label (say "Webhook") :all (say "All webhooks")
                              :options labels :selected label)
              (~filter-select :name "model" :label (say "Model") :all (say "All models")
                              :options models :selected model)
              (~filters-clear :space space :label label :model model))))))))

(defcomp ~field (&key label children)
  (hsx
   (div :class "flex gap-2"
     (span :class "w-24 shrink-0 text-muted" label)
     (div :class "min-w-0 flex-1 wrap-anywhere" children))))

(defcomp ~body-block (&key text)
  (if (blank-p text)
      (hsx (span :class "text-muted" (say "(empty)")))
      (hsx (pre :class "mt-1 max-h-64 overflow-auto whitespace-pre-wrap break-all rounded border border-line bg-base px-2 py-1 font-mono text-xs"
             text))))

(defcomp ~delivery (&key space delivery)
  (hsx
   (details :class "group"
     (summary :class "row-toggle flex cursor-pointer items-center justify-between gap-3 px-4 py-3 hover:bg-base"
       (span :class "flex min-w-0 items-center gap-3"
         (span :class "text-muted transition-transform group-open:rotate-90" (~icon :name :next))
         (~outcome :delivery delivery)
         (span :class "min-w-0"
           (span :class "font-medium" (delivery-label delivery))
           (code :class "block truncate text-xs text-muted sm:ml-2 sm:inline" (delivery-model delivery))))
       (let* ((time (short-time (delivery-created-at delivery)))
              (space-at (position #\Space time)))
         (hsx (span :class "shrink-0 whitespace-nowrap text-right text-sm text-muted"
                (span :class "block sm:inline" (subseq time 0 space-at))
                (span :class "block sm:ml-1 sm:inline" (if space-at (subseq time (1+ space-at)) ""))))))
     (div :class "space-y-2 border-t border-line bg-base/50 px-4 py-3 text-sm"
       (~field :label (say "event") (delivery-event delivery))
       (~field :label "POST" (code :class "text-xs" (delivery-url delivery)))
       (unless (blank-p (delivery-content-id delivery))
         (hsx (~field :label (say "content")
                (a :href (let ((model (find-model space (delivery-model delivery))))
                           (if model
                               (editor-url space model (delivery-content-id delivery))
                               (content-url space (delivery-model delivery) (delivery-content-id delivery))))
                   :class "hover:underline"
                   (code :class "text-xs" (delivery-content-id delivery))))))
       (~field :label (say "took")
         (if (delivery-duration-ms delivery)
             (hsx (format nil "~a ms" (delivery-duration-ms delivery)))
             (hsx (span :class "text-muted" "-"))))
       (unless (blank-p (delivery-error delivery))
         (hsx (~field :label (say "error")
                (span :class "text-danger" (delivery-error delivery)))))
       (~field :label (say "response") (~body-block :text (delivery-response delivery)))))))

(defcomp ~delivery-count (&key space label model)
  (let ((total (count-deliveries space :label label :model model)))
    (hsx (p :id "delivery-count" :class "mb-4 text-sm text-muted"
           (if (filtered-p label model)
               (say "~a call~:p ~:*~[match~;matches~:;match~]. The newest ~a of the space are kept."
                    total +deliveries-kept+)
               (say "~a call~:p. The newest ~a of the space are kept." total +deliveries-kept+))))))

(defcomp ~deliveries (&key space label model)
  (let ((items (list-deliveries space :label label :model model :limit +deliveries-kept+)))
    (hsx
     (div :id "deliveries"
       (if (null items)
           (hsx (~empty-state (if (filtered-p label model)
                                  (say "Nothing matches these filters.")
                                  (say "Nothing has been delivered yet."))))
           (hsx (ul :class "divide-y divide-line overflow-hidden rounded-md border border-line bg-panel"
                  (loop :for delivery :in items :collect
                    (hsx (li (~delivery :space space :delivery delivery)))))))))))

(defun inquiry-model-p (model) (eq (model-kind model) :inquiry))

(defun models-sent (webhook schema)
  (remove-if-not (lambda (model)
                   (if (inquiry-model-p model)
                       (and (webhook-covers-p webhook (model-name model)) (webhook-takes-p webhook "submit"))
                       (webhook-sends-contents-p webhook (model-name model))))
                 (schema-models schema)))

(defun only-deploys-sent-p (webhook model)
  (and (not (inquiry-model-p model))
       (notany (lambda (event) (webhook-takes-p webhook event))
               (set-difference +webhook-events+ '("deploy" "submit") :test #'string=))))

(defun fields-sent (webhook model)
  (let ((named (webhook-fields-of webhook (model-name model))))
    (cond ((only-deploys-sent-p webhook model) '())
          ((eq named :all) (mapcar #'field-name (remove-if #'field-internal-p (model-fields model))))
          (t named))))

(defcomp ~webhook-dialog (&key id webhook models)
  (hsx
   (dialog :id id :closedby "any" :class "koya-dialog max-w-lg"
     (div :class "flex items-center justify-between gap-4 border-b border-line px-4 py-3"
       (h2 :class "min-w-0 break-all font-semibold" (webhook-label webhook))
       (button :type "button" :commandfor id :command "close" :class "btn btn-icon" :aria-label (say "Close")
         (~icon :name :close)))
     (div :class "space-y-3 px-4 py-4 text-sm"
       (~field :label "URL" (code :class "text-xs" (webhook-url webhook)))
       (~field :label (say "Events")
         (format nil "~{~a~^, ~}"
                 (remove-if-not (lambda (event) (webhook-takes-p webhook event)) +webhook-events+)))
       (~field :label (say "Models")
         (if (null models)
             "-"
             (hsx (ul :class "space-y-2"
                    (loop :for model :in models :collect
                      (hsx (li (div :class "font-medium" (model-name model))
                               (div :class "text-muted" (format nil "~:[-~;~:*~{~a~^, ~}~]" (fields-sent webhook model))))))))))))))

(defcomp ~webhooks (&key schema)
  (let* ((webhooks (schema-webhooks schema))
         (ids (loop :for n :from 1 :to (length webhooks) :collect (format nil "webhook-~a" n))))
    (if (null webhooks)
        (hsx (~empty-state (say "This space has no webhooks.")))
        (hsx (<> (ul :class "tiles tiles-3"
                   (loop :for webhook :in webhooks
                         :for id :in ids :collect
                           (hsx (li (button :type "button" :commandfor id :command "show-modal"
                                            :class "block w-full truncate px-4 py-3 text-left font-medium hover:bg-base"
                                      (webhook-label webhook))))))
                 (loop :for webhook :in webhooks
                       :for id :in ids :collect
                         (hsx (~webhook-dialog :id id :webhook webhook :models (models-sent webhook schema)))))))))

(defcomp ~log-page (&key space schema label model)
  (hsx
   (~layout :space space :here :webhooks
     (h1 :class "mb-6 text-2xl font-bold" (say "Webhooks"))
     (~webhooks :schema schema)
     (h2 :class "mt-8 mb-1 text-lg font-bold" (say "Log"))
     (~delivery-count :space space :label label :model model)
     (~filters :space space :schema schema :label label :model model)
     (~deliveries :space space :label label :model model))))

(defaction browse-deliveries :get (params)
  (let* ((space (param params "space"))
         (schema (and space (load-schema space)))
         (clear (equal (param params "clear") "1"))
         (label (and (not clear) (param params "label")))
         (model (and (not clear) (param params "model"))))
    (cond ((null schema) (action-refusal (say "Space not found.") 404))
          (t
           (replace-url (webhook-log-url space :label label :model model))
           (hsx (<> (~deliveries :space space :label label :model model)
                    (~delivery-count :space space :label label :model model)
                    (if clear
                        (hsx (~filters :space space :schema schema))
                        (hsx (~filters-clear :space space :label label :model model)))))))))

(defun @get (params)
  (let* ((name (path-param params :space))
         (schema (load-schema name)))
    (cond ((null schema) (hsx (~missing :message (say "Space not found"))))
          (t
           (set-title (format nil "~a · ~a · koya" (say "Webhooks") name))
           (hsx (~log-page :space name
                           :schema schema
                           :label (param params "label")
                           :model (param params "model")))))))
