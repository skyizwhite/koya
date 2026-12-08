(defpackage #:koya-server/domain/media
  (:use #:cl)
  (:import-from #:koya-core/data #:blank-p)
  (:import-from #:koya-core/time #:now-iso)
  (:import-from #:cl-ppcre #:scan #:create-scanner)
  (:import-from #:koya-server/domain/lib/image
                #:image-extension)
  (:export #:media #:make-media
           #:media-id #:media-space #:media-filename #:media-mime #:media-size
           #:media-width #:media-height #:media-alt #:media-created-at
           #:media-path
           #:media-path-prefix
           #:safe-filename
           #:+media-id-pattern+
           #:media-id-p
           #:+max-upload-bytes+))
(in-package #:koya-server/domain/media)

(defstruct media
  id space filename mime size width height (alt "") (created-at (now-iso)))

(defparameter +max-upload-bytes+ (* 20 1024 1024))

(defparameter +media-id-pattern+ "[0-9a-z]{12}|[0-9A-Z]{26}")

(defparameter +media-id-scanner+ (create-scanner (format nil "^(?:~a)\\z" +media-id-pattern+)))

(defun media-id-p (id)
  (and (stringp id) (scan +media-id-scanner+ id) t))

(defun media-path-prefix (space)
  (format nil "/media/~a/" space))

(defun media-path (media)
  (format nil "~a~a.~a" (media-path-prefix (media-space media)) (media-id media) (image-extension (media-mime media))))

(defun safe-filename (name)
  (let* ((name (or name ""))
         (base (subseq name (1+ (or (position-if (lambda (c) (member c '(#\/ #\\))) name :from-end t) -1))))
         (base (string-trim " " base)))
    (if (blank-p base) "upload" base)))
