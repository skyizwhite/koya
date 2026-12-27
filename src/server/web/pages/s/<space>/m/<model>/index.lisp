(defpackage #:koya-server/web/pages/s/<space>/m/<model>/index
  (:use #:cl #:hsx)
  (:import-from #:koya-core/json #:to-json)
  (:import-from #:quri #:make-uri #:render-uri)
  (:import-from #:cl-ppcre #:regex-replace-all)
  (:import-from #:koya-core/schema
                #:model-kind #:model-name #:model-fields #:field-name #:field-type
                #:webhook-sends-contents-p #:field-many-p #:field-value)
  (:import-from #:koya-core/data #:array-p #:blank-p)
  (:import-from #:koya-server/usecases/spaces #:find-space)
  (:import-from #:koya-server/web/lib/target #:target-model)
  (:import-from #:koya-server/domain/content
                #:content-id #:content-status #:content-data #:+statuses+ #:content-label #:held-ids)
  (:import-from #:koya-server/web/lib/http #:path-param #:redirect-to #:param #:form-list #:replace-url)
  (:import-from #:koya-server/web/lib/paging #:+page-size+ #:page-number)
  (:import-from #:koya-server/web/lib/urls #:content-url #:model-url #:webhook-log-url)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout #:~missing-model)
  (:import-from #:koya-server/web/ui/elements #:~status-badge #:~empty-state #:~pager #:~confirm-dialog #:~search-form
                #:~table-box #:~selected-count #:status-label)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/toast #:~toast #:action-refusal)
  (:import-from #:ningle-actions #:defaction)
  (:import-from #:koya-server/usecases/listing
                #:parse-sort #:content-page #:page-media #:count-contents #:find-object-content)
  (:import-from #:koya-server/usecases/held #:held-names #:held-entry)
  (:import-from #:koya-server/usecases/contents #:bulk-action-p #:apply-to-each)
  (:import-from #:koya-server/web/lib/value-text #:value-text)
  (:import-from #:koya-server/web/lib/presenters #:media-url)
  (:import-from #:koya-server/domain/media #:media-alt)
  (:import-from #:koya-server/domain/query #:sortable-field-p)
  (:import-from #:koya-server/usecases/schema #:find-model)
  (:import-from #:koya-server/usecases/webhooks #:space-webhooks)
  (:import-from #:koya-server/web/ui/content/editor #:show-editor)
  (:import-from #:koya-server/web/ui/inquiry/list #:show-inquiries)
  (:import-from #:koya-server/web/ui/list-fields #:list-fields)
  (:import-from #:koya-server/web/ui/select-filters #:read-selected #:selected-query #:~select-filters)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:@get #:bulk-contents #:browse-contents))
(in-package #:koya-server/web/pages/s/<space>/m/<model>/index)

(defun list-query (state &key (search-text (getf state :search-text)) (status (getf state :status))
                              (selected (getf state :selected))
                              (sort-key (getf state :sort-key)) (page (getf state :page)))
  (list* :q (or search-text "") :status (or status "") :sort (or sort-key "") :page page
         (selected-query selected)))

(defun list-url (space model state &rest overrides)
  (render-uri (make-uri :path (model-url space model)
                        :query (loop :for (key value) :on (apply #'list-query state overrides) :by #'cddr
                                     :unless (if (eq key :page) (<= value 1) (blank-p value))
                                       :collect (cons (string-downcase key) value)))))

(defparameter +preview-length+ 120)

(defparameter +column-widths+
  '((:text      . "w-56")
    (:textarea  . "w-64")
    (:richtext  . "w-64")
    (:number    . "w-24")
    (:boolean   . "w-20")
    (:date      . "w-28")
    (:datetime  . "w-40")
    (:select    . "w-36")
    (:media     . "w-36")
    (:reference . "w-48")
    (:slug      . "w-48")))

(defun column-width (field)
  (or (cdr (assoc (field-type field) +column-widths+)) "w-48"))

(defparameter +status-width+ "w-28")

(defparameter +row-height+ "h-14")

(defun id-label-for (space model contents)
  (multiple-value-bind (media-names content-names)
      (held-names space model (mapcar (lambda (content) (content-data content :draft t)) contents)
                  :fields (remove :repeater (model-fields model) :key #'field-type))
    (lambda (field id)
      (or (held-entry media-names content-names field id) id))))

(defun collapse-whitespace (string)
  (string-trim " " (regex-replace-all "\\s+" string " ")))

(defun truncate-text (string &optional (limit +preview-length+))
  (if (> (length string) limit)
      (format nil "~a…" (subseq string 0 limit))
      string))

(defun field-preview (field data label)
  (multiple-value-bind (value found) (field-value data field)
    (if (eq (field-type field) :repeater)
        (and (array-p value) (plusp (length value)) (say "~a row~:p" (length value)))
        (let ((text (value-text field value found label)))
          (and text (truncate-text (collapse-whitespace text)))))))

(defcomp ~media-cell (&key field id media more)
  (let ((found (gethash id media)))
    (hsx
     (td :class (clsx "py-2 pr-4" (if found "" "text-muted"))
       (div :class (clsx "flex items-center gap-2" (column-width field))
         (if found
             (hsx (img :src (media-url found :absolute nil) :alt (media-alt found)
                       :loading "lazy" :decoding "async"
                       :class "h-10 w-10 rounded object-cover"))
             (hsx (div :class "line-clamp-2 break-all" (say "~a (missing)" id))))
         (when (and more (plusp more))
           (hsx (span :class "text-xs text-muted" (format nil "+~a" more)))))))))

(defcomp ~preview-cell (&key field content label media)
  (let* ((data (content-data content :draft t))
         (ids (and (eq (field-type field) :media)
                   (held-ids (field-value data field) (field-many-p field)))))
    (if ids
        (hsx (~media-cell :field field :id (first ids) :media media :more (1- (length ids))))
        (let ((preview (field-preview field data label)))
          (hsx (td :class (clsx "py-2 pr-4" (if preview "" "text-muted"))
                 (div :class (clsx "line-clamp-2" (column-width field)) (or preview "—"))))))))

(defun browse-url (space model state &rest overrides &key clear &allow-other-keys)
  (apply #'browse-contents :space space :model model
         (append (apply #'list-query state :allow-other-keys t overrides) (list :clear (if clear "1" "")))))

(defcomp ~sort-input (&key sort-key)
  (hsx (input :type "hidden" :id "filter-sort" :name "sort" :value (or sort-key ""))))

(defcomp ~filters-clear (&key space model state)
  (hsx
   (span :id "filters-clear" :class "inline-flex min-h-[2.125rem] items-center"
     (when (filtered-p state)
       (hsx (button :type "button" :class "btn"
                    :data-action (browse-url space model state :search-text "" :status "" :selected nil :page 1 :clear t)
                    :n-on-click "$get(action)"
              (say "Clear")))))))

(defcomp ~filters (&key space model schema-model state)
  (let ((status (getf state :status)))
    (hsx
     (~search-form :id "filters" :action (model-url space model)
           :url (browse-contents :space space :model model)
           :class "mb-6 flex flex-wrap items-center gap-x-3 gap-y-2 rounded-md border border-line bg-panel px-4 py-3"
       (~sort-input :sort-key (getf state :sort-key))
       (input :type "search" :name "q" :value (or (getf state :search-text) "") :placeholder (say "Search text and ids")
              :aria-label (say "Search") :class "input w-64 max-w-full")
       (span :class "flex items-center gap-2"
         (label :for "status" :class "text-sm text-muted" (say "Status"))
         (select :id "status" :name "status" :class "text-sm"
           (option :value "" :selected (blank-p status) (say "All"))
           (loop :for value :in +statuses+ :collect
             (hsx (option :value value :selected (equal value status) (status-label value))))))
       (~select-filters :model schema-model :selected (getf state :selected))
       (~filters-clear :space space :model model :state state)))))

(defcomp ~column-header (&key space model field state)
  (let* ((name (field-name field))
         (direction (and (equal name (getf state :sort-name)) (getf state :sort-direction)))
         (next (case direction
                 (:asc (format nil "-~a" name))
                 (:desc nil)
                 (t name))))
    (if (not (sortable-field-p field))
        (hsx (th :class "py-2 pr-4 font-medium" (span :class (clsx "block truncate" (column-width field)) name)))
    (hsx
     (th :class "py-2 pr-4 font-medium"
         :aria-sort (case direction (:asc "ascending") (:desc "descending"))
       (button :type "button"
               :data-action (browse-url space model state :sort-key next :page 1) :n-on-click "$get(action)"
          :class (clsx "flex items-center gap-1 hover:text-fg" (column-width field))
         (if direction
             (hsx (span :class "shrink-0 text-accent" (~icon :name (if (eq direction :asc) :up :down))))
             (hsx (span :class "shrink-0 opacity-50" (~icon :name :sort))))
         (span :class "truncate" name)))))))

(defcomp ~bulk-bar (&key space model state)
  (labels ((url (op)
             (apply #'bulk-contents :space space :model model :op op (list-query state)))
           (action (op class icon label title message &key icon-only-narrow)
             (let ((dialog (format nil "confirm-bulk-~a" op)))
               (hsx (<> (button :type "button" :class class :commandfor dialog :command "show-modal"
                                :aria-label (and icon-only-narrow label)
                          (~icon :name icon)
                          (if icon-only-narrow
                              (hsx (span :class "hidden sm:inline" label))
                              label))
                        (~confirm-dialog :id dialog :title title :message message
                          (button :type "button" :class class
                                  :data-action (url op) :n-on-click "$post(action, { id: chosen }).then(koya.closing($el))"
                                  :n-bind-disabled "$fetching"
                            (~icon :name icon) label)))))))
    (hsx
     (div :hidden t :n-bind-hidden "!count()"
          :class "sticky bottom-4 z-20 mt-3 flex flex-col gap-2 rounded-md border border-line bg-panel px-4 py-2 text-sm shadow-lg sm:flex-row sm:items-center sm:gap-4"
       (~selected-count)
       (div :class "flex flex-1 items-center justify-between gap-2"
         (div :class "flex items-center gap-2"
           (action "publish" "btn" :publish (say "Publish") (say "Publish contents")
                   (say "Publish the selected contents? The site shows each of them as it is now."))
           (action "unpublish" "btn" :unpublish (say "Unpublish") (say "Unpublish contents")
                   (say "Unpublish the selected contents? They come off the site and stay here as drafts.")))
         (action "delete" "btn btn-danger" :delete (say "Delete") (say "Delete contents")
                 (say "Delete the selected contents? This cannot be undone.") :icon-only-narrow t))))))

(defun read-state (params model)
  (let ((status (let ((s (param params "status"))) (and (member s +statuses+ :test #'equal) s))))
    (multiple-value-bind (sort-name sort-direction) (parse-sort (param params "sort") model)
      (list :page (page-number params) :search-text (param params "q") :status status
            :selected (read-selected params model)
            :sort-name sort-name :sort-direction sort-direction
            :sort-key (and sort-name (if (eq sort-direction :desc) (format nil "-~a" sort-name) sort-name))))))

(defun fetch-page (space model state)
  (content-page space model :page (getf state :page) :page-size +page-size+
                            :search-text (getf state :search-text)
                            :status (getf state :status)
                            :selected (getf state :selected)
                            :sort-name (getf state :sort-name) :sort-direction (getf state :sort-direction)))

(defun filtered-p (state)
  (not (and (blank-p (getf state :search-text)) (blank-p (getf state :status)) (null (getf state :selected)))))

(defcomp ~content-count (&key space model state total)
  (hsx (span :id "content-count" :class "ml-3 text-base font-normal text-muted"
         (if (filtered-p state)
             (say "~a of ~a" total (count-contents space (model-name model)))
             (say "~a content~:p" total)))))

(defcomp ~content-list (&key space model state contents pages)
  (let ((model-name (model-name model))
        (fields (list-fields model))
        (label (id-label-for space model contents))
        (media (page-media space model contents))
        (page (getf state :page))
        (search-text (getf state :search-text))
        (status (getf state :status)))
    (hsx
     (div :id "contents"
       (if (null contents)
           (hsx (~empty-state (cond ((not (blank-p search-text)) (say "Nothing matches this search."))
                                    ((getf state :selected) (say "Nothing matches these filters."))
                                    ((not (blank-p status)) (say "No contents with this status."))
                                    (t (say "No contents yet.")))))
           (hsx (form :method "post" :n-scope "koya.bulk({ ids })" :data-ids (to-json (map 'vector #'content-id contents))
                  (~table-box :id "contents-table"
                    (table :class "w-full text-sm"
                      (thead (tr :class "border-b border-line text-left text-muted"
                               (th :class "py-2 pl-4 pr-2"
                                 (input :type "checkbox"
                                        :n-bind-checked "all()" :n-bind-indeterminate "partly()" :n-on-change "pickAll($el.checked)"
                                        :aria-label (say "Select every content on this page")))
                               (th :class "py-2 pr-4 font-medium" (div :class +status-width+ (say "status")))
                               (loop :for field :in fields :collect
                                 (hsx (~column-header :space space :model model-name :field field :state state)))
                               (th)))
                      (tbody :class "divide-y divide-line"
                        (loop :for content :in contents :collect
                          (hsx (tr :class (clsx "group relative transition hover:bg-base" +row-height+)
                                 (td :class "relative z-10 py-2 pl-4 pr-2"
                                   (input :type "checkbox" :name "id" :value (content-id content)
                                          :n-bind-checked "picked($el.value)" :n-on-change "pick($el.value, $el.checked)"
                                          :aria-label (say "Select ~a" (content-label content model))))
                                 (td :class "py-2 pr-4 whitespace-nowrap"
                                   (div :class +status-width+ (~status-badge :status (content-status content))))
                                 (loop :for field :in fields :collect
                                   (hsx (~preview-cell :field field :content content :label label :media media)))
                                 (td :class "py-2 pl-4 pr-4 text-right text-muted group-hover:text-accent"
                                   (a :href (content-url space model-name (content-id content))
                                      :class "after:absolute after:inset-0"
                                      :aria-label (say "Open ~a" (content-label content model))
                                     "›"))))))))
                  (~bulk-bar :space space :model model-name :state state))))
       (~pager :page page :pages pages
               :browse (lambda (n) (browse-url space model-name state :page n)))))))

(defcomp ~list-page (&key space model state contents total pages)
  (let ((model-name (model-name model)))
    (hsx
     (~layout :space space :here model-name
       (div :class "mb-6 flex flex-wrap items-center justify-between gap-3"
         (h1 :class "text-2xl font-bold" model-name
           (~content-count :space space :model model :state state :total total))
         (div :class "flex items-center gap-2"
           (when (some (lambda (h) (webhook-sends-contents-p h model-name)) (space-webhooks space))
             (hsx (a :href (webhook-log-url space :model model-name) :class "btn"
                     (~icon :name :webhook) (say "Webhooks"))))
           (a :href (content-url space model-name "new") :class "btn btn-primary"
              (~icon :name :plus) (say "New content"))))
       (~filters :space space :model model-name :schema-model model :state state)
       (~content-list :space space :model model :state state :contents contents :pages pages)))))

(defun answer-list (space model state &key message kind clear)
  (multiple-value-bind (contents total pages) (fetch-page space model state)
    (when (> (getf state :page) pages)
      (setf (getf state :page) pages)
      (multiple-value-setq (contents total pages) (fetch-page space model state)))
    (let ((model-name (model-name model)))
      (replace-url (list-url space model-name state))
      (hsx (<> (~content-list :space space :model model :state state :contents contents :pages pages)
               (~content-count :space space :model model :state state :total total)
               (if clear
                   (hsx (~filters :space space :model model-name :schema-model model
                                  :state (list :sort-key (getf state :sort-key))))
                   (hsx (<> (~sort-input :sort-key (getf state :sort-key))
                            (~filters-clear :space space :model model-name :state state))))
               (if message (hsx (~toast :message message :kind kind)) (hsx (<>))))))))

(defun @get (params)
  (let* ((space (path-param params :space))
         (model-name (path-param params :model))
         (model (and (find-space space) (find-model space model-name))))
    (cond ((null model) (hsx (~missing-model :space space)))
          ((eq (model-kind model) :object)
           (show-editor params space model (find-object-content space model-name)))
          ((eq (model-kind model) :inquiry)
           (show-inquiries params space model))
          (t
           (set-title (format nil "~a · ~a · koya" model-name space))
           (let ((state (read-state params model)))
             (multiple-value-bind (contents total pages) (fetch-page space model state)
               (if (> (getf state :page) pages)
                   (redirect-to (list-url space model-name state :page pages) 302)
                   (hsx (~list-page :space space :model model :state state
                                    :contents contents :total total :pages pages)))))))))

(defun bulk-message (action done skipped failed message)
  (let ((publish (equal action "publish")))
    (format nil "~a~@[ ~a~]~@[ ~a~]"
            (cond (publish (say "Published ~a content~:p." done))
                  ((equal action "unpublish") (say "Unpublished ~a content~:p." done))
                  (t (say "Deleted ~a content~:p." done)))
            (when (plusp skipped)
              (if publish
                  (say "~a ~:*~[were~;was~:;were~] already published." skipped)
                  (say "~a ~:*~[were~;was~:;were~] not published." skipped)))
            (when (plusp failed)
              (say "~a could not be~@[: ~a~]." failed message)))))

(defaction bulk-contents :post (params)
  (let ((space (param params "space"))
        (model (target-model params))
        (op (param params "op"))
        (ids (form-list params "id")))
    (cond ((or (null model) (not (bulk-action-p op)))
           (action-refusal (say "Unknown model or action.") 404))
          (t
           (multiple-value-bind (message kind)
               (if (null ids)
                   (values (say "Nothing was selected.") :error)
                   (multiple-value-bind (done skipped failed first) (apply-to-each space model ids op)
                     (values (bulk-message op done skipped failed first) (if (plusp failed) :error :ok))))
             (answer-list space model (read-state params model) :message message :kind kind))))))

(defaction browse-contents :get (params)
  (let ((space (param params "space"))
        (model (target-model params)))
    (if (and model (eq (model-kind model) :list))
        (answer-list space model (read-state params model) :clear (equal (param params "clear") "1"))
        (action-refusal (say "Unknown model.") 404))))
