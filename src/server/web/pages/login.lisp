(defpackage #:koya-server/web/pages/login
  (:use #:cl #:hsx)
  (:import-from #:ningle-actions #:defaction)
  (:import-from #:koya-server/web/lib/auth
                #:session-login #:public-path #:session-owner-p #:local-path-p)
  (:import-from #:koya-server/usecases/settings #:totp-enabled-p)
  (:import-from #:koya-server/usecases/auth #:logging-in-on-p)
  (:import-from #:koya-server/web/lib/assets #:asset-url)
  (:import-from #:koya-server/web/lib/http #:redirect-to #:param #:set-response-status #:send-to)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/lib/i18n #:say #:say-inline)
  (:export #:@get #:log-in))
(in-package #:koya-server/web/pages/login)

(defcomp ~short-secret ()
  (hsx
   (div :id "login" :class "space-y-2 text-sm"
     (p :class "text-danger" (say "Logging in is off: KOYA_SECRET is not set or is too short."))
     (p (say-inline "Set a longer one, such as the output of ~a, and restart the server. Nothing else changes."
                   (hsx (code "openssl rand -hex 32")))))))

(defcomp ~login-fields (&key error next)
  (hsx
   (form :id "login" :class "space-y-4"
         :method "post" :action (log-in) :n-scope t :n-on-submit.prevent "$submit(e)"
     (when next (hsx (input :type "hidden" :name "next" :value next)))
     (div
       (label :for "username" :class "label" (say "Account"))
       (input :type "text" :id "username" :name "username" :value "owner" :autocomplete "username"
              :readonly t :tabindex "-1" :class "input mt-1.5"))
     (div
       (label :for "secret" :class "label" (say "Owner secret"))
       (input :type "password" :id "secret" :name "secret" :autocomplete "current-password"
              :required t :autofocus t :class "input mt-1.5"))
     (when (totp-enabled-p)
       (hsx (div
              (label :for "code" :class "label" (say "One-time code"))
              (input :type "text" :id "code" :name "code" :inputmode "numeric" :autocomplete "one-time-code"
                     :pattern "[0-9 ]*" :required t :class "input mt-1.5"))))
     (when error (hsx (p :class "text-sm text-danger" error)))
     (button :type "submit" :class "btn btn-primary w-full justify-center" :n-bind-disabled "$fetching" (~icon :name :login) (say "Log in")))))

(defcomp ~login-page (&key next)
  (hsx
   (main :class "mx-auto w-full max-w-sm flex-1 px-4 py-24"
     (h1 :class "mb-6 flex items-center gap-3 text-2xl font-bold tracking-tight"
       (img :src (asset-url "icon.svg") :alt "" :width "32" :height "32" :class "h-8 w-8 rounded-md")
       "koya")
     (if (logging-in-on-p)
         (hsx (~login-fields :next next))
         (hsx (~short-secret))))))

(defun next-path (params)
  (let ((next (param params "next")))
    (and (local-path-p next) next)))

(public-path "/login")

(defun @get (params)
  (set-title (format nil "~a · koya" (say "Log in")))
  (if (session-owner-p)
      (redirect-to (or (next-path params) "/") 302)
      (hsx (~login-page :next (next-path params)))))

(defaction log-in :post (params)
  (let ((next (next-path params)))
    (flet ((refuse (status error)
             (set-response-status status)
             (hsx (~login-fields :error error :next next)))
           (go-on ()
             (send-to (or next "/"))))
      (if (session-owner-p)
          (go-on)
          (ecase (session-login (or (param params "secret") "") (param params "code"))
            ((t) (go-on))
            (:short-secret (set-response-status 403) (hsx (~short-secret)))
            (:too-many-codes (refuse 429 (say "Too many wrong codes. Wait for the next code, then try again.")))
            ((:wrong-secret :wrong-code) (refuse 401 (if (totp-enabled-p) (say "Wrong secret or one-time code") (say "Wrong secret")))))))))

(public-path (log-in))
