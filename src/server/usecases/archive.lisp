(defpackage #:koya-server/usecases/archive
  (:use #:cl)
  (:import-from #:koya-core/text #:text)
  (:import-from #:koya-server/domain/errors #:invalid-input #:conflict #:not-found)
  (:import-from #:koya-server/usecases/ports/store #:with-transaction)
  (:import-from #:koya-server/usecases/actor #:*actor*)
  (:import-from #:koya-server/usecases/ports/spaces
                #:load-schema #:find-space #:insert-space #:space-webhook-secret
                #:set-webhook-secret #:model-order #:set-model-order)
  (:import-from #:koya-server/usecases/schema #:replace-schema)
  (:import-from #:koya-server/usecases/contents #:value-taken-p)
  (:import-from #:koya-server/usecases/ports/keys
                #:stored-delivery-keys #:insert-delivery-key #:stored-management-keys
                #:insert-management-key #:stored-inquiry-keys #:insert-inquiry-key)
  (:import-from #:koya-server/usecases/ports/inquiries #:map-space-inquiries #:insert-inquiry)
  (:import-from #:koya-server/domain/inquiry
                #:make-inquiry #:inquiry-id #:inquiry-model #:inquiry-status #:inquiry-data
                #:inquiry-created-at #:inquiry-updated-at)
  (:import-from #:koya-server/usecases/inquiries #:internal-fields)
  (:import-from #:koya-server/usecases/ports/contents
                #:map-space-contents #:insert-content #:content-history #:record-revision)
  (:import-from #:koya-server/domain/content
                #:make-content #:content-id #:content-space #:content-model #:content-published #:content-draft
                #:content-published-p #:content-draft-p #:status-of
                #:content-draft-key #:content-created-at #:content-updated-at #:content-published-at
                #:content-revised-at #:content-slugs)
  (:import-from #:koya-server/domain/revision
                #:make-revision #:revision-event #:revision-data #:revision-by #:revision-created-at)
  (:import-from #:koya-server/usecases/ports/media
                #:space-media #:insert-media #:count-media #:write-media-file)
  (:import-from #:koya-server/usecases/media #:check-media-file #:call-with-written-media)
  (:import-from #:koya-server/usecases/ports/archives
                #:write-archive #:create-upload #:upload-size #:append-to-upload #:delete-upload
                #:call-with-upload #:archive-document #:map-archive-contents #:map-archive-inquiries
                #:archive-entry-size #:archive-entry-bytes
                #:purge-stale-archives)
  (:import-from #:koya-server/domain/media
                #:make-media #:media-id #:media-filename #:media-mime #:media-size #:media-width
                #:media-height #:media-alt #:media-created-at #:media-id-p #:+max-upload-bytes+)
  (:import-from #:koya-server/domain/lib/image #:sniff-image #:image-extension)
  (:import-from #:koya-server/domain/deploy #:+imported+)
  (:import-from #:koya-server/domain/key
                #:make-key #:key-id #:key-hash #:key-label #:key-created-at #:new-webhook-secret)
  (:import-from #:koya-core/schema
                #:schema-models #:schema-model #:slug-name-p
                #:model-fields #:field-name #:field-key #:field-option #:field-value #:key-name #:model-history-p
                #:model-kind #:model-statuses #:status-name)
  (:import-from #:koya-core/data #:without-nulls #:array-p)
  (:import-from #:access #:access)
  (:import-from #:koya-core/time #:now-iso #:parse-iso #:format-iso)
  (:import-from #:koya-core/validate #:content-id-p #:validate-content #:validate-fields #:fitted-shape #:datetime-string-p
                #:blank-value-p)
  (:import-from #:cl-ppcre #:scan)
  (:import-from #:bordeaux-threads-2 )
  (:import-from #:koya-server/log #:log-info)
  (:export #:export-space
           #:begin-import
           #:continue-import
           #:finish-import
           #:archive-file-name))
(in-package #:koya-server/usecases/archive)

(define-condition archive-error (invalid-input) ())

(defun fail (fmt &rest args)
  (error 'archive-error :text (apply #'text fmt args)))

(defun or-null (value) (if (null value) :null value))

(defun archive-file-name (space)
  (format nil "~a-~a.zip" space (remove-if-not #'digit-char-p (subseq (now-iso) 0 19))))

(defun revision->document (revision)
  (list :event (revision-event revision)
        :data (revision-data revision)
        :written-by (revision-by revision)
        :created-at (revision-created-at revision)))

(defun content->document (content)
  (list :id (content-id content)
        :model (content-model content)
        :published (if (content-published-p content) (content-published content) :null)
        :draft (if (content-draft-p content) (content-draft content) :null)
        :draft-key (or-null (content-draft-key content))
        :created-at (content-created-at content)
        :updated-at (content-updated-at content)
        :published-at (or-null (content-published-at content))
        :revised-at (or-null (content-revised-at content))
        :revisions (map 'vector #'revision->document (content-history (content-space content) (content-id content)))))

(defun inquiry->document (inquiry)
  (list :id (inquiry-id inquiry)
        :model (inquiry-model inquiry)
        :status (inquiry-status inquiry)
        :data (inquiry-data inquiry)
        :created-at (inquiry-created-at inquiry)
        :updated-at (inquiry-updated-at inquiry)))

(defun media-entry-name (id mime)
  (format nil "media/~a.~a" id (image-extension mime)))

(defun media->document (media)
  (list :id (media-id media)
        :filename (media-filename media)
        :mime (media-mime media)
        :size (media-size media)
        :width (or-null (media-width media))
        :height (or-null (media-height media))
        :alt (media-alt media)
        :created-at (media-created-at media)
        :file (media-entry-name (media-id media) (media-mime media))))

(defun key->document (key)
  (list :id (key-id key) :key-hash (key-hash key)
        :label (key-label key) :created-at (key-created-at key)))

(defun export-space (space)
  (let* ((schema (or (load-schema space) (fail "Space ~a not found" space)))
         (media (space-media space))
         (document (list :space space
                         :exported-at (now-iso)
                         :schema schema
                         :model-order (coerce (model-order space) 'vector)
                         :media (map 'vector #'media->document media)
                         :webhook-secret (space-webhook-secret space)
                         :delivery-keys (map 'vector #'key->document (stored-delivery-keys space))
                         :management-keys (map 'vector #'key->document (stored-management-keys space))
                         :inquiry-keys (map 'vector #'key->document (stored-inquiry-keys space)))))
    (mapc #'check-media-file media)
    (purge-stale-archives)
    (multiple-value-prog1
        (write-archive document
                       (lambda (emit)
                         (map-space-contents space (lambda (content) (funcall emit (content->document content)))))
                       (lambda (emit)
                         (map-space-inquiries space (lambda (inquiry) (funcall emit (inquiry->document inquiry)))))
                       (mapcar (lambda (m) (cons (media-entry-name (media-id m) (media-mime m)) m))
                                        media))
      (log-info :koya.archive "space ~a exported" space))))

(defun value-of (object key)
  (multiple-value-bind (value found) (access object key :test #'eq)
    (if (or (not found) (eq value :null)) (values nil nil) (values value t))))

(defun string-field (object key &key required)
  (let ((value (value-of object key)))
    (cond ((stringp value) value)
          ((and (null value) (not required)) nil)
          (t (fail "~a must be a string" (key-name key))))))

(defun data-field (object key)
  (multiple-value-bind (value found) (value-of object key)
    (unless (listp value) (fail "~a must be an object or null" (key-name key)))
    (values (without-nulls value) found)))

(defun array-field (object key &optional (name "~a") &rest args)
  (multiple-value-bind (value found) (value-of object key)
    (cond ((not found) #())
          ((array-p value) value)
          (t (fail "~a must be an array" (apply #'text name (or args (list (key-name key)))))))))

(defun timestamp-field (object key id &key required (what "Content"))
  (let ((value (value-of object key)))
    (cond ((and (null value) (not required)) nil)
          ((and (stringp value) (datetime-string-p value)) (format-iso (parse-iso value)))
          (t (fail "~a ~a: ~a must be an ISO 8601 datetime with a date, a time and a zone" (text what) id (key-name key))))))

(defun check-fits (id model data)
  (let ((error (first (validate-content model data))))
    (when error
      (fail "Content ~a: ~a ~a" id (getf error :field) (getf error :message)))))

(defun parse-content (object space schema)
  (unless (listp object) (fail "Each content must be an object"))
  (let ((id (string-field object :id :required t))
        (model (string-field object :model :required t)))
    (multiple-value-bind (published published-p) (data-field object :published)
      (multiple-value-bind (draft draft-p) (data-field object :draft)
        (unless (and (content-id-p id) (string/= id "new")) (fail "~s is not a content id" id))
        (unless (schema-model schema model) (fail "Content ~a belongs to ~a, which the schema has no model for" id model))
        (unless (or published-p draft-p) (fail "Content ~a has neither published data nor a draft" id))
        (let ((revisions (array-field object :revisions "The revisions of content ~a" id)))
          (when published-p (check-fits id (schema-model schema model) published))
          (when draft-p (check-fits id (schema-model schema model) draft))
          (list
           (make-content :id id :space space :model model :status (status-of published-p draft-p)
                         :published published :draft draft
                         :draft-key (and draft-p (string-field object :draft-key))
                         :created-at (timestamp-field object :created-at id :required t)
                         :updated-at (timestamp-field object :updated-at id :required t)
                         :published-at (and published-p (timestamp-field object :published-at id :required t))
                         :revised-at (and published-p (timestamp-field object :revised-at id :required t)))
           (let ((parsed (map 'list (lambda (r)
                                      (unless (and (listp r) (listp (value-of r :data)) (nth-value 1 (value-of r :data)))
                                        (fail "A revision of content ~a has no data" id))
                                      (make-revision :content-id id
                                                     :event (string-field r :event :required t)
                                                     :data (fitted-shape (schema-model schema model) (value-of r :data))
                                                     :by (or (string-field r :written-by) "")
                                                     :created-at (timestamp-field r :created-at id :required t)))
                              revisions)))
             (and (model-history-p (schema-model schema model)) parsed))))))))

(defun check-inquiry-data (id model-name model data)
  (let ((known (mapcar #'field-key (model-fields model))))
    (loop :for key :in data :by #'cddr
          :unless (member key known)
            :do (fail "Inquiry ~a: ~a is not a field of ~a" id (key-name key) model-name)))
  (let ((error (first (validate-fields (internal-fields model)
                                       (loop :for field :in (internal-fields model)
                                             :append (multiple-value-bind (value found) (field-value data field)
                                                       (and found (list (field-key field) value))))
                                       nil))))
    (when error
      (fail "Inquiry ~a: ~a ~a" id (getf error :field) (getf error :message)))))

(defun parse-inquiry (object space schema)
  (unless (listp object) (fail "Each inquiry must be an object"))
  (let* ((id (string-field object :id :required t))
         (model-name (string-field object :model :required t))
         (model (schema-model schema model-name))
         (status (string-field object :status :required t)))
    (unless (content-id-p id) (fail "~s is not an inquiry id" id))
    (unless (and model (eq (model-kind model) :inquiry))
      (fail "Inquiry ~a belongs to ~a, which the schema has no inquiry model for" id model-name))
    (unless (member status (mapcar #'status-name (model-statuses model)) :test #'equal)
      (fail "Inquiry ~a is at ~s, which ~a has no status for" id status model-name))
    (multiple-value-bind (data found) (data-field object :data)
      (unless found (fail "Inquiry ~a has no data" id))
      (check-inquiry-data id model-name model data)
      (make-inquiry :id id :space space :model model-name :status status :data data
                    :created-at (timestamp-field object :created-at id :required t :what "Inquiry")
                    :updated-at (timestamp-field object :updated-at id :required t :what "Inquiry")))))

(defun parse-media (object space archive)
  (unless (listp object) (fail "Each media must be an object"))
  (let ((id (string-field object :id :required t))
        (mime (string-field object :mime :required t)))
    (unless (media-id-p id) (fail "~s is not a media id" id))
    (unless (image-extension mime) (fail "Media ~a is ~a, which is not an accepted image type" id mime))
    (let* ((entry (media-entry-name id mime))
           (size (or (archive-entry-size archive entry) (fail "The archive has no file for media ~a" id))))
      (when (> size +max-upload-bytes+)
        (fail "The file of media ~a is larger than an upload may be" id))
      (let ((bytes (archive-entry-bytes archive entry +max-upload-bytes+)))
        (multiple-value-bind (sniffed width height) (sniff-image bytes)
          (unless (equal sniffed mime) (fail "The file of media ~a is not the ~a it says it is" id mime))
          (cons (make-media :id id :space space :mime mime :size (length bytes) :width width :height height
                            :filename (or (string-field object :filename) "upload")
                            :alt (or (string-field object :alt) "")
                            :created-at (string-field object :created-at :required t))
                entry))))))

(defun parse-keys (document key)
  (let ((keys (array-field document key)))
    (map 'list (lambda (k)
                 (unless (listp k) (fail "Each of ~a must be an object" (key-name key)))
                 (let ((hash (string-field k :key-hash :required t)))
                   (unless (scan "^[0-9a-f]{64}\\z" hash) (fail "~s is not a key hash" hash))
                   (make-key :id (string-field k :id :required t) :hash hash
                             :label (or (string-field k :label) "")
                             :created-at (string-field k :created-at :required t))))
         keys)))

(defun check-target (space)
  (when (and (find-space space)
             (or (schema-models (load-schema space))
                 (plusp (count-media space))
                 (stored-delivery-keys space)
                 (stored-management-keys space)
                 (stored-inquiry-keys space)))
    (fail "Space ~a is not empty. Import into a new space, or one with no models, media or keys." space)))

(defun write-media-files (space archive media wrote)
  (loop :for (m . entry) :in media
        :do (unless (write-media-file space (media-id m) (media-mime m) (archive-entry-bytes archive entry +max-upload-bytes+))
              (fail "The file of media ~a is already in the media library" (media-id m)))
            (funcall wrote (media-id m) (media-mime m))))

(defvar *uploads-lock* (bordeaux-threads-2:make-lock :name "koya-uploads"))

(defun no-such-import (id)
  (error 'not-found :text (text "There is no import ~a; start again" id)))

(defun begin-import ()
  (purge-stale-archives)
  (create-upload))

(defun continue-import (id offset octets)
  (bordeaux-threads-2:with-lock-held (*uploads-lock*)
    (let ((size (or (upload-size id) (no-such-import id))))
      (unless (eql offset size)
        (error 'conflict :text (text "The import has ~a bytes; a piece at ~a does not follow them"
                                     size offset)))
      (append-to-upload id octets))))

(defun finish-import (id &key (by *actor*))
  (bordeaux-threads-2:with-lock-held (*uploads-lock*)
    (unless (upload-size id) (no-such-import id))
    (unwind-protect (call-with-upload id (lambda (archive) (import-from-archive archive :by by)))
      (delete-upload id))))

(defun import-from-archive (archive &key by)
  (let* ((document (archive-document archive))
         (space (string-field document :space :required t))
         (schema (value-of document :schema)))
    (unless (slug-name-p space) (fail "~s is not a space name" space))
    (check-target space)
    (array-field document :contents)
    (array-field document :inquiries)
    (let ((media (map 'list (lambda (o) (parse-media o space archive))
                      (array-field document :media)))
          (delivery-keys (parse-keys document :delivery-keys))
          (management-keys (parse-keys document :management-keys))
          (inquiry-keys (parse-keys document :inquiry-keys)))
      (prog1 (import-into space archive schema media
                          :model-order (coerce (array-field document :model-order) 'list)
                          :secret (string-field document :webhook-secret)
                          :delivery-keys delivery-keys
                          :management-keys management-keys
                          :inquiry-keys inquiry-keys
                          :by by)
        (log-info :koya.archive "space ~a imported" space)))))

(defun check-unique (schema content)
  (let ((model (schema-model schema (content-model content))))
    (dolist (field (model-fields model))
      (when (field-option field :unique)
        (dolist (data (list (and (content-published-p content) (content-published content))
                            (and (content-draft-p content) (content-draft content))))
          (multiple-value-bind (value found) (field-value data field)
            (when (and found (not (blank-value-p value))
                       (value-taken-p (content-space content) model field value :exclude-id (content-id content)))
              (fail "Content ~a: ~a must be unique" (content-id content) (field-name field)))))))))

(defun import-content (space schema object)
  (destructuring-bind (content revisions) (parse-content object space schema)
    (check-unique schema content)
    (unless (apply #'insert-content content (content-slugs (schema-model schema (content-model content)) content))
      (fail "Content ~a appears twice in the archive" (content-id content)))
    (dolist (r revisions) (record-revision space r))))

(defun import-inquiry (space schema object)
  (let ((inquiry (parse-inquiry object space schema)))
    (unless (insert-inquiry inquiry)
      (fail "Inquiry ~a appears twice in the archive" (inquiry-id inquiry)))))

(defun import-into (space archive schema media &key model-order secret delivery-keys management-keys inquiry-keys by)
  (call-with-written-media
   space
   (lambda (wrote)
     (write-media-files space archive media wrote)
     (with-transaction
       (check-target space)
       (unless (find-space space) (insert-space space (new-webhook-secret)))
       (replace-schema space schema :by by :via +imported+)
       (set-model-order space model-order)
       (when secret (set-webhook-secret space secret))
       (unless (and (every (lambda (k) (insert-delivery-key space k)) delivery-keys)
                    (every (lambda (k) (insert-management-key space k)) management-keys)
                    (every (lambda (k) (insert-inquiry-key space k)) inquiry-keys))
         (fail "A key in the archive is already a key of another space"))
       (loop :for (m) :in media :do (insert-media m))
       (map-archive-contents archive (lambda (object) (import-content space schema object)))
       (map-archive-inquiries archive (lambda (object) (import-inquiry space schema object))))))
  space)
