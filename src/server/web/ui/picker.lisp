(defpackage #:koya-server/web/ui/picker
  (:use #:cl #:hsx)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:~picker-dialog))
(in-package #:koya-server/web/ui/picker)

(defcomp ~picker-dialog (&key id class title url add-label)
  (hsx
   (dialog :id id :closedby "any" :class (clsx "koya-dialog koya-dialog-wide" class)
           :n-scope "koya.picker($el, { action })" :data-action url :n-on-openpicker "open(e.detail)"
     (div :class "flex items-center justify-between border-b border-line px-4 py-3"
       (h2 :class "font-semibold" title)
       (button :type "button" :commandfor id :command "close" :class "btn btn-icon" :aria-label (say "Close")
         (~icon :name :close)))
     (div :id (format nil "~a-content" id) :class "max-h-[70vh] overflow-y-auto p-4"
       (div :id (format nil "~a-body" id) :class "text-sm text-muted" (say "Loading…")))
     (div :class "flex items-center justify-end gap-3 border-t border-line px-4 py-3" :hidden t
          :n-bind-hidden "!many"
       (span :class "text-sm text-muted" :data-selected (say "{count} selected")
             :n-bind-textcontent "koya.fill(selected, { count: chosen.length })")
       (button :type "button" :class "btn btn-primary"
               :n-on-click "done()" :n-bind-disabled "!chosen.length"
         (~icon :name :check) add-label)))))
