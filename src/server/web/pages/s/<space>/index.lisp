(defpackage #:koya-server/web/pages/s/<space>/index
  (:use #:cl #:hsx)
  (:import-from #:koya-core/schema
                #:schema-models #:schema-webhooks #:model-name #:model-kind
                #:webhook-label #:webhook-url #:webhook-only #:webhook-on)
  (:import-from #:koya-server/usecases/listing #:count-contents)
  (:import-from #:koya-server/usecases/inquiries #:count-listed)
  (:import-from #:koya-server/web/lib/http
                #:path-param #:param #:set-response-status #:send-to #:error-status)
  (:import-from #:koya-server/web/lib/urls #:model-url #:space-url #:media-page-url #:keys-url #:deploys-url #:webhook-log-url)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout #:~missing)
  (:import-from #:koya-server/web/ui/elements #:~empty-state)
  (:import-from #:koya-server/web/ui/icon #:~icon #:~model-icon)
  (:import-from #:koya-server/web/ui/model-list #:~model-list #:~model-row)
  (:import-from #:koya-server/usecases/schema #:load-schema #:ordered-models)
  (:import-from #:koya-server/usecases/spaces #:find-space)
  (:import-from #:koya-server/usecases/duplicate #:sync-space #:space-sync)
  (:import-from #:koya-core/diff #:format-change)
  (:import-from #:koya-server/web/ui/toast #:set-toast #:action-refusal)
  (:import-from #:koya-server/domain/errors #:koya-error #:koya-error-message)
  (:import-from #:ningle-actions #:defaction)
  (:export #:@get #:sync))
(in-package #:koya-server/web/pages/s/<space>/index)

(defcomp ~sync-error (&key message)
  (hsx (p :id "sync-error" :class "mt-2 text-sm text-danger" message)))

(defcomp ~sync-dialog (&key space origin)
  (hsx
   (dialog :id "sync-space" :closedby "any" :class "koya-dialog max-w-sm"
     (form :method "post" :action (sync :space space) :n-scope t :n-on-submit.prevent "$submit(e)"
       (div :class "flex items-center justify-between gap-4 border-b border-line px-4 py-3"
         (h2 :class "font-semibold" "Sync space")
         (button :type "button" :commandfor "sync-space" :command "close" :class "btn btn-icon" :aria-label "Close"
           (~icon :name :close)))
       (div :class "px-4 py-4"
         (p :class "text-sm"
            "This replaces every content of " (strong space) ", with its history and media, and every inquiry by those of "
            (strong origin) ". Its models, webhooks and keys stay as they are. Nothing is sent to the webhooks, "
            "and it cannot be undone.")
         (~sync-error))
       (div :class "flex justify-end gap-2 border-t border-line px-4 py-3"
         (button :type "button" :commandfor "sync-space" :command "close" :class "btn" "Cancel")
         (button :type "submit" :class "btn btn-primary" :n-bind-disabled "$fetching" (~icon :name :rotate) "Sync"))))))

(defun sync-blocker (sync)
  (let ((changes (getf sync :changes)))
    (and changes
         (format nil "Its models differ from those of ~a; deploy the same models to both to sync.~%~{~a~^~%~}"
                 (getf sync :origin) (mapcar #'format-change changes)))))

(defcomp ~sync-button (&key sync)
  (let ((blocker (sync-blocker sync)))
    (hsx (button :type "button" :commandfor "sync-space" :command "show-modal" :class "btn"
                 :disabled (and blocker t) :title blocker
           (~icon :name :rotate) "Sync"))))

(defaction sync :post (params)
  (let ((space (param params "space")))
    (if (null (and space (find-space space)))
        (action-refusal "Space not found." 404)
        (handler-case
            (let ((origin (sync-space space)))
              (set-toast (format nil "Space ~a synced from ~a." space origin))
              (send-to (space-url space)))
          (koya-error (e)
            (set-response-status (error-status e))
            (hsx (~sync-error :message (koya-error-message e))))))))

(defun @get (params)
  (let* ((name (path-param params :space))
         (schema (load-schema name))
         (sync (and schema (space-sync name))))
    (cond ((null schema) (hsx (~missing :what "Space")))
          (t
           (set-title (format nil "~a · koya" name))
           (hsx
            (~layout
              (div :class "mb-6 flex flex-wrap items-center justify-between gap-3"
                (h1 :class "flex flex-wrap items-baseline gap-x-3 text-2xl font-bold" name
                  (when sync
                    (hsx (span :class "text-sm font-normal text-muted" "fork of "
                           (a :href (space-url (getf sync :origin)) :class "hover:text-fg hover:underline"
                              (getf sync :origin))))))
                (div :class "flex flex-wrap gap-2"
                  (a :href (deploys-url name) :class "btn" (~icon :name :history) "Schema Deploys")
                  (a :href (media-page-url name) :class "btn" (~icon :name :media) "Media")
                  (a :href (keys-url name) :class "btn" (~icon :name :key) "Keys")
                  (when sync (hsx (~sync-button :sync sync)))
                  (a :href (format nil "~a/export" (space-url name)) :class "btn"
                    (~icon :name :export) "Export")))
              (when sync (hsx (~sync-dialog :space name :origin (getf sync :origin))))
              (section
                (h2 :id "models" :class "mb-2 text-sm font-semibold text-muted" "Models")
                (if (null (schema-models schema))
                    (hsx (~empty-state
                           (p "This space has no models.")
                           (p :class "mt-2" "Deploy them from your site with koya-ts-sdk's "
                              (code "koya deploy") " and a management key from " (strong "Keys") ".")))
                    (hsx (~model-list :space name :class "tiles tiles-3" :label "models"
                           (loop :for model :in (ordered-models name) :collect
                             (hsx (~model-row :name (model-name model)
                                      (a :href (model-url name (model-name model)) :draggable "false"
                                         :class "flex items-center justify-between gap-3 px-4 py-3 select-none hover:bg-base"
                                        (span :class "flex min-w-0 items-center gap-3 font-medium"
                                          (~model-icon :kind (model-kind model) :class "h-4 w-4 text-muted")
                                          (span :class "min-w-0 wrap-anywhere" (model-name model)))
                                        (case (model-kind model)
                                          (:list
                                           (hsx (span :class "shrink-0 text-sm text-muted"
                                                  (format nil "~a content~:p" (count-contents name (model-name model))))))
                                          (:inquiry
                                           (hsx (span :class "shrink-0 text-sm text-muted"
                                                  (format nil "~a inquir~:@p" (count-listed name model))))))))))))))
              (let ((hooks (schema-webhooks schema)))
                (hsx (section :class "mt-8"
                       (div :class "mb-2 flex items-baseline justify-between gap-3"
                         (h2 :class "text-sm font-semibold text-muted" "Webhooks")
                         (a :href (webhook-log-url name) :class "text-sm text-muted hover:text-fg hover:underline"
                            "View log →"))
                       (if (null hooks)
                           (hsx (~empty-state "This space has no webhooks."))
                           (hsx (ul :class "tiles"
                                  (loop :for hook :in hooks :collect
                                    (hsx (li (a :href (webhook-log-url name :label (webhook-label hook))
                                                :class "flex flex-col gap-1 px-4 py-3 hover:bg-base sm:flex-row sm:items-center sm:justify-between sm:gap-3"
                                               (span :class "flex min-w-0 items-baseline gap-2 sm:max-w-[60%] sm:shrink-0"
                                                 (span :class "max-w-full shrink-0 truncate font-medium" (webhook-label hook))
                                                 (span :class "min-w-0 truncate text-sm text-muted"
                                                   (format nil "~:[all models~;~:*~{~a~^, ~}~]~@[ · ~{~a~^, ~}~]"
                                                           (webhook-only hook) (webhook-on hook))))
                                               (code :class "min-w-0 truncate text-xs text-muted" (webhook-url hook))))))))))))))))))
