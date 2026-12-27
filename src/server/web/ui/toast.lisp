(defpackage #:koya-server/web/ui/toast
  (:use #:cl #:hsx)
  (:import-from #:ningle #:context)
  (:import-from #:koya-core/json
                #:json-array)
  (:import-from #:koya-server/domain/errors
                #:koya-error-text)
  (:import-from #:koya-server/web/lib/i18n #:say #:say-inline #:say-text)
  (:import-from #:koya-server/web/lib/http
                #:error-status #:set-response-status)
  (:import-from #:koya-server/web/lib/toast
                #:~toast #:~toast-message)
  (:export #:set-toast
           #:take-toast
           #:~toast
           #:~toast-message
           #:action-refusal
           #:form-missing
           #:action-refused
           #:changed-elsewhere))
(in-package #:koya-server/web/ui/toast)

(defun set-toast (message &optional (kind :ok))
  (let ((session (context :session)))
    (when session (setf (gethash "toast" session) (json-array message (string-downcase kind))))))

(defun take-toast ()
  (let* ((session (context :session))
         (toast (and session (gethash "toast" session))))
    (when (and toast (= (length toast) 2))
      (remhash "toast" session)
      (values (aref toast 0) (if (equal (aref toast 1) "error") :error :ok)))))

(defun action-refusal (message &optional (status 400))
  (set-response-status status)
  (hsx (~toast :message message :kind :error)))

(defun form-missing ()
  (action-refusal (say "The form did not arrive whole, so nothing was changed.")))

(defun action-refused (condition)
  (action-refusal (say-text (koya-error-text condition)) (error-status condition)))

(defun changed-elsewhere (words url)
  (set-response-status 409)
  (hsx (~toast :kind :error :clickable t
               :message (hsx (<> (say-inline words
                                             (hsx (a :href url :class "font-semibold underline" (say "Open it again")))))))))
