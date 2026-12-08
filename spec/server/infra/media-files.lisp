(defpackage #:koya-spec/server/infra/media-files
  (:use #:cl #:rove)
  (:import-from #:koya-server/infra/media-files)
  (:import-from #:koya-server/usecases/ports/media
                #:media-file-path #:write-media-file #:copy-media-file)
  (:import-from #:koya-spec/server/main #:with-env)
  (:import-from #:koya-spec/server/domain/lib/image #:octets))
(in-package #:koya-spec/server/infra/media-files)

(defvar *root*
  (uiop:ensure-directory-pathname
   (format nil "~a/koya-media-files-spec-~a-~a/" (or (uiop:getenv "TMPDIR") "/tmp") (get-universal-time) (random 1000000))))

(defmacro with-media-dir (&body body)
  `(with-env (("KOYA_MEDIA_DIR" (namestring *root*)))
     (unwind-protect (progn ,@body)
       (uiop:delete-directory-tree *root* :validate t :if-does-not-exist :ignore))))

(defun files-of (space)
  (mapcar #'file-namestring (uiop:directory-files (merge-pathnames (format nil "~a/" space) *root*))))

(defun contents-of (path)
  (alexandria:read-file-into-byte-vector path))

(deftest a-media-file-appears-whole
  (with-media-dir
    (ok (eq t (write-media-file "website" "aaaaaaaaaaaa" "image/png" (octets "whole")))
        "a write says it wrote the file")
    (ok (equalp (contents-of (media-file-path "website" "aaaaaaaaaaaa" "image/png")) (octets "whole")))
    (ok (equal (files-of "website") '("aaaaaaaaaaaa.png")) "and leaves nothing else beside it")
    (testing "a file being written is not at its place until it is whole, and one that fails leaves nothing"
      (let ((midway :unseen))
        (ok (handler-case
                (handler-bind ((error (lambda (e)
                                        (declare (ignore e))
                                        (when (eq midway :unseen)
                                          (setf midway (probe-file (media-file-path "website" "bbbbbbbbbbbb" "image/png")))))))
                  (write-media-file "website" "bbbbbbbbbbbb" "image/png" (vector 1 2 3 300))
                  nil)
              (error () t)))
        (ok (null midway) "nothing is at its place while the bytes are written, as a crash would leave it"))
      (ng (probe-file (media-file-path "website" "bbbbbbbbbbbb" "image/png")))
      (ok (equal (files-of "website") '("aaaaaaaaaaaa.png"))))
    (testing "a file already there is never replaced"
      (ok (null (write-media-file "website" "aaaaaaaaaaaa" "image/png" (octets "other"))))
      (ok (equalp (contents-of (media-file-path "website" "aaaaaaaaaaaa" "image/png")) (octets "whole")))
      (ok (equal (files-of "website") '("aaaaaaaaaaaa.png"))))))

(deftest a-copied-media-file-appears-whole
  (with-media-dir
    (write-media-file "website" "aaaaaaaaaaaa" "image/png" (octets "whole"))
    (ok (eq t (copy-media-file "website" "aaaaaaaaaaaa" "image/png" "copy" "aaaaaaaaaaaa")))
    (ok (equalp (contents-of (media-file-path "copy" "aaaaaaaaaaaa" "image/png")) (octets "whole")))
    (ok (equal (files-of "copy") '("aaaaaaaaaaaa.png")) "with nothing beside it")
    (testing "a file already there is never replaced"
      (write-media-file "website" "bbbbbbbbbbbb" "image/png" (octets "other"))
      (ok (null (copy-media-file "website" "bbbbbbbbbbbb" "image/png" "copy" "aaaaaaaaaaaa")))
      (ok (equalp (contents-of (media-file-path "copy" "aaaaaaaaaaaa" "image/png")) (octets "whole")))
      (ok (equal (files-of "copy") '("aaaaaaaaaaaa.png"))))))
