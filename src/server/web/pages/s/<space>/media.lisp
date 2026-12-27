(defpackage #:koya-server/web/pages/s/<space>/media
  (:use #:cl #:hsx)
  (:import-from #:koya-core/json #:to-json)
  (:import-from #:koya-core/data #:blank-p)
  (:import-from #:quri #:make-uri #:render-uri)
  (:import-from #:ningle-actions #:defaction)
  (:import-from #:koya-server/usecases/spaces #:find-space)
  (:import-from #:koya-server/domain/media
                #:media-id #:media-filename #:media-size #:media-alt #:media-created-at)
  (:import-from #:koya-server/web/lib/presenters #:media-url)
  (:import-from #:koya-server/usecases/media
                #:remove-media #:remove-each #:list-media #:count-media
                #:find-media #:update-media #:media-reference-counts #:media-references)
  (:import-from #:koya-server/web/lib/http
                #:path-param #:param #:param-sent-p #:form-list #:replace-url)
  (:import-from #:koya-server/domain/errors #:koya-error #:koya-error-text)
  (:import-from #:koya-server/web/lib/i18n #:say #:say-text)
  (:import-from #:koya-server/web/lib/paging #:page-number #:last-page #:page-offset)
  (:import-from #:koya-server/web/lib/display #:short-time)
  (:import-from #:koya-server/web/lib/urls #:media-page-url)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout #:~missing)
  (:import-from #:koya-server/web/ui/elements #:~empty-state #:~pager #:~referrers #:~search-form
                #:~selected-count)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/toast #:~toast #:action-refusal #:form-missing)
  (:import-from #:koya-server/web/ui/media/grid #:~thumb #:dimensions #:human-size)
  (:import-from #:koya-server/web/ui/media/upload #:~upload-form)
  (:export #:@get
           #:browse-media #:delete-media #:delete-selected-media #:preview-media #:save-alt))
(in-package #:koya-server/web/pages/s/<space>/media)

(defparameter +library-size+ 24)

(defun library-url (space &key search (page 1))
  (render-uri (make-uri :path (media-page-url space)
                        :query (append (unless (blank-p search) `(("q" . ,search)))
                                       (and (> page 1) `(("page" . ,page)))))))

(defparameter +bulk-form+ "media-bulk")

(defun delete-confirmation (media references)
  (if (plusp (or references 0))
      (say "~a is used by ~a content~:p and cannot be deleted until they stop using it. Remove it from them first."
           (media-filename media) references)
      (say "Delete ~a?" (media-filename media))))

(defcomp ~media-card (&key space media references search page)
  (let ((id (media-id media))
        (in-use (plusp (or references 0))))
    (hsx
     (li :class "relative"
       (input :type "checkbox" :name "id" :value id :form +bulk-form+
              :n-bind-checked "picked($el.value)" :n-on-change "pick($el.value, $el.checked)"
              :class "absolute left-1 top-1 z-10 h-4 w-4 cursor-pointer"
              :aria-label (say "Select ~a" (media-filename media)))
       (button :type "button" :class "block w-full cursor-zoom-in"
               :data-action (preview-media :space space :id id :q (or search "") :page page) :n-on-click "$get(action)"
               :title (media-filename media)
               :aria-label (say "Preview ~a" (media-filename media))
         (~thumb :media media))
       (form :class "absolute right-1 top-1"
             :method "post" :action (delete-media :space space :q (or search "") :page page)
             :data-confirm-text (delete-confirmation media references)
             :n-scope t :n-on-submit.prevent "confirm(confirmText) && $submit(e)"
         (input :type "hidden" :name "id" :value id)
         (button :type "submit" :class "btn btn-danger btn-icon"
                 :disabled in-use :n-bind-disabled (unless in-use "$fetching")
                 :title (and in-use (delete-confirmation media references))
                 :aria-label (say "Delete ~a" (media-filename media))
           (~icon :name :delete)))))))

(defcomp ~library (&key space search page)
  (let* ((total (count-media space :search search))
         (pages (last-page total +library-size+))
         (page (min page pages))
         (items (list-media space :search search :limit +library-size+ :offset (page-offset page +library-size+)))
         (references (media-reference-counts space (mapcar #'media-id items)))
         (q (or search "")))
    (hsx
     (div :id "library" :n-scope "koya.bulk({ ids })" :data-ids (to-json (map 'vector #'media-id items))
       (if (null items)
           (hsx (~empty-state (if (blank-p q) (say "No media yet. Upload an image above.") (say "No file matches."))))
           (hsx
            (<>
              (div :class "mb-4 flex flex-wrap items-center gap-3"
                (label :class "flex items-center gap-2 text-sm text-muted"
                  (input :type "checkbox" :form +bulk-form+
                         :n-bind-checked "all()" :n-bind-indeterminate "partly()" :n-on-change "pickAll($el.checked)")
                  (say "Select all on this page"))
                (form :id +bulk-form+
                      :method "post" :action (delete-selected-media :space space :q q :page page)
                      :data-confirm-text (say "Delete the selected files? This cannot be undone.")
                      :n-scope t :n-on-submit.prevent "confirm(confirmText) && $submit(e)"
                  (div :hidden t :n-bind-hidden "!count()" :class "flex flex-wrap items-center gap-2 text-sm"
                    (~selected-count :class "mr-1")
                    (button :type "submit" :class "btn btn-danger" :n-bind-disabled "$fetching" (~icon :name :delete) (say "Delete")))))
              (ul :class "grid grid-cols-3 gap-3 sm:grid-cols-4 xl:grid-cols-6"
                (loop :for media :in items :collect
                  (hsx (~media-card :space space :media media :search search :page page
                                    :references (gethash (media-id media) references 0))))))))
       (~pager :page page :pages pages
               :browse (lambda (n) (browse-media :space space :q q :page n)))))))

(defcomp ~media-count (&key space search)
  (hsx (span :id "media-count" :class "ml-3 text-base font-normal text-muted"
         (say "~a file~:p" (count-media space :search search)))))

(defcomp ~library-header (&key space search)
  (hsx
   (div :class "mb-6 flex flex-wrap items-center justify-between gap-4"
     (h1 :class "text-2xl font-bold" (say "Media") (~media-count :space space :search search))
     (~search-form :id "media-search-form" :action (media-page-url space) :class "flex gap-2"
           :url (browse-media :space space)
       (input :type "search" :name "q" :value (or search "") :placeholder (say "Search file names")
              :aria-label (say "Search") :class "input")))))

(defcomp ~alt-saved (&key message)
  (hsx (span :id "alt-saved" :class "shrink-0 text-sm text-ok" message)))

(defcomp ~media-preview-dialog (&key space media references search page)
  (let ((in-use (and media references t))
        (count (length references)))
    (hsx
     (dialog :id "media-preview" :closedby "any"
             :n-on-init (and media "$el.showModal()")
             :class "koya-dialog koya-dialog-wide max-w-3xl"
       (when media
         (hsx
          (<>
            (div :class "flex items-center justify-between gap-4 border-b border-line px-4 py-3"
              (div :class "min-w-0"
                (div :class "truncate font-semibold" (media-filename media))
                (div :class "text-xs text-muted"
                  (format nil "~a · ~a · ~a" (dimensions media) (human-size (media-size media))
                          (short-time (media-created-at media)))))
              (div :class "flex shrink-0 items-center gap-2"
                (form :method "post" :action (delete-media :space space :q (or search "") :page page)
                      :data-confirm-text (delete-confirmation media count)
                      :n-scope t :n-on-submit.prevent "confirm(confirmText) && $submit(e)"
                  (input :type "hidden" :name "id" :value (media-id media))
                  (button :type "submit" :class "btn btn-danger btn-icon" :aria-label (say "Delete")
                          :disabled in-use :n-bind-disabled (unless in-use "$fetching") :title (and in-use (delete-confirmation media count))
                    (~icon :name :delete)))
                (button :type "button" :commandfor "media-preview" :command "close"
                        :class "btn btn-icon" :aria-label (say "Close") (~icon :name :close))))
            (div :class "flex max-h-[65vh] items-center justify-center bg-fg/5 p-4"
              (img :src (media-url media :absolute nil) :alt (media-alt media)
                   :class "max-h-[60vh] max-w-full object-contain"))
            (form :method "post" :action (save-alt :space space :id (media-id media))
                  :n-scope t :n-on-submit.prevent "$submit(e)"
                  :class "flex items-center gap-2 border-t border-line px-4 py-3"
              (input :type "text" :name "alt" :value (media-alt media) :placeholder (say "alt text")
                     :class "input" :aria-label (say "alt text"))
              (button :type "submit" :class "btn btn-icon" :aria-label (say "Save alt text") :n-bind-disabled "$fetching" (~icon :name :check))
              (~alt-saved))
            (when references
              (hsx (div :class "border-t border-line px-4 py-3"
                     (~referrers :space space :heading (say "Used by ~a content~:p" count) :references references)))))))))))

(defun delete-one (media)
  (handler-case (progn (remove-media media) (values (say "Media deleted.") :ok))
    (koya-error (e) (values (say-text (koya-error-text e)) :error))))

(defun delete-many (space ids)
  (if (null ids)
      (values (say "Nothing was selected.") :error)
      (multiple-value-bind (done failed message) (remove-each space ids)
        (if (zerop failed)
            (values (say "Deleted ~a file~:p." done) :ok)
            (values (say "Deleted ~a of ~a; ~a could not be~@[: ~a~]" done (+ done failed) failed message)
                    :error)))))

(defun action-space (params)
  (let ((space (param params "space")))
    (and space (find-space space) space)))

(defun answer (params space &key message kind close-preview)
  (let* ((search (param params "q"))
         (pages (last-page (count-media space :search search) +library-size+))
         (page (min (page-number params) pages)))
    (replace-url (library-url space :search search :page page))
    (let ((library (hsx (~library :space space :search search :page page)))
          (count (hsx (~media-count :space space :search search)))
          (toast (if message (hsx (~toast :message message :kind kind)) (hsx (<>)))))
      (if close-preview
          (hsx (<> library count (~media-preview-dialog) toast))
          (hsx (<> library count toast))))))

(defaction delete-media :post (params)
  (let* ((space (action-space params))
         (media (and space (find-media space (or (param params "id") "")))))
    (cond ((null space) (action-refusal (say "Space not found.") 404))
          ((null media) (action-refusal (say "Media not found.") 404))
          (t (multiple-value-bind (message kind) (delete-one media)
               (answer params space :message message :kind kind :close-preview t))))))

(defaction delete-selected-media :post (params)
  (let ((space (action-space params)))
    (if space
        (multiple-value-bind (message kind) (delete-many space (form-list params "id"))
          (answer params space :message message :kind kind))
        (action-refusal (say "Space not found.") 404))))

(defaction browse-media :get (params)
  (let ((space (action-space params)))
    (if space (answer params space) (action-refusal (say "Space not found.") 404))))

(defaction preview-media :get (params)
  (let* ((space (action-space params))
         (media (and space (find-media space (or (param params "id") "")))))
    (cond ((null space) (action-refusal (say "Space not found.") 404))
          ((null media) (action-refusal (say "Media not found.") 404))
          (t (hsx (~media-preview-dialog :space space :media media :search (param params "q") :page (page-number params)
                                         :references (media-references space (media-id media))))))))

(defaction save-alt :post (params)
  (let* ((space (action-space params))
         (media (and space (find-media space (or (param params "id") "")))))
    (cond ((null space) (action-refusal (say "Space not found.") 404))
          ((null media) (action-refusal (say "Media not found.") 404))
          ((not (param-sent-p params "alt")) (form-missing))
          (t (update-media space (media-id media) :alt (or (param params "alt") ""))
             (hsx (~alt-saved :message (say "Saved.")))))))

(defun @get (params)
  (let ((space (let ((name (path-param params :space))) (and (find-space name) name))))
    (cond ((null space) (hsx (~missing :message (say "Space not found"))))
          (t (set-title (format nil "~a · ~a · koya" (say "Media") space))
             (hsx (~layout :space space :here :media
                    (~library-header :space space :search (param params "q"))
                    (~upload-form :space space :class "mb-8" :redraw (browse-media :space space)
                                  :search "media-search-form" :hint (say "PNG, JPEG, GIF or WebP, several at once."))
                    (~library :space space :search (param params "q") :page (page-number params))
                    (~media-preview-dialog)))))))
