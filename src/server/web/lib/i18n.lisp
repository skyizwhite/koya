(defpackage #:koya-server/web/lib/i18n
  (:use #:cl)
  (:import-from #:cl-locale #:i18n-unformatted #:register-dictionary #:*locale* #:*dictionary-tables*)
  (:import-from #:cl-ppcre #:split)
  (:import-from #:koya-core/text #:text #:render)
  (:import-from #:koya-server/usecases/settings #:display-language)
  (:import-from #:koya-server/web/lib/dictionaries/ja #:+ja+)
  (:export #:+dictionary+
           #:say
           #:say-inline
           #:say-text
           #:language
           #:with-language
           #:language-middleware))
(in-package #:koya-server/web/lib/i18n)

(defparameter +dictionary+ "koya")

(register-dictionary +dictionary+ +ja+ :locale "ja")

(defun language () *locale*)

(defmacro with-language (language &body body)
  `(let ((*locale* ,language)) ,@body))

(defun translated (words)
  (or (i18n-unformatted words :dictionary (gethash (string-upcase +dictionary+) *dictionary-tables*))
      words))

(defun say-text (text)
  (render text #'translated))

(defun say (words &rest values)
  (say-text (apply #'text words values)))

(defparameter +first-mark+ #xE000)

(defun say-inline (words &rest values)
  (let ((marks (loop :for code :from +first-mark+ :for nil :in values :collect (string (code-char code)))))
    (loop :for part :in (split `(:register (:alternation ,@marks)) (apply #'say words marks) :with-registers-p t)
          :for at := (position part marks :test #'string=)
          :collect (if at (nth at values) part))))

(defun language-middleware ()
  (lambda (app)
    (lambda (env)
      (with-language (display-language) (funcall app env)))))
