(defpackage #:koya-server/web/ui/elements
  (:use #:cl #:hsx)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/lib/urls #:editor-url)
  (:import-from #:koya-core/schema #:model-kind #:model-name)
  (:import-from #:koya-server/web/lib/i18n #:say #:say-text)
  (:export #:~errors
           #:~referrers
           #:~empty-state
           #:~status-badge
           #:status-label
           #:~selected-count
           #:~table-box
           #:~pager
           #:~search-form
           #:~confirm-dialog
           #:~sticky-header))
(in-package #:koya-server/web/ui/elements)

(defcomp ~errors (&key id errors)
  (hsx
   (<> (when (or id errors)
         (hsx (div :id id :hidden (null errors)
                   :class "mb-6 rounded-md border border-danger/40 bg-danger/5 px-4 py-3 text-sm text-danger"
                (ul :class "list-disc pl-5"
                  (loop :for e :in errors :collect
                    (hsx (li (strong (getf e :field)) " " (say-text (getf e :message))))))))))))

(defcomp ~referrers (&key space heading references)
  (hsx
   (<> (when references
         (hsx (details :class "group text-sm"
                (summary :class "row-toggle inline-flex cursor-pointer items-center gap-1 text-muted hover:text-fg"
                  (span :class "transition-transform group-open:rotate-90" (~icon :name :next))
                  heading)
                (ul :class "mt-1 space-y-0.5 pl-5"
                  (loop :for reference :in references
                        :for model := (getf reference :model)
                        :for id := (getf reference :id)
                        :for label := (getf reference :label)
                        :for model-only := (and (eq (model-kind model) :object) (equal label id))
                        :collect
                    (hsx (li (unless model-only
                               (hsx (span :class "mr-2 text-xs text-muted" (model-name model))))
                             (a :href (editor-url space model id)
                                :class "text-fg hover:underline"
                               (if model-only (model-name model) label))))))))))))

(defcomp ~empty-state (&key children)
  (hsx (div :class "rounded-md border border-dashed border-line px-6 py-10 text-center text-sm text-muted" children)))

(defun status-label (status)
  (cond ((string= status "published") (say "published"))
        ((string= status "published+draft") (say "published+draft"))
        (t (say "draft"))))

(defcomp ~status-badge (&key status)
  (let ((class (cond ((string= status "published") "bg-ok/10 text-ok")
                     ((string= status "published+draft") "bg-warn/10 text-warn")
                     (t "bg-line text-muted"))))
    (hsx (span :class (clsx "badge" class) (status-label status)))))

(defcomp ~table-box (&key id children)
  (hsx (div :id id :class "overflow-x-auto rounded-md border border-line bg-panel" :n-on-init "koya.keepScroll($el)"
         children)))

(defcomp ~pager (&key page pages browse)
  (flet ((link (n)
           (hsx (button :type "button" :class "btn" :data-action (funcall browse n) :n-on-click "$get(action)"
                   (if (< n page)
                       (hsx (<> (~icon :name :prev) (say "Previous")))
                       (hsx (<> (say "Next") (~icon :name :next))))))))
    (hsx
     (<> (when (> pages 1)
           (hsx (nav :class "mt-8 flex items-center justify-center gap-3 text-sm"
                  (when (> page 1) (link (1- page)))
                  (span :class "text-muted" (say "Page ~a of ~a" page pages))
                  (when (< page pages) (link (1+ page))))))))))

(defcomp ~selected-count (&key class)
  (hsx (span :class (clsx "text-muted" class) :data-selected (say "{count} selected")
             :n-bind-textcontent "koya.fill(selected, { count: count() })")))

(defcomp ~search-form (&key url changes-only children rest)
  (hsx
   (form (append rest
                 (list :method "get" :n-scope "koya.search()" :data-action url
                       :n-on-submit.prevent "ask(action, $el, true)"
                       :n-on-input.debounce300 (and (not changes-only) "ask(action, $el)")
                       :n-on-change "ask(action, $el)"))
     children)))

(defcomp ~confirm-dialog (&key id title message children)
  (hsx
   (dialog :id id :closedby "any" :class "koya-dialog max-w-sm"
     (div :class "flex items-center justify-between gap-4 border-b border-line px-4 py-3"
       (h2 :class "font-semibold" title)
       (button :type "button" :commandfor id :command "close" :class "btn btn-icon" :aria-label (say "Close")
         (~icon :name :close)))
     (p :class "px-4 py-4 text-sm" message)
     (div :class "flex justify-end gap-2 border-t border-line px-4 py-3"
       (button :type "button" :commandfor id :command "close" :class "btn" (say "Cancel"))
       children))))

(defcomp ~sticky-header (&key children)
  (hsx
   (div :class "sticky-bar sticky top-0 z-10 -mx-4 -mt-3 mb-8 border-b border-line px-4 py-3 before:absolute before:inset-0 before:-z-10 before:bg-base/95 before:backdrop-blur lg:top-header lg:-mt-8 lg:pt-8"
     children)))
