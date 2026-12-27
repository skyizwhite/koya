(defpackage #:koya-server/web/pages/settings/info
  (:use #:cl #:hsx)
  (:import-from #:koya-server/usecases/releases #:release-status)
  (:import-from #:koya-server/version #:+version+ #:+repository+)
  (:import-from #:koya-server/web/ui/settings #:settings-page)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/lib/i18n #:say #:say-inline)
  (:import-from #:ningle-actions #:defaction)
  (:export #:@get #:check-release))
(in-package #:koya-server/web/pages/settings/info)

(defcomp ~text-link (&key href children)
  (hsx (a :href href :target "_blank" :rel "noopener" :class "inline-flex items-center gap-1 text-accent hover:underline"
          children (~icon :name :external))))

(defcomp ~checking-release (&key on-init)
  (hsx (div :id "release" :class "text-muted" :data-action (check-release) :n-scope t :n-on-init on-init
         (say "Checking for a new version…"))))

(defcomp ~release ()
  (multiple-value-bind (status latest url) (release-status +version+ +repository+)
    (if (eq status :asking)
        (hsx (~checking-release :on-init "$debounce(() => $get(action), 1000)"))
        (hsx
         (div :id "release" :class "flex flex-wrap items-center gap-x-3 gap-y-1"
           (ecase status
             (:current
              (hsx (span :class "inline-flex items-center gap-1.5 text-ok" (~icon :name :check) (say "koya is up to date."))))
             (:behind
              (hsx (a :href url :target "_blank" :rel "noopener" :class "inline-flex items-center gap-1.5 text-warn hover:underline"
                      (~icon :name :update) (say "New version ~a is available." latest))))
             (:unknown
              (hsx (<>
                     (span :class "text-muted" (say "The latest version could not be checked."))
                     (~text-link :href (format nil "~a/releases" +repository+) (say "Releases")))))))))))

(defcomp ~info ()
  (hsx
   (section :id "info" :class "rounded-md border border-line bg-panel p-6"
     (div :class "space-y-3 text-sm"
       (h2 :class "text-xl font-bold" (format nil "koya ~a" +version+))
       (~checking-release :on-init "$get(action)")
       (p :class "flex flex-wrap items-center gap-x-3 gap-y-1 text-muted"
         (~text-link :href +repository+ (say "Source code"))
         (span (say-inline "Licensed under the ~a or later"
                          (hsx (a :href "https://www.gnu.org/licenses/agpl-3.0.html" :target "_blank" :rel "noopener"
                                  :class "text-accent hover:underline" "GNU AGPL v3.0")))))))))

(defaction check-release :get (params)
  (declare (ignore params))
  (hsx (~release)))

(defun @get (params)
  (declare (ignore params))
  (settings-page :info (say "Info") (hsx (~info))))
