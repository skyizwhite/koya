(defpackage #:koya-server/web/ui/toast
  (:use #:cl #:hsx)
  (:import-from #:ningle #:context)
  (:import-from #:koya-core/json
                #:json-array)
  (:import-from #:koya-server/domain/errors
                #:koya-error-message)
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
  (action-refusal "The form did not arrive whole, so nothing was changed."))

(defun action-refused (condition)
  (action-refusal (koya-error-message condition) (error-status condition)))

(defun changed-elsewhere (what url)
  (set-response-status 409)
  (hsx (~toast :kind :error :clickable t
               :message (hsx (<> (format nil "This ~a was changed elsewhere after you opened it. " what)
                                 (a :href url :class "font-semibold underline" "Open it again")
                                 " to see the change; what you typed stays here until you do.")))))
