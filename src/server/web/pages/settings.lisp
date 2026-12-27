(defpackage #:koya-server/web/pages/settings
  (:use #:cl #:hsx)
  (:import-from #:ningle #:context)
  (:import-from #:koya-server/usecases/settings
                #:totp-enabled-p #:totp-code-valid-p #:enable-totp
                #:display-timezone-name #:display-timezone #:set-display-timezone
                #:+languages+ #:display-language #:set-display-language)
  (:import-from #:koya-server/usecases/releases #:release-status)
  (:import-from #:koya-server/version #:+version+ #:+repository+)
  (:import-from #:koya-server/usecases/auth #:end-other-sessions #:turn-off-two-factor)
  (:import-from #:koya-server/web/lib/auth #:session-id)
  (:import-from #:koya-server/usecases/lib/totp #:generate-totp-secret #:otpauth-uri)
  (:import-from #:koya-server/usecases/lib/timezone #:timezone-names #:format-local)
  (:import-from #:koya-core/time #:now-iso)
  (:import-from #:koya-server/web/lib/http #:param #:set-response-status #:send-to)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/toast #:~toast #:set-toast)
  (:import-from #:koya-server/web/lib/i18n #:say #:say-inline #:with-language)
  (:import-from #:ningle-actions #:defaction)
  (:export #:@get
           #:set-language #:set-timezone #:begin-two-factor #:cancel-two-factor
           #:confirm-two-factor #:remove-two-factor #:log-out-other-sessions
           #:check-release))
(in-package #:koya-server/web/pages/settings)

(defun pending-secret () (gethash "totp_pending" (context :session)))
(defun (setf pending-secret) (value)
  (if value
      (setf (gethash "totp_pending" (context :session)) value)
      (remhash "totp_pending" (context :session))))

(defcomp ~code-input (&key label)
  (hsx (div
         (label :for "code" :class "label" label)
         (input :type "text" :id "code" :name "code" :inputmode "numeric" :autocomplete "one-time-code"
                :pattern "[0-9 ]*" :required t :autofocus t :class "input mt-1.5 max-w-xs"))))

(defcomp ~card-error (&key id message)
  (hsx (p :id id :class "mb-4 text-sm text-danger" :hidden (null message) message)))

(defcomp ~disable-form (&key error)
  (hsx (form :id "two-factor-disable" :class "space-y-3"
             :method "post" :action (remove-two-factor) :n-scope t :n-on-submit.prevent "$submit(e)"
         (~card-error :message error)
         (~code-input :label (say "Enter a current code to turn it off"))
         (button :type "submit" :class "btn btn-danger" :n-bind-disabled "$fetching" (~icon :name :close) (say "Disable two-factor login")))))

(defcomp ~enable-form (&key error)
  (hsx (form :id "two-factor-enable" :class "space-y-3"
             :method "post" :action (confirm-two-factor) :n-scope t :n-on-submit.prevent "$submit(e)"
         (~card-error :message error)
         (~code-input :label (say "Code shown by the app"))
         (div :class "flex gap-2"
           (button :type "submit" :class "btn btn-primary" :n-bind-disabled "$fetching" (~icon :name :check) (say "Enable two-factor login"))
           (button :type "button" :class "btn" :data-action (cancel-two-factor)
                                               :n-on-click "$post(action)" :n-bind-disabled "$fetching"
             (~icon :name :close) (say "Cancel"))))))

(defcomp ~two-factor (&key pending)
  (hsx
   (section :id "two-factor" :class "rounded-md border border-line bg-panel p-6"
     (h2 :class "mb-1 text-lg font-bold" (say "Two-factor login"))
     (p :class "mb-4 text-sm text-muted"
       (say "Ask for a one-time code from an authenticator app in addition to the owner secret when logging in."))
     (cond
       ((totp-enabled-p)
        (hsx (<>
               (p :class "mb-4 text-sm" (span :class "badge bg-ok/10 text-ok" (say "Enabled")))
               (~disable-form))))
       (pending
        (hsx (<>
               (p :class "mb-4 text-sm" (say "Scan the QR code with your authenticator app, or enter the secret by hand, then type the code it shows to finish."))
               (div :class "mb-4 flex flex-wrap items-start gap-6"
                 (div :class "rounded-md border border-line bg-white p-2" :data-text (otpauth-uri pending)
                      :n-on-init "koya.qr($el, { text })")
                 (dl :class "space-y-2 text-sm"
                   (dt :class "text-muted" (say "Secret"))
                   (dd (code :class "select-all break-all" pending))
                   (dt :class "text-muted" (say "otpauth URI"))
                   (dd (code :class "select-all break-all text-xs" (otpauth-uri pending)))))
               (~enable-form))))
       (t
        (hsx (<>
               (p :class "mb-4 text-sm" (span :class "badge bg-line text-muted" (say "Disabled")))
               (form :method "post" :action (begin-two-factor) :n-scope t :n-on-submit.prevent "$submit(e)"
                 (button :type "submit" :class "btn btn-primary" :n-bind-disabled "$fetching" (~icon :name :shield) (say "Set up two-factor login"))))))))))

(defcomp ~language ()
  (hsx
   (section :id "language" :class "rounded-md border border-line bg-panel p-6"
     (h2 :class "mb-1 text-lg font-bold" (say "Language"))
     (p :class "mb-4 text-sm text-muted"
       (say "The language of the admin UI, the login page included. What you and your sites write is shown as it is, and the APIs answer in English."))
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

(defcomp ~sessions ()
  (hsx
   (section :id "sessions" :class "rounded-md border border-line bg-panel p-6"
     (h2 :class "mb-1 text-lg font-bold" (say "Sessions"))
     (p :class "mb-4 text-sm text-muted"
       (say "End every session but this one, such as a browser you are no longer at. Turning two-factor login on or off does the same, and a new owner secret ends them all."))
     (form :method "post" :action (log-out-other-sessions) :n-scope t :n-on-submit.prevent "$submit(e)"
       (button :type "submit" :class "btn btn-danger" :n-bind-disabled "$fetching" (~icon :name :logout) (say "Log out other sessions"))))))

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
     (h2 :class "mb-4 text-lg font-bold" (say "Info"))
     (div :class "space-y-3 text-sm"
       (p :class "text-xl font-bold" (format nil "koya ~a" +version+))
       (~checking-release :on-init "$get(action)")
       (p :class "flex flex-wrap items-center gap-x-3 gap-y-1 text-muted"
         (~text-link :href +repository+ (say "Source code"))
         (span (say-inline "Licensed under the ~a or later"
                          (hsx (a :href "https://www.gnu.org/licenses/agpl-3.0.html" :target "_blank" :rel "noopener"
                                  :class "text-accent hover:underline" "GNU AGPL v3.0")))))))))

(defcomp ~settings-page (&key pending)
  (hsx (~layout
         (h1 :class "mb-6 text-2xl font-bold" (say "Settings"))
         (div :class "space-y-6"
           (~info)
           (~language)
           (~time-zone)
           (~two-factor :pending pending)
           (~sessions)))))

(defun save-timezone (params)
  (let ((name (string-trim " " (or (param params "timezone") ""))))
    (if (set-display-timezone name)
        (values (say "Times are now shown in ~a." name) nil)
        (values nil (say "~s is not a time zone this server knows. Use an IANA name such as Asia/Tokyo, or UTC." name)))))

(defun enable-two-factor (params)
  (let ((pending (pending-secret)))
    (cond ((null pending) (values nil nil))
          ((totp-code-valid-p (param params "code") :secret pending)
           (enable-totp pending :keep-session (session-id))
           (setf (pending-secret) nil)
           (values (say "Two-factor login is on. Keep the secret somewhere safe.") nil))
          (t (values nil (say "That code did not match. Check the app and try again."))))))

(defun disable-two-factor (params)
  (multiple-value-bind (outcome spaces) (turn-off-two-factor (param params "code") :keep-session (session-id))
    (ecase outcome
      ((t) (values (say "Two-factor login is off.") nil))
      (:off (values nil nil))
      (:inquiries (values nil (say "An inquiry model needs two-factor login. Deploy a schema without one to ~{~a~^, ~} first."
                                      spaces)
                          409))
      (:too-many-codes (values nil (say "Too many wrong codes. Wait for the next code, then try again.") 429))
      (:wrong-code (values nil (say "That code did not match; two-factor login is still on."))))))

(defun answer (card message)
  (if message
      (hsx (<> card (~toast :message message)))
      card))

(defun refuse (part &optional status)
  (set-response-status (or status 422))
  part)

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

(defaction begin-two-factor :post (params)
  (declare (ignore params))
  (setf (pending-secret) (generate-totp-secret))
  (hsx (~two-factor :pending (pending-secret))))

(defaction cancel-two-factor :post (params)
  (declare (ignore params))
  (setf (pending-secret) nil)
  (hsx (~two-factor)))

(defaction confirm-two-factor :post (params)
  (multiple-value-bind (message error) (enable-two-factor params)
    (if error
        (refuse (hsx (~enable-form :error error)))
        (answer (hsx (~two-factor :pending (pending-secret))) message))))

(defaction log-out-other-sessions :post (params)
  (declare (ignore params))
  (end-other-sessions (session-id))
  (hsx (<> (~sessions) (~toast :message (say "Every other session has ended.")))))

(defaction check-release :get (params)
  (declare (ignore params))
  (hsx (~release)))

(defaction remove-two-factor :post (params)
  (multiple-value-bind (message error status) (disable-two-factor params)
    (if error
        (refuse (hsx (~disable-form :error error)) status)
        (answer (hsx (~two-factor)) message))))

(defun @get (params)
  (declare (ignore params))
  (set-title (format nil "~a · koya" (say "Settings")))
  (hsx (~settings-page :pending (pending-secret))))
