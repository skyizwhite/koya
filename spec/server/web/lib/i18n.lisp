(defpackage #:koya-spec/server/web/lib/i18n
  (:use #:cl #:rove)
  (:import-from #:cl-locale #:register-dictionary #:*dictionary-tables*)
  (:import-from #:cl-ppcre #:all-matches-as-strings)
  (:import-from #:hsx #:hsx #:render-to-string)
  (:import-from #:koya-core/text #:text)
  (:import-from #:koya-server/usecases/settings #:+languages+)
  (:import-from #:koya-server/web/lib/i18n #:say #:say-inline #:say-text #:language #:with-language #:+dictionary+))
(in-package #:koya-spec/server/web/lib/i18n)

(defun entries (language)
  (let ((table (gethash language (gethash (string-upcase +dictionary+) *dictionary-tables*))))
    (and table (loop :for words :being :the :hash-keys :of table :using (hash-value translation)
                     :collect (cons words translation)))))

(setup
  (register-dictionary +dictionary+
                       '(("Spec: ~a of ~a" . "~2@*~a~1@*~a/~0@*~a") ("Spec: gone" . "なし") ("Spec: ~a row~:p" . "~a行"))
                       :locale "spec"))

(teardown (remhash "spec" (gethash (string-upcase +dictionary+) *dictionary-tables*)))

(deftest translating
  (ok (equal (say "Spec: ~a row~:p" 1) "Spec: 1 row") "English is what the source says")
  (with-language "spec"
    (ok (equal (language) "spec"))
    (ok (equal (say "Spec: ~a row~:p" 2) "2行"))
    (ok (equal (say "Spec: ~a file~:p" 2) "Spec: 2 files") "a text without a translation stays in English")
    (ok (equal (say-text (text "~a: ~a" "Spec: gone" (text "Spec: gone"))) "Spec: gone: なし")
        "a text among the values is translated, and a value that reads like one is not")
    (ok (equal (say-text "Spec: gone ~a") "Spec: gone ~a") "nor is a string that is no text")))

(deftest translating-around-elements
  (flet ((drawn () (render-to-string (hsx (p (say-inline "Spec: ~a of ~a" (hsx (strong "a<b")) "~a"))))))
    (ok (equal (drawn) "<p>Spec: <strong>a&lt;b</strong> of ~a</p>")))
  (register-dictionary +dictionary+ '(("Spec: ~a of ~a" . "~1@*~aの~0@*~a")) :locale "spec")
  (with-language "spec"
    (ok (equal (render-to-string (hsx (p (say-inline "Spec: ~a of ~a" (hsx (strong "one")) "two"))))
               "<p>twoの<strong>one</strong></p>")
        "a translation puts them in its own order")))

(defun strings-in (form)
  (let ((found '()))
    (labels ((walk (form)
               (cond ((stringp form) (push form found))
                     ((consp form) (loop :for rest := form :then (cdr rest)
                                         :while (consp rest) :do (walk (car rest))
                                         :finally (walk rest))))))
      (walk form))
    found))

(defun source-strings (path)
  (let ((*package* (find-package :cl-user)))
    (with-open-file (in path)
      (loop :for form := (read in nil in)
            :until (eq form in)
            :when (and (consp form) (eq (first form) 'in-package)) :do (setf *package* (find-package (second form)))
            :append (strings-in form)))))

(defun shown-strings ()
  (let ((found (make-hash-table :test 'equal)))
    (dolist (path (append (directory (merge-pathnames "src/server/**/*.lisp" (asdf:system-source-directory :koya-server)))
                          (list (asdf:system-relative-pathname :koya-core "src/core/validate.lisp")))
                  found)
      (unless (search "/web/lib/dictionaries/" (namestring path))
        (dolist (string (source-strings path)) (setf (gethash string found) t))))))

(defun values-shown (words)
  (sort (append (mapcar (lambda (directive) (string-downcase (subseq directive (1- (length directive)))))
                        (all-matches-as-strings "~[0-9,]*[asdASD]" words))
                (all-matches-as-strings "\\{[a-z]+\\}" words))
        #'string<))

(deftest (dictionaries :marks (:slow))
  (let ((shown (shown-strings)))
    (loop :for (language) :in (remove "en" +languages+ :key #'car :test #'equal)
          :for entries := (entries language)
          :do (ok entries (format nil "~a has a dictionary" language))
              (ok (null (remove-if (lambda (entry) (gethash (car entry) shown)) entries))
                  (format nil "~a translates only what the source still says" language))
              (ok (null (remove-if (lambda (entry) (equal (values-shown (car entry)) (values-shown (cdr entry)))) entries))
                  (format nil "~a shows the same values as the English" language))
              (ok (loop :for (nil . translation) :in entries :always (macroexpand-1 `(formatter ,translation)))
                  (format nil "~a is written as format takes it" language)))))
