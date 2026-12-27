(defpackage #:koya-server/web/pages/settings/index
  (:use #:cl #:hsx)
  (:import-from #:koya-server/usecases/settings
                #:display-timezone-name #:display-timezone #:set-display-timezone
                #:+languages+ #:display-language #:set-display-language)
  (:import-from #:koya-server/usecases/lib/timezone #:timezone-names #:format-local)
  (:import-from #:koya-core/time #:now-iso)
  (:import-from #:koya-server/web/lib/http #:param #:send-to)
  (:import-from #:koya-server/web/ui/settings #:settings-page #:~card-error #:answer #:refuse)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/toast #:set-toast)
  (:import-from #:koya-server/web/lib/i18n #:say #:with-language)
  (:import-from #:ningle-actions #:defaction)
  (:export #:@get #:set-language #:set-timezone))
(in-package #:koya-server/web/pages/settings/index)

(defcomp ~language ()
  (hsx
   (section :id "language" :class "rounded-md border border-line bg-panel p-6"
     (h2 :class "mb-1 text-lg font-bold" (say "Language"))
     (p :class "mb-4 text-sm text-muted"
       (say "The language the admin UI is shown in."))
     (~card-error :id "language-error")
     (form :class "flex flex-wrap items-end gap-3"
           :method "post" :action (set-language) :n-scope t :n-on-submit.prevent "$submit(e)"
       (select :name "language" :aria-label (say "Language") :autocomplete "off" :class "text-sm"
         (loop :for (language . name) :in +languages+ :collect
           (hsx (option :value language :selected (equal language (display-language)) name))))
       (button :type "submit" :class "btn btn-primary" :n-bind-disabled "$fetching" (~icon :name :check) (say "Save"))))))

(defcomp ~time-zone ()
  (hsx
   (section :id "time-zone" :class "rounded-md border border-line bg-panel p-6"
     (h2 :class "mb-1 text-lg font-bold" (say "Time zone"))
     (p :class "mb-4 text-sm text-muted"
       (say "Times in the admin UI — created and updated at, datetime fields — are shown and entered in this zone. Stored values and the delivery API stay UTC."))
     (~card-error :id "time-zone-error")
     (form :class "flex flex-wrap items-end gap-3"
           :method "post" :action (set-timezone) :n-scope t :n-on-submit.prevent "$submit(e)"
       (div
         (label :for "timezone" :class "label" (say "IANA name"))
         (input :type "text" :id "timezone" :name "timezone" :list "timezones" :required t :autocomplete "off"
                :value (display-timezone-name) :placeholder "Asia/Tokyo" :class "input mt-1.5 w-64"))
       (datalist :id "timezones"
         (loop :for name :in (timezone-names) :collect (hsx (option :value name))))
       (button :type "submit" :class "btn btn-primary" :n-bind-disabled "$fetching" (~icon :name :check) (say "Save")))
     (p :class "mt-3 text-xs text-muted" (say "Now: ~a" (format-local (now-iso) :timezone (display-timezone)))))))

(defun save-timezone (params)
  (let ((name (string-trim " " (or (param params "timezone") ""))))
    (if (set-display-timezone name)
        (values (say "Times are now shown in ~a." name) nil)
        (values nil (say "~s is not a time zone this server knows. Use an IANA name such as Asia/Tokyo, or UTC." name)))))

(defaction set-language :post (params)
  (let ((language (set-display-language (param params "language"))))
    (cond (language
           (with-language language
             (set-toast (say "The admin UI is now shown in ~a." (cdr (assoc language +languages+ :test #'equal)))))
           (send-to "/settings"))
          (t (refuse (hsx (~card-error :id "language-error" :message (say "Choose one of the languages listed."))))))))

(defaction set-timezone :post (params)
  (multiple-value-bind (message error) (save-timezone params)
    (if error
        (refuse (hsx (~card-error :id "time-zone-error" :message error)))
        (answer (hsx (~time-zone)) message))))

(defun @get (params)
  (declare (ignore params))
  (settings-page :general (say "General") (hsx (~language)) (hsx (~time-zone))))
