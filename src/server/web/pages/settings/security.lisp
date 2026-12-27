(defpackage #:koya-server/web/pages/settings/security
  (:use #:cl #:hsx)
  (:import-from #:ningle #:context)
  (:import-from #:koya-server/usecases/settings #:totp-enabled-p #:totp-code-valid-p #:enable-totp)
  (:import-from #:koya-server/usecases/auth #:end-other-sessions #:turn-off-two-factor)
  (:import-from #:koya-server/usecases/lib/totp #:generate-totp-secret #:otpauth-uri)
  (:import-from #:koya-server/web/lib/auth #:session-id)
  (:import-from #:koya-server/web/lib/http #:param)
  (:import-from #:koya-server/web/ui/settings #:settings-page #:~card-error #:answer #:refuse)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/toast #:~toast)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:import-from #:ningle-actions #:defaction)
  (:export #:@get
           #:begin-two-factor #:cancel-two-factor #:confirm-two-factor #:remove-two-factor
           #:log-out-other-sessions))
(in-package #:koya-server/web/pages/settings/security)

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

(defcomp ~sessions ()
  (hsx
   (section :id "sessions" :class "rounded-md border border-line bg-panel p-6"
     (h2 :class "mb-1 text-lg font-bold" (say "Sessions"))
     (p :class "mb-4 text-sm text-muted"
       (say "End every session but this one, such as a browser you are no longer at. Turning two-factor login on or off does the same, and a new owner secret ends them all."))
     (form :method "post" :action (log-out-other-sessions) :n-scope t :n-on-submit.prevent "$submit(e)"
       (button :type "submit" :class "btn btn-danger" :n-bind-disabled "$fetching" (~icon :name :logout) (say "Log out other sessions"))))))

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

(defaction remove-two-factor :post (params)
  (multiple-value-bind (message error status) (disable-two-factor params)
    (if error
        (refuse (hsx (~disable-form :error error)) status)
        (answer (hsx (~two-factor)) message))))

(defaction log-out-other-sessions :post (params)
  (declare (ignore params))
  (end-other-sessions (session-id))
  (hsx (<> (~sessions) (~toast :message (say "Every other session has ended.")))))

(defun @get (params)
  (declare (ignore params))
  (settings-page :security (say "Security") (hsx (~two-factor :pending (pending-secret))) (hsx (~sessions))))
