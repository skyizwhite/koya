(defpackage #:koya-server/web/pages/s/<space>/m/<model>/<id>/history
  (:use #:cl #:hsx)
  (:import-from #:quri #:make-uri #:render-uri)
  (:import-from #:ningle-actions #:defaction)
  (:import-from #:koya-core/schema
                #:model-kind #:model-name #:model-field #:model-history-p #:field-type #:field-value)
  (:import-from #:koya-core/validate #:blank-value-p)
  (:import-from #:koya-server/usecases/revisions #:list-revisions #:count-revisions #:clear-history)
  (:import-from #:koya-server/usecases/held #:held-names #:held-entry)
  (:import-from #:koya-server/usecases/contents #:find-content)
  (:import-from #:koya-server/web/lib/target #:target-model #:target-content)
  (:import-from #:koya-server/domain/content #:content-id #:content-label)
  (:import-from #:koya-server/domain/revision
                #:revision-id #:revision-event #:revision-data #:revision-by
                #:revision-created-at #:changed-keys)
  (:import-from #:koya-server/web/lib/http #:path-param #:param #:set-response-status #:replace-url)
  (:import-from #:koya-server/domain/errors #:not-found)
  (:import-from #:koya-server/web/lib/value-text #:value-text)
  (:import-from #:koya-server/web/lib/assets #:asset-url)
  (:import-from #:koya-server/web/lib/paging #:+page-size+ #:page-number #:last-page #:page-offset)
  (:import-from #:koya-server/web/lib/display #:short-time #:caller-name)
  (:import-from #:koya-server/web/lib/urls #:content-url #:model-url #:history-url #:editor-url)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout)
  (:import-from #:koya-server/web/ui/elements #:~empty-state #:~pager #:~confirm-dialog)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/toast #:~toast #:action-refusal)
  (:import-from #:koya-server/usecases/schema #:resolve-model)
  (:export #:@get #:browse-history #:clear-history-action))
(in-package #:koya-server/web/pages/s/<space>/m/<model>/<id>/history)

(defun restore-url (space model id revision-id)
  (render-uri (make-uri :path (editor-url space model id) :query `(("revision" . ,revision-id)))))

(defparameter +events+
  '(("draft" . "Draft saved")
    ("publish" . "Published")
    ("unpublish" . "Unpublished")
    ("discard" . "Draft discarded")))

(defun event-label (event) (or (cdr (assoc event +events+ :test #'string=)) event))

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
  (hsx (iframe :sandbox "allow-same-origin" :srcdoc (richtext-document html) :title "rich text"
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
             (hsx (p :class "text-sm text-muted" "No field changed."))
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
         (a :href (restore-url space model id (revision-id revision)) :class "btn shrink-0" :aria-label "Restore"
            (~icon :name :history) (span :class "hidden sm:inline" "Restore")))
       (div :class "border-t border-line px-4 py-3"
         (when (null previous)
           (hsx (p :class "mb-2 text-sm text-muted" "The oldest version in this view.")))
         (~changes :label label :model model
                   :compared (and previous t)
                   :before (and previous (revision-data previous))
                   :after (revision-data revision)))))))

(defcomp ~tab (&key href browse active children)
  (hsx (a :href href :n-scope t :data-get-url browse :n-on-click "koya.follow(e) && read(getUrl)"
          :class (clsx "border-b-2 px-3 py-2 text-sm"
                       (if active "border-accent font-medium text-fg" "border-transparent text-muted hover:text-fg"))
          children)))

(defun page-count (space id published-only)
  (last-page (count-revisions space id :published-only published-only)))

(defcomp ~clear-button (&key space model id)
  (hsx
   (<> (button :type "button" :class "btn btn-danger ml-auto mb-1" :commandfor "confirm-clear-history" :command "show-modal"
               :aria-label "Clear history"
         (~icon :name :delete) (span :class "hidden sm:inline" "Clear history"))
       (~confirm-dialog :id "confirm-clear-history" :title "Clear history"
                        :message "Clear this content's history? Every saved version is deleted for good; the content stays as it is."
         (button :type "button" :class "btn btn-danger" :commandfor "confirm-clear-history" :command "close"
                 :n-scope t :data-post-url (clear-history-action :space space :model model :id id)
                 :n-on-click "write(postUrl)"
           (~icon :name :delete) "Clear history")))))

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
     (div :id "revisions" :n-scope t :n-let-read "$get" :n-let-write "$post"
       (nav :class "mb-4 flex items-center gap-1 border-b border-line"
         (~tab :href (history-url space model-name id)
               :browse (browse-history :space space :model model-name :id id :view "" :page 1)
               :active (not published-only)
               (format nil "All changes (~a)" total))
         (span :class "text-sm text-muted" :aria-hidden "true" "/")
         (~tab :href (history-url space model-name id :published-only t)
               :browse (browse-history :space space :model model-name :id id :view "published" :page 1)
               :active published-only
               (format nil "Published (~a)" (count-revisions space id :published-only t)))
         (when (plusp total)
           (hsx (~clear-button :space space :model model-name :id id))))
       (if (null items)
           (hsx (~empty-state (if published-only "This content has never been published." "No history yet.")))
           (hsx (ul :class "divide-y divide-line overflow-hidden rounded-md border border-line bg-panel"
                  (loop :for (revision previous) :on rows
                        :for n :below (length items)
                        :collect (hsx (~revision :space space :label label :model model :id id
                                                 :revision revision :previous previous))))))
       (~pager :page page :pages pages
               :href (lambda (n) (history-url space model-name id :published-only published-only :page n))
               :browse (lambda (n) (browse-history :space space :model model-name :id id :view view :page n)))))))

(defcomp ~history-page (&key space model content published-only page)
  (let ((model-name (model-name model))
        (id (content-id content)))
    (hsx
     (~layout :space space
              :crumbs (if (eq (model-kind model) :object)
                          (list (cons model-name (model-url space model-name)) (cons "History" nil))
                          (list (cons model-name (model-url space model-name))
                                (cons (content-label content model) (content-url space model-name id))
                                (cons "History" nil)))
       (h1 :class "mb-2 text-2xl font-bold" "History")
       (p :class "mb-4 text-sm text-muted"
         "Every saved version of this content, newest first.")
       (~revisions :space space :model model :content content :published-only published-only :page page)))))

(defaction browse-history :get (params)
  (let* ((space (param params "space"))
         (model (target-model params))
         (content (and model (model-history-p model) (target-content params model))))
    (cond ((null content) (action-refusal "Content not found." 404))
          (t
           (let* ((published-only (equal (param params "view") "published"))
                  (page (min (page-number params) (page-count space (content-id content) published-only))))
             (replace-url (history-url space (model-name model) (content-id content)
                                       :published-only published-only :page page))
             (hsx (~revisions :space space :model model :content content
                              :published-only published-only :page page)))))))

(defaction clear-history-action :post (params)
  (let* ((space (param params "space"))
         (model (target-model params))
         (content (and model (model-history-p model) (target-content params model))))
    (cond ((null content) (action-refusal "Content not found." 404))
          (t
           (clear-history space model (content-id content))
           (replace-url (history-url space (model-name model) (content-id content)))
           (hsx (<> (~revisions :space space :model model :content content :published-only nil :page 1)
                    (~toast :message "History cleared.")))))))

(defun @get (params)
  (handler-case
      (multiple-value-bind (space model) (resolve-model (path-param params :space) (path-param params :model))
        (let ((content (find-content space (model-name model) (path-param params :id))))
          (cond ((null content)
                 (set-response-status 404)
                 (hsx (~layout :space space (h1 :class "text-xl font-bold" "Content not found"))))
                ((not (model-history-p model))
                 (set-response-status 404)
                 (hsx (~layout :space space
                        (h1 :class "text-xl font-bold" (format nil "~a keeps no history" (model-name model))))))
                (t
                 (set-title (format nil "History · ~a · ~a · koya" (model-name model) space))
                 (hsx (~history-page :space space :model model :content content
                                     :published-only (equal (param params "view") "published")
                                     :page (page-number params)))))))
    (not-found ()
      (set-response-status 404)
      (hsx (~layout (h1 :class "text-xl font-bold" "Model not found"))))))
