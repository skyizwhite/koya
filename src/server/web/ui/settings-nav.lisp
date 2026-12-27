(defpackage #:koya-server/web/ui/settings-nav
  (:use #:cl #:hsx)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/side-nav #:~side-nav #:~side-nav-item)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:~settings-nav))
(in-package #:koya-server/web/ui/settings-nav)

(defcomp ~settings-nav (&key here)
  (hsx
   (~side-nav :label (say "Settings") :title (say "Settings")
     (ul :class "mt-6 space-y-0.5"
       (li (~side-nav-item :href "/settings" :label (say "General") :current (eq here :general) (~icon :name :settings)))
       (li (~side-nav-item :href "/settings/security" :label (say "Security") :current (eq here :security)
             (~icon :name :shield)))
       (li (~side-nav-item :href "/settings/info" :label (say "Info") :current (eq here :info) (~icon :name :info)))
       (li :class "invisible mt-4 border-t border-line pt-4"
           :data-previous (say "Back")
           :n-on-init "koya.back($el.firstElementChild, ['/settings', '/login'], { previous }); $el.classList.remove('invisible')"
         (~side-nav-item :href "/" :label (say "Back to spaces") (~icon :name :back)))))))
