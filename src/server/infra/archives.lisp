(defpackage #:koya-server/infra/archives
  (:use #:cl)
  (:import-from #:koya-server/infra/env
                #:archive-dir)
  (:import-from #:koya-core/text #:text)
  (:import-from #:koya-server/domain/errors
                #:fail #:invalid-input)
  (:import-from #:koya-server/domain/media
                #:media #:media-space #:media-id #:media-mime)
  (:import-from #:koya-server/usecases/ports/media
                #:media-file-path)
  (:import-from #:koya-server/usecases/ports/archives
                #:write-archive #:create-upload #:upload-size #:append-to-upload #:delete-upload
                #:call-with-upload #:archive-document #:map-archive-contents #:map-archive-inquiries #:archive-entry-size
                #:archive-entry-bytes #:purge-stale-archives)
  (:import-from #:koya-core/json
                #:jobject #:jget
                #:with-parser #:parse-next #:parse-next-element
                #:with-writer #:write-key #:write-value #:begin-object #:end-object #:begin-array #:end-array)
  (:import-from #:koya-core/data #:array-p)
  (:import-from #:koya-core/case
                #:jvalue->data #:data->jvalue #:data->jobject)
  (:import-from #:koya-core/schema-json
                #:schema->jobject #:jobject->schema #:forget-slug-options)
  (:import-from #:access
                #:access)
  (:import-from #:alexandria
                #:remove-from-plist)
  (:import-from #:koya-core/ulid
                #:make-ulid)
  (:import-from #:cl-ppcre
                #:scan)
  (:import-from #:org.shirakumo.zippy
                #:zip-file #:zip-entry #:compress-zip #:open-zip-file #:entries #:file-name
                #:size #:uncompressed-size #:decode-entry))
(in-package #:koya-server/infra/archives)

(defparameter +stale-seconds+ (* 24 3600))

(defun archive-file (name)
  (ensure-directories-exist (merge-pathnames name (archive-dir))))

(defparameter +archive-version+ 4)

(defparameter +streamed+ '("contents" "inquiries"))

(defstruct (archive (:constructor make-archive (entries)))
  entries document-file)

(defun version->jvalue (data)
  (if (eq data :null) 'null (data->jobject data)))

(defun jvalue-without (data keys)
  (data->jvalue (apply #'remove-from-plist data keys)))

(defun content->jvalue (content)
  (let ((out (jvalue-without content '(:published :draft :revisions))))
    (setf (gethash "published" out) (version->jvalue (access content :published :test #'eq))
          (gethash "draft" out) (version->jvalue (access content :draft :test #'eq))
          (gethash "revisions" out)
          (map 'vector (lambda (revision)
                         (let ((r (jvalue-without revision '(:data))))
                           (setf (gethash "data" r) (data->jobject (access revision :data :test #'eq)))
                           r))
               (access content :revisions :test #'eq)))
    out))

(defun inquiry->jvalue (inquiry)
  (let ((out (jvalue-without inquiry '(:data))))
    (setf (gethash "data" out) (data->jobject (access inquiry :data :test #'eq)))
    out))

(defun write-document (path document contents inquiries)
  (with-open-file (out path :direction :output :external-format :utf-8 :if-exists :supersede)
    (with-writer (writer :stream out)
      (begin-object writer)
      (write-key writer "koyaExport")
      (write-value writer +archive-version+)
      (maphash (lambda (key value) (write-key writer key) (write-value writer value))
               (jvalue-without document '(:schema)))
      (write-key writer "schema")
      (write-value writer (schema->jobject (access document :schema :test #'eq)))
      (write-key writer "contents")
      (begin-array writer)
      (funcall contents (lambda (content) (write-value writer (content->jvalue content))))
      (end-array writer)
      (write-key writer "inquiries")
      (begin-array writer)
      (funcall inquiries (lambda (inquiry) (write-value writer (inquiry->jvalue inquiry))))
      (end-array writer)
      (end-object writer))))

(defun without-slug-options (schema)
  (let ((models (and (hash-table-p schema) (jget schema "models"))))
    (when (array-p models)
      (map nil #'forget-slug-options models)))
  schema)

(defun with-history (schema)
  (let ((models (and (hash-table-p schema) (jget schema "models"))))
    (when (array-p models)
      (loop :for model :across models
            :when (hash-table-p model)
              :do (setf (gethash "history" model) t))))
  schema)

(defun false-as-null (object keys)
  (when (hash-table-p object)
    (dolist (key keys)
      (multiple-value-bind (value found) (gethash key object)
        (when (and found (null value))
          (setf (gethash key object) 'null))))))

(defun versions-as-written (contents)
  (when (array-p contents)
    (loop :for content :across contents
          :do (false-as-null content '("published" "draft" "revisions"))
              (let ((revisions (and (hash-table-p content) (gethash "revisions" content))))
                (when (array-p revisions)
                  (loop :for revision :across revisions :do (false-as-null revision '("data"))))))))

(defun document-head (document)
  (unless (member (jget document "koyaExport") (list 1 2 3 +archive-version+))
    (fail 'invalid-input (text "Unsupported archive version ~s (expected ~a)"
                               (jget document "koyaExport") +archive-version+)))
  (when (eql (jget document "koyaExport") 1)
    (with-history (jget document "schema")))
  (let ((schema (jobject->schema (without-slug-options (jget document "schema")))))
    (remhash "schema" document)
    (false-as-null document '("contents" "inquiries" "media" "deliveryKeys" "managementKeys" "inquiryKeys"))
    (list* :schema schema (jvalue->data document))))

(defun skip-value (parser event)
  (when (member event '(:begin-array :begin-object))
    (loop :with depth := 1
          :until (zerop depth)
          :do (case (parse-next parser)
                ((:begin-array :begin-object) (incf depth))
                ((:end-array :end-object) (decf depth))))))

(defun read-head (path)
  (handler-case
      (with-parser (parser path)
        (let ((event (parse-next parser)))
          (if (eq event :begin-object)
              (let ((head (jobject)))
                (loop (multiple-value-bind (event key) (parse-next parser)
                        (when (eq event :end-object) (return))
                        (if (member key +streamed+ :test #'equal)
                            (multiple-value-bind (event value) (parse-next parser)
                              (case event
                                (:begin-array (skip-value parser event) (remhash key head))
                                (:value (setf (gethash key head) value))
                                (t (skip-value parser event) (setf (gethash key head) (jobject)))))
                            (setf (gethash key head) (parse-next-element parser :max-depth t)))))
                (parse-next parser)
                head)
              (progn (skip-value parser event) (parse-next parser) nil))))
    (error () (fail 'invalid-input (text "space.json is not valid JSON")))))

(defun document-file (archive)
  (or (archive-document-file archive)
      (let ((entry (or (gethash "space.json" (archive-entries archive))
                       (fail 'invalid-input (text "The archive has no space.json")))))
        (setf (archive-document-file archive) (archive-file (format nil "import-~a.json" (make-ulid))))
        (extract-entry entry "space.json" (archive-document-file archive))
        (archive-document-file archive))))

(defmethod archive-document (archive)
  (let ((head (read-head (document-file archive))))
    (unless head (fail 'invalid-input (text "space.json must be an object")))
    (document-head head)))

(defun content-data (object)
  (versions-as-written (vector object))
  (jvalue->data object))

(defun inquiry-data (object)
  (false-as-null object '("data"))
  (jvalue->data object))

(defun map-archive-array (archive name convert function)
  (with-parser (parser (document-file archive))
    (parse-next parser)
    (loop (multiple-value-bind (event key) (parse-next parser)
            (when (eq event :end-object) (return))
            (let ((event (parse-next parser)))
              (if (and (equal key name) (eq event :begin-array))
                  (loop :for item := (handler-case (parse-next-element parser :max-depth t :eof-error-p nil
                                                                              :eof-value parser)
                                       (error () (fail 'invalid-input (text "space.json is not valid JSON"))))
                        :until (eq item parser)
                        :do (funcall function (funcall convert item)))
                  (skip-value parser event)))))))

(defmethod map-archive-contents (archive function)
  (map-archive-array archive "contents" #'content-data function))

(defmethod map-archive-inquiries (archive function)
  (map-archive-array archive "inquiries" #'inquiry-data function))

(defmethod write-archive (document contents inquiries media)
  (let ((path (archive-file (format nil "export-~a.zip" (make-ulid))))
        (json (archive-file (format nil "export-~a.json" (make-ulid)))))
    (unwind-protect
         (progn
           (write-document json document contents inquiries)
           (compress-zip
            (make-instance 'zip-file
                           :entries (map 'vector
                                         (lambda (file)
                                           (destructuring-bind (name . source) file
                                             (if (typep source 'media)
                                                 (make-instance 'zip-entry
                                                                :file-name name
                                                                :content (media-file-path (media-space source)
                                                                                          (media-id source)
                                                                                          (media-mime source))
                                                                :compression-method :store)
                                                 (make-instance 'zip-entry :file-name name :content source))))
                                         (cons (cons "space.json" json) media)))
            path :if-exists :supersede))
      (uiop:delete-file-if-exists json))
    path))

(defun upload-file (id)
  (and (stringp id) (scan "^[0-9A-Z]{26}\\z" id)
       (merge-pathnames (format nil "~a.upload" id) (archive-dir))))

(defmethod create-upload ()
  (let ((id (make-ulid)))
    (with-open-file (out (archive-file (format nil "~a.upload" id))
                         :direction :output :element-type '(unsigned-byte 8) :if-exists :error))
    id))

(defmethod upload-size (id)
  (let ((path (upload-file id)))
    (and path (probe-file path)
         (with-open-file (in path :element-type '(unsigned-byte 8))
           (file-length in)))))

(defmethod append-to-upload (id octets)
  (with-open-file (out (upload-file id) :direction :output :element-type '(unsigned-byte 8)
                                        :if-exists :append :if-does-not-exist :error)
    (write-sequence octets out)))

(defmethod delete-upload (id)
  (let ((path (upload-file id)))
    (when path (uiop:delete-file-if-exists path))))

(defmethod call-with-upload (id function)
  (multiple-value-bind (zip streams)
      (handler-case (open-zip-file (upload-file id))
        (error () (fail 'invalid-input (text "This file is not a zip archive"))))
    (let ((archive (make-archive (make-hash-table :test 'equal))))
      (unwind-protect
           (progn
             (loop :for entry :across (entries zip)
                   :do (setf (gethash (file-name entry) (archive-entries archive)) entry))
             (funcall function archive))
        (mapc #'close streams)
        (when (archive-document-file archive)
          (uiop:delete-file-if-exists (archive-document-file archive)))))))

(defmethod archive-entry-size (archive name)
  (let ((entry (gethash name (archive-entries archive))))
    (and entry (uncompressed-size entry))))

(defun map-entry-octets (function entry name)
  (let ((declared (uncompressed-size entry))
        (filled 0))
    (flet ((lie () (fail 'invalid-input (text "~a in the archive is not the size its headers say" name))))
      (unless (integerp declared) (lie))
      (let ((decoded (decode-entry (lambda (buffer start end)
                                     (when (> (+ filled (- end start)) declared) (lie))
                                     (funcall function buffer start end filled)
                                     (incf filled (- end start))
                                     end)
                                   entry)))
        (unless (and (= filled declared) (= decoded (size entry))) (lie))))))

(defun entry-bytes (entry name limit)
  (let ((size (uncompressed-size entry)))
    (unless (and (integerp size) (<= size limit))
      (fail 'invalid-input (text "~a in the archive is larger than ~a bytes" name limit)))
    (let ((bytes (make-array size :element-type '(unsigned-byte 8))))
      (map-entry-octets (lambda (buffer start end filled)
                          (replace bytes buffer :start1 filled :start2 start :end2 end))
                        entry name)
      bytes)))

(defun extract-entry (entry name path)
  (with-open-file (out path :direction :output :element-type '(unsigned-byte 8) :if-exists :supersede)
    (map-entry-octets (lambda (buffer start end filled)
                        (declare (ignore filled))
                        (write-sequence buffer out :start start :end end))
                      entry name)))

(defmethod archive-entry-bytes (archive name limit)
  (let ((entry (gethash name (archive-entries archive))))
    (and entry (entry-bytes entry name limit))))

(defmethod purge-stale-archives ()
  (let ((directory (archive-dir))
        (before (- (get-universal-time) +stale-seconds+)))
    (when (uiop:directory-exists-p directory)
      (dolist (file (uiop:directory-files directory))
        (when (< (or (file-write-date file) 0) before)
          (uiop:delete-file-if-exists file))))))
