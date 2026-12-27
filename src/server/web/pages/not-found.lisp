(defpackage #:koya-server/web/pages/not-found
  (:use #:cl #:hsx)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:@not-found))
(in-package #:koya-server/web/pages/not-found)

(defun @not-found ()
  (hsx (main :class "mx-auto max-w-5xl px-4 py-24 text-center"
         (h1 :class "text-2xl font-bold" "404")
         (p :class "mt-2 text-muted" (say "Not found"))
         (a :href "/" :class "btn mt-6" (~icon :name :home) (say "Home")))))
