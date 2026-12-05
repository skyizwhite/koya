(defpackage #:koya-server/domain/html
  (:use #:cl)
  (:import-from #:koya-core/data #:array-p)
  (:import-from #:cl-ppcre #:split #:create-scanner #:do-scans)
  (:export #:html-text
           #:data-text
           #:map-media-urls))
(in-package #:koya-server/domain/html)

(defparameter +block-tags+
  '("p" "br" "div" "li" "ul" "ol" "h1" "h2" "h3" "h4" "h5" "h6" "blockquote" "pre" "hr" "img"
    "table" "tr" "td" "th" "iframe" "video"))

(defparameter +entities+
  '(("amp" . #\&) ("lt" . #\<) ("gt" . #\>) ("quot" . #\") ("apos" . #\') ("nbsp" . #\Space)))

(defun tag-name (html start end)
  (let* ((from (if (and (< start end) (char= (char html start) #\/)) (1+ start) start))
         (to (or (position-if-not #'alphanumericp html :start from :end end) end)))
    (string-downcase (subseq html from to))))

(defun text-char (code)
  (and code (< 0 code char-code-limit)
       (not (<= #xD800 code #xDFFF))
       (not (<= #xFDD0 code #xFDEF))
       (/= (logand code #xFFFE) #xFFFE)
       (code-char code)))

(defun entity-char (name)
  (cond ((and (> (length name) 2) (char-equal (char name 1) #\x) (char= (char name 0) #\#))
         (text-char (parse-integer name :start 2 :radix 16 :junk-allowed t)))
        ((and (> (length name) 1) (char= (char name 0) #\#))
         (text-char (parse-integer name :start 1 :junk-allowed t)))
        (t (cdr (assoc name +entities+ :test #'string=)))))

(defun collapse-spaces (string)
  (let ((words (split "\\s+" string)))
    (format nil "~{~a~^ ~}" (remove "" words :test #'string=))))

(defun html-text (html)
  (let ((n (length html)) (i 0))
    (collapse-spaces
     (with-output-to-string (out)
       (loop :while (< i n)
             :do (let ((c (char html i)))
                   (cond ((char= c #\<)
                          (let ((close (position #\> html :start i)))
                            (cond ((null close) (write-string html out :start i) (setf i n))
                                  (t (when (member (tag-name html (1+ i) close) +block-tags+ :test #'string=)
                                       (write-char #\Space out))
                                     (setf i (1+ close))))))
                         ((char= c #\&)
                          (let* ((semi (position #\; html :start i :end (min n (+ i 12))))
                                 (decoded (and semi (entity-char (subseq html (1+ i) semi)))))
                            (cond (decoded (write-char decoded out) (setf i (1+ semi)))
                                  (t (write-char c out) (incf i)))))
                         (t (write-char c out) (incf i)))))))))

(defun data-text (data)
  (loop :for (name value) :on data :by #'cddr
        :append (cond ((stringp value) (list name (html-text value)))
                      ((consp value) (list name (data-text value)))
                      ((and (array-p value) (some #'consp value))
                       (list name (map 'vector (lambda (row) (if (consp row) (data-text row) row)) value))))))

(defparameter +attribute+
  (create-scanner "([^\\s\"'>/=]+)(?:\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+)))?"))

(defun url-attribute-p (name)
  (member name '("src" "href") :test #'string-equal))

(defun prefixed-p (prefix value)
  (and (>= (length value) (length prefix)) (string= prefix value :end2 (length prefix))))

(defun map-attribute-urls (attributes prefix function)
  (with-output-to-string (out)
    (let ((kept 0))
      (do-scans (start end starts ends +attribute+ attributes)
        (declare (ignore start end))
        (let ((group (position-if #'identity starts :start 1)))
          (when (and group (url-attribute-p (subseq attributes (aref starts 0) (aref ends 0))))
            (let ((value (subseq attributes (aref starts group) (aref ends group))))
              (when (prefixed-p prefix value)
                (write-string attributes out :start kept :end (aref starts group))
                (write-string (funcall function value) out)
                (setf kept (aref ends group)))))))
      (write-string attributes out :start kept))))

(defun ascii-letter-p (char)
  (or (char<= #\a char #\z) (char<= #\A char #\Z)))

(defun tag-end (html start scanned)
  (let ((quoted nil))
    (loop :for i :from start :below (length html)
          :for char := (char html i)
          :do (cond (quoted (when (char= char quoted) (setf quoted nil)))
                    ((= (sbit scanned i) 1) (return nil))
                    (t (setf (sbit scanned i) 1)
                       (cond ((member char '(#\" #\')) (setf quoted char))
                             ((char= char #\>) (return i))))))))

(defun name-end (html start end)
  (or (position-if (lambda (char) (member char '(#\Space #\Tab #\Newline #\Return #\Page #\/ #\" #\')))
                   html :start start :end end)
      end))

(defun map-media-urls (html prefix function)
  (with-output-to-string (out)
    (let ((kept 0) (from 0) (scanned (make-array (length html) :element-type 'bit :initial-element 0)))
      (loop :for bracket := (position #\< html :start from)
            :while bracket
            :do (let ((end (and (< (1+ bracket) (length html))
                                (ascii-letter-p (char html (1+ bracket)))
                                (tag-end html (1+ bracket) scanned))))
                  (cond (end
                         (let ((attributes (name-end html (1+ bracket) end)))
                           (write-string html out :start kept :end attributes)
                           (write-string (map-attribute-urls (subseq html attributes end) prefix function) out)
                           (setf kept end from (1+ end))))
                        (t (setf from (1+ bracket))))))
      (write-string html out :start kept))))
