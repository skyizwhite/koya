(defpackage #:koya-server/web/ui/side-nav
  (:use #:cl #:hsx)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:~side-nav
           #:~side-nav-item
           #:~side-nav-back
           #:~side-nav-button))
(in-package #:koya-server/web/ui/side-nav)

(defcomp ~side-nav-item (&key href label current children)
  (hsx (a :href href :aria-current (and current "true") :class "side-nav-item" :title label :draggable "false"
         children
         (span :class "truncate" label))))

(defcomp ~side-nav-back (&key class data-previous n-on-init)
  (hsx (li :class (clsx class "mt-4 border-t border-line pt-4") :data-previous data-previous :n-on-init n-on-init
         (~side-nav-item :href "/" :label (say "Back to spaces") (~icon :name :back)))))

(defcomp ~side-nav (&key label title children)
  (hsx
   (nav :id "side-nav" :popover t :aria-label label :class "side-nav"
        :n-scope t :n-on-pagehide.window "$el.hidePopover()"
     (div :class "flex min-h-[2.125rem] items-center justify-between gap-2"
       (p :class "min-w-0 truncate text-2xl font-bold text-fg" :title title title)
       (button :type "button" :class "btn btn-icon side-nav-close" :aria-label (say "Close")
               :commandfor "side-nav" :command "hide-popover"
         (~icon :name :close)))
     children)))

(defcomp ~side-nav-button (&key title)
  (hsx
   (button :type "button" :class "btn side-nav-open" :title title
           :commandfor "side-nav" :command "toggle-popover"
     (~icon :name :menu) (span :class "truncate" title))))
