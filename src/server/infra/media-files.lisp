(defpackage #:koya-server/infra/media-files
  (:use #:cl)
  (:import-from #:koya-server/infra/env
                #:media-dir)
  (:import-from #:koya-server/domain/image
                #:image-extension)
  (:import-from #:ironclad
                #:random-data #:byte-array-to-hex-string)
  (:import-from #:alexandria
                #:read-file-into-byte-vector)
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

(defun fail-call (call path errno)
  (error "could not ~a ~a: ~a" call path (sb-int:strerror errno)))

(defun fsync (fd path)
  (unless (zerop (sb-alien:alien-funcall (sb-alien:extern-alien "fsync" (function sb-alien:int sb-alien:int)) fd))
    (fail-call "sync" path (sb-alien:get-errno))))

(defun sync-directory (directory)
  (let ((path (uiop:native-namestring directory)))
    (multiple-value-bind (fd errno) (sb-unix:unix-open path sb-unix:o_rdonly 0)
      (unless fd (fail-call "open" path errno))
      (unwind-protect (fsync fd path)
        (sb-unix:unix-close fd)))))

(defun place (from to)
  (let ((from (uiop:native-namestring from))
        (to (uiop:native-namestring to)))
    (or (zerop (sb-alien:alien-funcall
                (sb-alien:extern-alien "link" (function sb-alien:int sb-alien:c-string sb-alien:c-string))
                from to))
        (let ((errno (sb-alien:get-errno)))
          (if (= errno sb-unix:eexist) nil (fail-call "link" to errno))))))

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
             (fsync (sb-sys:fd-stream-fd out) (uiop:native-namestring temporary)))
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
