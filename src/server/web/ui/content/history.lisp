(defpackage #:koya-server/web/ui/content/history
  (:use #:cl #:hsx)
  (:import-from #:quri #:make-uri #:render-uri)
  (:import-from #:ningle-actions #:defaction)
  (:import-from #:koya-core/schema
                #:model-name #:model-field #:model-history-p #:field-type #:field-value)
  (:import-from #:koya-core/validate #:blank-value-p)
  (:import-from #:koya-server/usecases/revisions #:list-revisions #:count-revisions #:clear-history)
  (:import-from #:koya-server/usecases/held #:held-names #:held-entry)
  (:import-from #:koya-server/web/lib/target #:target-model #:target-content)
  (:import-from #:koya-server/domain/content #:content-id)
  (:import-from #:koya-server/domain/revision
                #:revision-id #:revision-event #:revision-data #:revision-by
                #:revision-created-at #:changed-keys)
  (:import-from #:koya-server/web/lib/http #:param #:set-response-status)
  (:import-from #:koya-server/web/lib/value-text #:value-text)
  (:import-from #:koya-server/web/lib/assets #:asset-url)
  (:import-from #:koya-server/web/lib/paging #:+page-size+ #:page-number #:last-page #:page-offset)
  (:import-from #:koya-server/web/lib/display #:short-time #:caller-name)
  (:import-from #:koya-server/web/lib/urls #:editor-url)
  (:import-from #:koya-server/web/ui/elements #:~empty-state #:~pager #:~confirm-dialog)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:browse-history #:delete-history #:~history-button #:~history-dialog))
(in-package #:koya-server/web/ui/content/history)

(defun restore-url (space model id revision-id)
  (render-uri (make-uri :path (editor-url space model id) :query `(("revision" . ,revision-id)))))

(defun event-label (event)
  (cond ((string= event "draft") (say "Draft saved"))
        ((string= event "publish") (say "Published"))
        ((string= event "unpublish") (say "Unpublished"))
        ((string= event "discard") (say "Draft discarded"))
        (t event)))

(defun event-class (event)
  (cond ((string= event "publish") "bg-ok/10 text-ok")
        ((string= event "unpublish") "bg-warn/10 text-warn")
        (t "bg-line text-muted")))

(defun id-text-for (space model revisions)
  (multiple-value-bind (media-names content-names) (held-names space model (mapcar #'revision-data revisions))
    (lambda (field id)
      (let ((label (held-entry media-names content-names field id)))
        (if (and label (string/= label id)) (format nil "~a (~a)" label id) id)))))

(defun richtext-document (html)
  (format nil "<!doctype html><html class=\"overflow-hidden\"><head><meta charset=\"utf-8\"><link rel=\"stylesheet\" href=\"~a\"></head>~
               <body class=\"prose prose-sm max-w-none bg-transparent\">~a</body></html>"
          (asset-url "style/dist.css") html))

(defcomp ~richtext (&key html)
  (hsx (iframe :sandbox "allow-same-origin" :srcdoc (richtext-document html) :title (say "rich text")
               :n-on-init "koya.fitContent($el)" :class "block h-16 w-full")))

(defcomp ~value (&key label field value found class)
  (let* ((richtext (and (eq (field-type field) :richtext) (stringp value)))
         (shown (if richtext
                    (and found (not (blank-value-p value)))
                    (value-text field value found label))))
    (hsx
     (div :class (clsx "max-h-64 overflow-auto break-words rounded border px-3 py-2"
                       (if shown class "border-line text-muted"))
       (cond ((not shown) "—")
             (richtext (~richtext :html value))
             (t (hsx (div :class "whitespace-pre-wrap font-mono text-xs leading-5" shown))))))))

(defcomp ~changes (&key label model compared before after)
  (let ((keys (changed-keys model before after)))
    (hsx
     (<> (if (null keys)
             (hsx (p :class "text-sm text-muted" (say "No field changed.")))
             (hsx (div :class "space-y-3"
                    (loop :for key :in keys :collect
                      (let ((field (model-field model key)))
                        (multiple-value-bind (old found-old) (field-value before field)
                          (multiple-value-bind (new found-new) (field-value after field)
                            (hsx (div
                                   (p :class "mb-1 text-sm font-medium" key)
                                   (if compared
                                       (hsx (div :class "grid gap-2 sm:grid-cols-2"
                                              (~value :label label :field field :value old :found found-old
                                                      :class "border-danger/30 bg-danger/5")
                                              (~value :label label :field field :value new :found found-new
                                                      :class "border-ok/30 bg-ok/5")))
                                       (hsx (~value :label label :field field :value new :found found-new
                                                    :class "border-line"))))))))))))))))

(defcomp ~revision (&key space label model id revision previous)
  (hsx
   (li
     (details :class "group"
       (summary :class "row-toggle flex cursor-pointer items-center gap-2 px-4 py-3 text-sm hover:bg-base"
         (span :class "shrink-0 text-muted transition-transform group-open:rotate-90" (~icon :name :next))
         (span :class "min-w-0 flex-1 *:my-0.5 *:mr-2 *:inline-block *:align-middle"
           (span :class (clsx "badge" (event-class (revision-event revision))) (event-label (revision-event revision)))
           (span :class "whitespace-nowrap text-muted" (short-time (revision-created-at revision)))
           (unless (blank-value-p (caller-name (revision-by revision)))
             (hsx (span :class "text-muted" (format nil "· ~a" (caller-name (revision-by revision)))))))
         (a :href (restore-url space model id (revision-id revision)) :class "btn shrink-0" :aria-label (say "Restore")
            (~icon :name :history) (span :class "hidden sm:inline" (say "Restore"))))
       (div :class "border-t border-line px-4 py-3"
         (when (null previous)
           (hsx (p :class "mb-2 text-sm text-muted" (say "The oldest version in this view."))))
         (~changes :label label :model model
                   :compared (and previous t)
                   :before (and previous (revision-data previous))
                   :after (revision-data revision)))))))

(defcomp ~tab (&key browse active children)
  (hsx (button :type "button" :data-action browse :n-on-click "$get(action)"
          :class (clsx "border-b-2 px-3 py-2 text-sm"
                       (if active "border-accent font-medium text-fg" "border-transparent text-muted hover:text-fg"))
          children)))

(defun page-count (space id published-only)
  (last-page (count-revisions space id :published-only published-only)))

(defcomp ~clear-button (&key space model id)
  (hsx
   (<> (button :type "button" :class "btn btn-danger ml-auto mb-1" :commandfor "confirm-clear-history" :command "show-modal"
               :aria-label (say "Clear history")
         (~icon :name :delete) (span :class "hidden sm:inline" (say "Clear history")))
       (~confirm-dialog :id "confirm-clear-history" :title (say "Clear history")
                        :message (say "Clear this content's history? Every saved version is deleted for good; the content stays as it is.")
         (button :type "button" :class "btn btn-danger"
                 :data-action (delete-history :space space :model model :id id)
                 :n-on-click "$post(action).then(koya.closing($el))" :n-bind-disabled "$fetching"
           (~icon :name :delete) (say "Clear history"))))))

(defcomp ~revisions (&key space model content published-only page)
  (let* ((model-name (model-name model))
         (id (content-id content))
         (total (count-revisions space id))
         (pages (page-count space id published-only))
         (page (min page pages))
         (rows (list-revisions space id :published-only published-only
                                  :limit (1+ +page-size+) :offset (page-offset page)))
         (items (subseq rows 0 (min +page-size+ (length rows))))
         (label (id-text-for space model rows))
         (view (if published-only "published" "")))
    (hsx
     (div :id "revisions"
       (nav :class "mb-4 flex items-center gap-1 border-b border-line"
         (~tab :browse (browse-history :space space :model model-name :id id :view "" :page 1)
               :active (not published-only)
               (say "All changes (~a)" total))
         (span :class "text-sm text-muted" :aria-hidden "true" "/")
         (~tab :browse (browse-history :space space :model model-name :id id :view "published" :page 1)
               :active published-only
               (say "Published (~a)" (count-revisions space id :published-only t)))
         (when (plusp total)
           (hsx (~clear-button :space space :model model-name :id id))))
       (if (null items)
           (hsx (~empty-state (if published-only (say "This content has never been published.") (say "No history yet."))))
           (hsx (ul :class "divide-y divide-line overflow-hidden rounded-md border border-line bg-panel"
                  (loop :for (revision previous) :on rows
                        :for n :below (length items)
                        :collect (hsx (~revision :space space :label label :model model :id id
                                                 :revision revision :previous previous))))))
       (~pager :page page :pages pages
               :browse (lambda (n) (browse-history :space space :model model-name :id id :view view :page n)))))))

(defcomp ~history-button (&key space model id)
  (hsx (button :type "button" :class "btn" :commandfor "content-history" :command "show-modal"
               :data-action (browse-history :space space :model model :id id :view "" :page 1)
               :n-on-click "$dispatch('openhistory', action)"
         (~icon :name :history) (say "History"))))

(defcomp ~history-dialog ()
  (hsx
   (dialog :id "content-history" :closedby "any" :class "koya-dialog koya-dialog-wide max-w-4xl"
           :n-scope t :n-on-openhistory.window "$get(e.detail)"
     (div :class "sticky top-0 z-10 flex items-center justify-between gap-4 border-b border-line bg-base px-4 py-3"
       (h2 :class "font-semibold" (say "History"))
       (button :type "button" :commandfor "content-history" :command "close" :class "btn btn-icon" :aria-label (say "Close")
         (~icon :name :close)))
     (div :class "p-4 sm:max-h-[70vh] sm:overflow-y-auto"
       (p :class "mb-4 text-sm text-muted" (say "Every saved version of this content, newest first."))
       (div :id "revisions" :class "text-sm text-muted" (say "Loading…"))))))

(defun content-gone ()
  (set-response-status 404)
  (hsx (div :id "revisions" :class "text-sm text-danger" (say "Content not found."))))

(defaction browse-history :get (params)
  (let* ((space (param params "space"))
         (model (target-model params))
         (content (and model (model-history-p model) (target-content params model))))
    (cond ((null content) (content-gone))
          (t
           (let* ((published-only (equal (param params "view") "published"))
                  (page (min (page-number params) (page-count space (content-id content) published-only))))
             (hsx (~revisions :space space :model model :content content
                              :published-only published-only :page page)))))))

(defaction delete-history :post (params)
  (let* ((space (param params "space"))
         (model (target-model params))
         (content (and model (model-history-p model) (target-content params model))))
    (cond ((null content) (content-gone))
          (t
           (clear-history space model (content-id content))
           (hsx (~revisions :space space :model model :content content :published-only nil :page 1))))))
