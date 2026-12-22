(defpackage #:koya-server/usecases/ports/archives
  (:use #:cl)
  (:export #:write-archive
           #:create-upload
           #:upload-size
           #:append-to-upload
           #:delete-upload
           #:call-with-upload
           #:archive-document
           #:map-archive-contents
           #:map-archive-inquiries
           #:archive-entry-size
           #:archive-entry-bytes
           #:purge-stale-archives))
(in-package #:koya-server/usecases/ports/archives)

(defgeneric write-archive (document contents inquiries media))

(defgeneric create-upload ())

(defgeneric upload-size (id))

(defgeneric append-to-upload (id octets))

(defgeneric delete-upload (id))

(defgeneric call-with-upload (id function))

(defgeneric archive-document (archive))

(defgeneric map-archive-contents (archive function))

(defgeneric map-archive-inquiries (archive function))

(defgeneric archive-entry-size (archive name))

(defgeneric archive-entry-bytes (archive name limit))

(defgeneric purge-stale-archives ())
