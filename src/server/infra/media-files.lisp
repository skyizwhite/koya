(defpackage #:koya-server/infra/media-files
  (:use #:cl)
  (:import-from #:koya-server/infra/env
                #:media-dir)
  (:import-from #:koya-server/domain/image
                #:image-extension)
  (:import-from #:koya-server/usecases/ports/media
                #:media-file-path #:media-file-exists-p #:write-media-file #:copy-media-file #:delete-media-file
                #:delete-space-media-files))
(in-package #:koya-server/infra/media-files)

(defun media-root ()
  (uiop:ensure-directory-pathname (media-dir)))

(defmethod media-file-path (space id mime)
  (merge-pathnames (format nil "~a/~a.~a" space id (image-extension mime)) (media-root)))

(defmethod media-file-exists-p (space id mime)
  (and (probe-file (media-file-path space id mime)) t))

(defmethod write-media-file (space id mime bytes &key new)
  (let ((path (media-file-path space id mime)))
    (ensure-directories-exist path)
    (with-open-file (out path :direction :output :element-type '(unsigned-byte 8)
                              :if-exists (if new nil :supersede))
      (when out
        (write-sequence bytes out)
        t))))

(defmethod copy-media-file (space id mime to-space to-id)
  (let ((path (media-file-path to-space to-id mime)))
    (ensure-directories-exist path)
    (with-open-file (in (media-file-path space id mime) :element-type '(unsigned-byte 8))
      (with-open-file (out path :direction :output :element-type '(unsigned-byte 8) :if-exists nil)
        (when out
          (uiop:copy-stream-to-stream in out :element-type '(unsigned-byte 8))
          t)))))

(defmethod delete-media-file (space id mime)
  (let ((path (media-file-path space id mime)))
    (when (probe-file path) (delete-file path))))

(defmethod delete-space-media-files (space)
  (let ((directory (merge-pathnames (format nil "~a/" space) (media-root))))
    (when (uiop:directory-exists-p directory)
      (uiop:delete-directory-tree directory :validate t))))
