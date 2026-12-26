(defpackage #:koya-server/web/pages/s/<space>/keys
  (:use #:cl #:hsx)
  (:import-from #:koya-core/data #:blank-p)
  (:import-from #:koya-server/usecases/keys
                #:space-webhook-secret #:rotate-webhook-secret #:create-delivery-key
                #:list-delivery-keys #:remove-delivery-key #:create-management-key
                #:list-management-keys #:remove-management-key #:create-inquiry-key
                #:list-inquiry-keys #:remove-inquiry-key)
  (:import-from #:koya-server/usecases/schema #:ordered-models)
  (:import-from #:koya-server/usecases/spaces #:find-space)
  (:import-from #:koya-server/domain/key #:key-id #:key-label #:key-created-at)
  (:import-from #:koya-server/web/lib/http #:path-param #:param)
  (:import-from #:koya-server/web/lib/display #:short-time)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout #:~missing)
  (:import-from #:koya-server/web/ui/elements #:~empty-state #:~table-box)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/toast #:~toast #:action-refusal #:action-refused)
  (:import-from #:koya-server/domain/errors #:koya-error)
  (:import-from #:ningle-actions #:defaction)
  (:export #:@get #:create-key #:delete-key #:rotate-secret))
(in-package #:koya-server/web/pages/s/<space>/keys)

(defun key-kind (kind)
  (cond ((equal kind "delivery")
         (list :title "Delivery keys" :lead "Read-only access to this space's published content."
               :placeholder "e.g. production site"
               :list #'list-delivery-keys :create #'create-delivery-key :delete #'remove-delivery-key))
        ((equal kind "management")
         (list :title "Management keys" :lead "Read and write content, and deploy schema changes."
               :placeholder "e.g. deploys from CI"
               :list #'list-management-keys :create #'create-management-key :delete #'remove-management-key))
        ((equal kind "inquiry")
         (list :title "Inquiry keys" :lead "Send inquiries from the site's server. Nothing else, not even reading them."
               :placeholder "e.g. contact form"
               :list #'list-inquiry-keys :create #'create-inquiry-key :delete #'remove-inquiry-key))))

(defun section-id (kind) (format nil "~a-keys" kind))

(defcomp ~new-key (&key key)
  (hsx (div :class "mb-4 rounded-md border border-ok/40 bg-ok/5 px-4 py-3 text-sm"
         (p :class "font-medium text-ok" "New key created. Copy it now; it will not be shown again.")
         (code :class "mt-2 block select-all break-all rounded bg-panel px-2 py-1 font-mono" key))))

(defcomp ~key-table (&key space kind keys)
  (if (null keys)
      (hsx (~empty-state "No keys yet."))
      (hsx (~table-box :id (format nil "~a-table" (section-id kind))
             (table :class "w-full text-sm"
               (thead (tr :class "border-b border-line text-left text-muted"
                        (th :class "py-2 pl-4 pr-4 font-medium" "label")
                        (th :class "py-2 pr-4 font-medium whitespace-nowrap" "created at")
                        (th)))
               (tbody :class "divide-y divide-line"
                 (loop :for key :in keys :collect
                   (hsx (tr
                          (td :class "py-2 pl-4 pr-4 font-medium"
                            (if (blank-p (key-label key))
                                (hsx (span :class "text-muted" "(no label)"))
                                (key-label key)))
                          (td :class "py-2 pr-4 whitespace-nowrap text-muted" (short-time (key-created-at key)))
                          (td :class "py-2 pl-4 pr-4 text-right"
                            (form :method "post" :action (delete-key :space space :kind kind)
                                  :data-confirm-text "Delete this key? Whatever uses it stops working."
                                  :n-scope t :n-on-submit.prevent "confirm(confirmText) && $submit(e)"
                              (input :type "hidden" :name "id" :value (key-id key))
                              (button :type "submit" :class "btn btn-danger btn-icon" :aria-label "Delete key" :n-bind-disabled "$fetching"
                                (~icon :name :delete)))))))))))))

(defcomp ~key-section (&key space kind new-key)
  (let ((k (key-kind kind)))
    (hsx
     (section :id (section-id kind)
       (h2 :class "mb-1 text-lg font-bold" (getf k :title))
       (p :class "mb-4 text-sm text-muted" (getf k :lead))
       (when new-key (hsx (~new-key :key new-key)))
       (~key-table :space space :kind kind :keys (funcall (getf k :list) space))
       (form :method "post" :action (create-key :space space :kind kind) :n-scope t :n-on-submit.prevent "$submit(e)"
             :class "mt-4 flex items-end gap-3"
         (div :class "flex-1"
           (label :for (format nil "~a-label" (section-id kind)) :class "label" "Label")
           (input :type "text" :id (format nil "~a-label" (section-id kind)) :name "label" :class "input mt-1.5"
                  :placeholder (getf k :placeholder)))
         (button :type "submit" :class "btn btn-primary" :n-bind-disabled "$fetching" (~icon :name :plus) "Create key"))))))

(defcomp ~webhook-secret (&key space)
  (hsx
   (section :id "webhook-secret" :class "mt-12"
     (h2 :class "mb-2 text-lg font-bold" "Webhook secret")
     (p :class "mb-3 text-sm text-muted"
       "Sent as " (code "X-KOYA-WEBHOOK-KEY") " with every webhook of this space. Verify it on the receiving end.")
     (div :class "flex items-center gap-3"
       (code :class "select-all break-all rounded border border-line bg-panel px-2 py-1 font-mono text-sm"
         (space-webhook-secret space))
       (form :method "post" :action (rotate-secret :space space)
             :data-confirm-text "Rotate the webhook secret? Receivers checking the old one start refusing."
             :n-scope t :n-on-submit.prevent "confirm(confirmText) && $submit(e)"
         (button :type "submit" :class "btn" :n-bind-disabled "$fetching" (~icon :name :rotate) "Rotate"))))))

(defcomp ~keys-page (&key space)
  (hsx
   (~layout :space space :here :keys
     (h1 :class "mb-8 text-2xl font-bold" "Keys")
     (when (null (ordered-models space))
       (hsx (div :class "mb-8"
              (~empty-state
                (p "This space has no models.")
                (p :class "mt-2" "Deploy a schema from your site with a management key, made below.")))))
     (~key-section :space space :kind "delivery")
     (div :class "mt-12"
       (~key-section :space space :kind "management"))
     (div :class "mt-12"
       (~key-section :space space :kind "inquiry"))
     (~webhook-secret :space space))))

(defun action-target (params)
  (let ((space (param params "space"))
        (kind (param params "kind")))
    (values (and space (find-space space) space)
            (and (key-kind kind) kind))))

(defaction create-key :post (params)
  (multiple-value-bind (space kind) (action-target params)
    (if (and space kind)
        (hsx (~key-section :space space :kind kind
                           :new-key (funcall (getf (key-kind kind) :create) space :label (or (param params "label") ""))))
        (action-refusal "Unknown space or kind of key." 404))))

(defaction delete-key :post (params)
  (multiple-value-bind (space kind) (action-target params)
    (if (and space kind)
        (handler-case
            (progn (funcall (getf (key-kind kind) :delete) space (or (param params "id") ""))
                   (hsx (<> (~key-section :space space :kind kind)
                            (~toast :message "Key deleted."))))
          (koya-error (e) (action-refused e)))
        (action-refusal "Unknown space or kind of key." 404))))

(defaction rotate-secret :post (params)
  (let ((space (action-target params)))
    (if space
        (progn (rotate-webhook-secret space)
               (hsx (<> (~webhook-secret :space space)
                        (~toast :message "Webhook secret rotated."))))
        (action-refusal "Unknown space." 404))))

(defun ensure-space (params)
  (find-space (path-param params :space)))

(defun page-title (space) (format nil "Keys · ~a · koya" space))

(defun @get (params)
  (let ((space (ensure-space params)))
    (cond ((null space) (hsx (~missing :what "Space")))
          (t (set-title (page-title space))
             (hsx (~keys-page :space space))))))
