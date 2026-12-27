(defpackage #:koya-server/web/ui/inquiry/list
  (:use #:cl #:hsx)
  (:import-from #:koya-core/json #:to-json)
  (:import-from #:quri #:make-uri #:render-uri)
  (:import-from #:cl-ppcre #:regex-replace-all)
  (:import-from #:koya-core/schema
                #:model-name #:field-name #:model-statuses #:status-name #:status-archived-p)
  (:import-from #:koya-core/data #:blank-p)
  (:import-from #:koya-server/domain/inquiry
                #:inquiry-id #:inquiry-status #:inquiry-data #:inquiry-created-at #:inquiry-label)
  (:import-from #:koya-server/domain/errors #:koya-error)
  (:import-from #:koya-server/usecases/inquiries #:inquiry-page #:count-inquiries #:change-inquiry #:change-each)
  (:import-from #:koya-server/web/lib/http #:param #:form-list #:replace-url #:redirect-to)
  (:import-from #:koya-server/web/lib/paging #:+page-size+ #:page-number)
  (:import-from #:koya-server/web/lib/urls #:model-url #:content-url)
  (:import-from #:koya-server/web/lib/display #:short-time)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout)
  (:import-from #:koya-server/web/ui/elements #:~empty-state #:~pager #:~confirm-dialog #:~search-form
                #:~table-box #:~selected-count)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/toast #:~toast #:action-refusal #:action-refused)
  (:import-from #:koya-server/web/ui/inquiry/values #:inquiry-value-text #:~status-options #:target-inquiry-model)
  (:import-from #:koya-server/web/ui/list-fields #:list-fields)
  (:import-from #:koya-server/web/ui/select-filters #:read-selected #:selected-query #:~select-filters)
  (:import-from #:ningle-actions #:defaction)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:show-inquiries
           #:browse-inquiries
           #:change-inquiries
           #:set-status))
(in-package #:koya-server/web/ui/inquiry/list)

(defparameter +preview-length+ 80)

(defun list-query (state &key (search-text (getf state :search-text)) (status (getf state :status))
                              (selected (getf state :selected)) (page (getf state :page)))
  (list* :q (or search-text "") :status (or status "") :page page (selected-query selected)))

(defun list-url (space model state &rest overrides)
  (render-uri (make-uri :path (model-url space model)
                        :query (loop :for (key value) :on (apply #'list-query state overrides) :by #'cddr
                                     :unless (if (eq key :page) (<= value 1) (blank-p value))
                                       :collect (cons (string-downcase key) value)))))

(defun browse-url (space model state &rest overrides &key clear &allow-other-keys)
  (apply #'browse-inquiries :space space :model model
         (append (apply #'list-query state :allow-other-keys t overrides) (list :clear (if clear "1" "")))))

(defun action-url (action space model state &rest args)
  (apply action :space space :model model (append args (list-query state))))

(defun read-state (params model)
  (let ((status (param params "status")))
    (list :page (page-number params)
          :search-text (param params "q")
          :status (and (member status (mapcar #'status-name (model-statuses model)) :test #'equal) status)
          :selected (read-selected params model))))

(defun filtered-p (state)
  (not (and (blank-p (getf state :search-text)) (blank-p (getf state :status)) (null (getf state :selected)))))

(defun fetch-page (space model state)
  (inquiry-page space model :page (getf state :page) :page-size +page-size+
                            :search-text (getf state :search-text) :status (getf state :status)
                            :selected (getf state :selected)))

(defun preview (text)
  (let ((text (string-trim " " (regex-replace-all "\\s+" text " "))))
    (if (> (length text) +preview-length+)
        (format nil "~a…" (subseq text 0 +preview-length+))
        text)))

(defcomp ~filters-clear (&key space model state)
  (hsx
   (span :id "filters-clear" :class "inline-flex min-h-[2.125rem] items-center"
     (when (filtered-p state)
       (hsx (button :type "button" :class "btn"
                    :data-action (browse-url space model state :search-text "" :status "" :selected nil :page 1 :clear t)
                    :n-on-click "$get(action)"
              (say "Clear")))))))

(defcomp ~filters (&key space model state)
  (let ((model-name (model-name model)))
    (hsx
     (~search-form :id "filters" :action (model-url space model-name)
                   :url (browse-inquiries :space space :model model-name)
                   :class "mb-6 flex flex-wrap items-center gap-x-3 gap-y-2 rounded-md border border-line bg-panel px-4 py-3"
       (input :type "search" :name "q" :value (or (getf state :search-text) "") :placeholder (say "Search fields and ids")
              :aria-label (say "Search") :class "input w-64 max-w-full")
       (span :class "flex items-center gap-2"
         (label :for "status" :class "text-sm text-muted" (say "Status"))
         (select :id "status" :name "status" :class "text-sm"
           (option :value "" :selected (blank-p (getf state :status))
             (if (some #'status-archived-p (model-statuses model)) (say "All but archived") (say "All")))
           (~status-options :model model :selected (getf state :status))))
       (~select-filters :model model :selected (getf state :selected))
       (~filters-clear :space space :model model-name :state state)))))

(defcomp ~inquiry-count (&key space model state total)
  (hsx (span :id "inquiry-count" :class "ml-3 text-base font-normal text-muted"
         (if (filtered-p state)
             (say "~a of ~a" total (count-inquiries space (model-name model)))
             (say "~a inquir~:@p" total)))))

(defcomp ~bulk-bar (&key space model state)
  (let ((model-name (model-name model)))
    (hsx
     (div :hidden t :n-bind-hidden "!count()"
          :class "sticky bottom-4 z-20 mt-3 flex flex-col gap-2 rounded-md border border-line bg-panel px-4 py-2 text-sm shadow-lg sm:flex-row sm:items-center sm:gap-4"
       (~selected-count)
       (div :class "flex flex-1 items-center justify-between gap-2"
         (div :class "flex items-center gap-2"
           (select :n-ref "moveto" :aria-label (say "Status to move them to") :class "text-sm"
             (~status-options :model model))
           (button :type "button" :class "btn"
                   :data-action (action-url #'change-inquiries space model-name state :op "status")
                   :n-on-click "$post(action, { id: chosen, to: $refs.moveto.value })"
                   :n-bind-disabled "$fetching"
             (say "Change status")))
         (button :type "button" :class "btn btn-danger" :commandfor "confirm-bulk-delete" :command "show-modal"
                 :aria-label (say "Delete")
           (~icon :name :delete) (span :class "hidden sm:inline" (say "Delete")))
         (~confirm-dialog :id "confirm-bulk-delete" :title (say "Delete inquiries")
                          :message (say "Delete the selected inquiries? This cannot be undone.")
           (button :type "button" :class "btn btn-danger"
                   :data-action (action-url #'change-inquiries space model-name state :op "delete")
                   :n-on-click "$post(action, { id: chosen }).then(koya.closing($el))"
                   :n-bind-disabled "$fetching"
             (~icon :name :delete) (say "Delete"))))))))

(defcomp ~inquiry-row (&key space model state inquiry)
  (let ((model-name (model-name model))
        (label (inquiry-label inquiry model)))
    (hsx
     (tr :class "group relative h-14 transition hover:bg-base"
       (td :class "relative z-10 py-2 pl-4 pr-2"
         (input :type "checkbox" :name "id" :value (inquiry-id inquiry)
                :n-bind-checked "picked($el.value)" :n-on-change "pick($el.value, $el.checked)"
                :aria-label (say "Select ~a" label)))
       (td :class "py-2 pr-4 whitespace-nowrap text-muted" (short-time (inquiry-created-at inquiry)))
       (td :class "relative z-10 py-2 pr-4"
         (select :class "text-sm" :aria-label (say "Status of ~a" label) :autocomplete "off"
                 :data-action (action-url #'set-status space model-name state)
                 :data-id (inquiry-id inquiry)
                 :n-on-change "$post(action, { id, to: $el.value }).then(koya.settling($el))"
           (~status-options :model model :selected (inquiry-status inquiry))))
       (loop :for field :in (list-fields model)
             :for text := (inquiry-value-text field (inquiry-data inquiry))
             :collect (hsx (td :class (clsx "py-2 pr-4" (if text "" "text-muted"))
                             (div :class "line-clamp-2 w-48" (if text (preview text) "—")))))
       (td :class "py-2 pl-4 pr-4 text-right text-muted group-hover:text-accent"
         (a :href (content-url space model-name (inquiry-id inquiry))
            :class "after:absolute after:inset-0"
            :aria-label (say "Open ~a" label)
           "›"))))))

(defcomp ~inquiry-list (&key space model state inquiries pages)
  (let ((model-name (model-name model)))
    (hsx
     (div :id "inquiries"
       (if (null inquiries)
           (hsx (~empty-state (cond ((not (blank-p (getf state :search-text))) (say "Nothing matches this search."))
                                    ((getf state :selected) (say "Nothing matches these filters."))
                                    ((getf state :status) (say "No inquiries with this status."))
                                    (t (say "No inquiries yet.")))))
           (hsx (form :method "post" :n-scope "koya.bulk({ ids })"
                          :data-ids (to-json (map 'vector #'inquiry-id inquiries))
                      (~table-box :id "inquiries-table"
                        (table :class "w-full text-sm"
                          (thead (tr :class "border-b border-line text-left text-muted"
                                   (th :class "py-2 pl-4 pr-2"
                                     (input :type "checkbox"
                                            :n-bind-checked "all()" :n-bind-indeterminate "partly()"
                                            :n-on-change "pickAll($el.checked)"
                                            :aria-label (say "Select every inquiry on this page")))
                                   (th :class "py-2 pr-4 font-medium whitespace-nowrap" (say "received at"))
                                   (th :class "py-2 pr-4 font-medium" (say "status"))
                                   (loop :for field :in (list-fields model) :collect
                                     (hsx (th :class "py-2 pr-4 font-medium" (span :class "block w-48 truncate" (field-name field)))))
                                   (th)))
                          (tbody :class "divide-y divide-line"
                            (loop :for inquiry :in inquiries :collect
                              (hsx (~inquiry-row :space space :model model :state state :inquiry inquiry))))))
                      (~bulk-bar :space space :model model :state state))))
       (~pager :page (getf state :page) :pages pages
               :browse (lambda (n) (browse-url space model-name state :page n)))))))

(defun show-inquiries (params space model)
  (let ((model-name (model-name model))
        (state (read-state params model)))
    (set-title (format nil "~a · ~a · koya" model-name space))
    (multiple-value-bind (inquiries total pages) (fetch-page space model state)
      (if (> (getf state :page) pages)
          (redirect-to (list-url space model-name state :page pages) 302)
          (hsx (~layout :space space :here model-name
                 (h1 :class "mb-6 text-2xl font-bold" model-name
                   (~inquiry-count :space space :model model :state state :total total))
                 (~filters :space space :model model :state state)
                 (~inquiry-list :space space :model model :state state :inquiries inquiries :pages pages)))))))

(defun answer-list (space model state &key message kind clear)
  (multiple-value-bind (inquiries total pages) (fetch-page space model state)
    (when (> (getf state :page) pages)
      (setf (getf state :page) pages)
      (multiple-value-setq (inquiries total pages) (fetch-page space model state)))
    (let ((model-name (model-name model)))
      (replace-url (list-url space model-name state))
      (hsx (<> (~inquiry-list :space space :model model :state state :inquiries inquiries :pages pages)
               (~inquiry-count :space space :model model :state state :total total)
               (if clear
                   (hsx (~filters :space space :model model :state (list :page 1)))
                   (hsx (~filters-clear :space space :model model-name :state state)))
               (if message (hsx (~toast :message message :kind kind)) (hsx (<>))))))))

(defmacro with-inquiry-model ((space model) params &body body)
  `(let ((,space (param ,params "space"))
         (,model (target-inquiry-model ,params)))
     (if ,model
         (progn ,@body)
         (action-refusal (say "Unknown model.") 404))))

(defaction browse-inquiries :get (params)
  (with-inquiry-model (space model) params
    (answer-list space model (read-state params model) :clear (equal (param params "clear") "1"))))

(defun bulk-message (op done failed message)
  (format nil "~a~@[ ~a~]"
          (if (equal op "delete") (say "Deleted ~a inquir~:@p." done) (say "Moved ~a inquir~:@p." done))
          (when (plusp failed) (say "~a could not be~@[: ~a~]." failed message))))

(defaction change-inquiries :post (params)
  (with-inquiry-model (space model) params
    (let ((op (param params "op"))
          (ids (form-list params "id")))
      (cond ((not (member op '("delete" "status") :test #'equal))
             (action-refusal (say "Unknown action.") 404))
            ((null ids)
             (answer-list space model (read-state params model) :message (say "Nothing was selected.") :kind :error))
            (t
             (handler-case
                 (multiple-value-bind (done failed message)
                     (change-each space model ids op :status (param params "to"))
                   (answer-list space model (read-state params model)
                                :message (bulk-message op done failed message)
                                :kind (if (plusp failed) :error :ok)))
               (koya-error (e) (action-refused e))))))))

(defaction set-status :post (params)
  (with-inquiry-model (space model) params
    (handler-case
        (progn (change-inquiry space model (or (param params "id") "") :status (param params "to"))
               (answer-list space model (read-state params model) :message (say "Status changed.")))
      (koya-error (e) (action-refused e)))))
