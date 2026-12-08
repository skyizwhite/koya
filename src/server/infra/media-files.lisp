(defpackage #:koya-server/infra/media-files
  (:use #:cl)
  (:import-from #:koya-server/infra/env
                #:media-dir)
  (:import-from #:koya-server/domain/lib/image
                #:image-extension)
  (:import-from #:ironclad
                #:random-data #:byte-array-to-hex-string)
  (:import-from #:alexandria
                #:read-file-into-byte-vector)
  (:import-from #:sb-posix)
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

(defun sync-directory (directory)
  (let ((fd (sb-posix:open (uiop:native-namestring directory) sb-posix:o-rdonly)))
    (unwind-protect (sb-posix:fsync fd)
      (sb-posix:close fd))))

(defun place (from to)
  (handler-case (progn (sb-posix:link (uiop:native-namestring from) (uiop:native-namestring to)) t)
    (sb-posix:syscall-error (e)
      (if (= (sb-posix:syscall-errno e) sb-posix:eexist) nil (error e)))))

(defmethod write-media-file (space id mime bytes)
  (let* ((path (media-file-path space id mime))
         (temporary (uiop:parse-native-namestring
                     (format nil "~a.~a.tmp" (uiop:native-namestring path) (byte-array-to-hex-string (random-data 8))))))
    (ensure-directories-exist path)
    (unwind-protect
         (progn
           (with-open-file (out temporary :direction :output :element-type '(unsigned-byte 8) :if-exists :error)
             (write-sequence bytes out)
             (finish-output out)
             (sb-posix:fsync out))
           (when (place temporary path)
             (sync-directory (uiop:pathname-directory-pathname path))
             t))
      (when (probe-file temporary) (delete-file temporary)))))

(defmethod copy-media-file (space id mime to-space to-id)
  (write-media-file to-space to-id mime
                    (read-file-into-byte-vector (media-file-path space id mime))))

(defmethod delete-media-file (space id mime)
  (let ((path (media-file-path space id mime)))
    (when (probe-file path) (delete-file path))))

(defmethod delete-space-media-files (space)
  (let ((directory (merge-pathnames (format nil "~a/" space) (media-root))))
    (when (uiop:directory-exists-p directory)
      (uiop:delete-directory-tree directory :validate t))))
