(defpackage #:koya-core/schema
  (:use #:cl)
  (:import-from #:koya-core/case
                #:camel-key #:kebab-keyword #:name-does-not-come-back)
  (:import-from #:koya-core/data #:array-p)
  (:import-from #:koya-core/json #:to-json)
  (:import-from #:access
                #:access #:rem-plist-val)
  (:import-from #:cl-ppcre
                #:scan #:create-scanner)
  (:export #:+schema-version+
           #:+system-fields+
           #:*field-types*
           #:field-type-options
           #:+option-keys+
           #:field
           #:make-field
           #:field-name
           #:field-key
           #:field-type
           #:field-options
           #:field-option
           #:field-fields
           #:field-row-kinds
           #:field-row-kind
           #:field-path-parts
           #:row-kind
           #:row-field-id
           #:row-fields
           #:map-data-fields
           #:field-value
           #:without-field
           #:name-key
           #:key-name
           #:custom-field
           #:make-custom-field
           #:custom-field-name
           #:custom-field-fields
           #:schema-custom-fields
           #:field-required-p
           #:field-unique-p
           #:field-many-p
           #:field-internal-p
           #:field-was
           #:forget-rename
           #:model
           #:make-model
           #:model-name
           #:model-kind
           #:model-fields
           #:model-field
           #:model-slug-field
           #:model-options
           #:model-was
           #:model-statuses
           #:status-name
           #:status-archived-p
           #:status-was
           #:model-forget-renames
           #:make-webhook
           #:webhook-label
           #:webhook-url
           #:webhook-only
           #:webhook-on
           #:webhook-takes-p
           #:webhook-fields
           #:webhook-fields-of
           #:+webhook-events+
           #:webhook-sends-contents-p
           #:webhook-covers-p
           #:model-preview-url
           #:model-public-url
           #:model-label
           #:model-history-p
           #:schema
           #:make-schema
           #:schema-webhooks
           #:schema-models
           #:schema-model
           #:schema-error
           #:schema-error-message
           #:shown
           #:schema-errors
           #:check-schema
           #:check-deployable
           #:slug-name-p))
(in-package #:koya-core/schema)

(defparameter +schema-version+ 1)

(defparameter +system-fields+ '("id" "createdAt" "updatedAt" "publishedAt" "revisedAt"))

(defparameter *field-types*
  '((:text      :required :max-length :pattern :unique)
    (:textarea  :required :max-length)
    (:richtext  :required)
    (:number    :required :min :max :integer)
    (:boolean   :required :default)
    (:date      :required)
    (:datetime  :required)
    (:select    :required :options :many)
    (:media     :required :many)
    (:reference :required :model :many)
    (:slug      :required :pattern)
    (:custom    :required :custom-field)
    (:repeater  :required :custom-fields)))

(defparameter *universal-options* '(:was :help :internal))

(defun field-type-p (type)
  (and (assoc type *field-types*) t))

(defun field-type-options (type)
  (append (rest (assoc type *field-types*)) *universal-options*))

(defparameter +option-keys+
  (remove-duplicates (append (loop :for (nil . options) :in *field-types* :append options)
                             *universal-options*)))

(define-condition schema-error (error)
  ((message :initarg :message :reader schema-error-message))
  (:report (lambda (c s) (format s "Invalid schema: ~a" (schema-error-message c)))))

(defun fail (fmt &rest args)
  (error 'schema-error :message (apply #'format nil fmt args)))

(defun jsonable (value)
  (cond ((eq value t) t)
        ((null value) nil)
        ((eq value 'null) value)
        ((symbolp value) (string-downcase (symbol-name value)))
        ((consp value) (map 'vector #'jsonable value))
        ((and (rationalp value) (not (integerp value))) (float value 1d0))
        ((array-p value) (map 'vector #'jsonable value))
        (t value)))

(defun shown (value)
  (to-json (jsonable value)))

(defun option-name (key)
  (if (symbolp key)
      (handler-case (camel-key key)
        (name-does-not-come-back () (string-downcase (symbol-name key))))
      (shown key)))

(defun slug-name-p (string)
  (and (stringp string) (scan "^[a-z][a-z0-9-]*\\z" string) t))

(defun field-name-p (string)
  (and (stringp string) (scan "^[a-z][a-zA-Z0-9]*\\z" string) t))

(defstruct (field (:constructor %make-field))
  name
  key
  type
  options
  fields)

(defun name-key (name)
  (kebab-keyword name))

(defun key-name (key)
  (if (stringp key) key (camel-key key)))

(defun camel-name (given)
  (if (symbolp given)
      (handler-case (camel-key given)
        (name-does-not-come-back (c) (fail "~a" c)))
      given))

(defun normalize-option (key value)
  (flet ((name-string (v) (if (symbolp v) (string-downcase (symbol-name v)) v)))
    (case key
      (:model (name-string value))
      ((:was :custom-field) (if (and value (symbolp value)) (camel-name value) value))
      (:options (if (listp value)
                    (mapcar #'name-string value)
                    value))
      (:custom-fields (if (listp value)
                          (mapcar (lambda (v) (if (and v (symbolp v)) (camel-name v) v)) value)
                          value))
      (t value))))

(defun check-option-value (field-name key value)
  (flet ((bad (what &optional (seen value))
           (fail "field ~a: option ~a must be ~a, got ~a" (shown field-name) (camel-key key) what (shown seen))))
    (case key
      ((:required :unique :integer :many :default :internal)
       (unless (member value '(t nil)) (bad "true or false")))
      (:max-length
       (unless (and (integerp value) (plusp value)) (bad "a positive integer")))
      ((:min :max)
       (unless (realp value) (bad "a number")))
      (:pattern
       (unless (stringp value) (bad "a string"))
       (handler-case (create-scanner value)
         (error () (fail "field ~a: pattern ~a is not a valid regular expression" (shown field-name) (shown value)))))
      (:options
       (unless (and (consp value) (every #'stringp value)) (bad "a non-empty list of strings" (or value #())))
       (when (/= (length value) (length (remove-duplicates value :test #'string=)))
         (bad "a list without duplicates")))
      (:model
       (unless (slug-name-p value) (bad "a model name")))
      (:custom-field
       (unless (field-name-p value) (bad "a field name")))
      (:custom-fields
       (unless (and (consp value) (every #'field-name-p value)) (bad "a non-empty list of custom field names" (or value #())))
       (when (/= (length value) (length (remove-duplicates value :test #'string=)))
         (bad "a list without duplicates")))
      (:help
       (unless (and (stringp value) (plusp (length value))) (bad "a non-empty string")))
      (:was
       (unless (field-name-p value) (bad "a field name"))
       (when (member value +system-fields+ :test #'string=)
         (fail "field ~a: was names the system field ~a" (shown field-name) (shown value)))))))

(defun make-field (name type &rest options)
  (let ((name (camel-name name))
        (options (loop :for (k v) :on options :by #'cddr
                       :unless (and (eq k :was) (null v))
                         :append (list k (normalize-option k v)))))
    (unless (field-name-p name)
      (fail "field name ~a must be a camelCase identifier" (shown name)))
    (when (member name +system-fields+ :test #'string=)
      (fail "field name ~a is reserved for a system field" (shown name)))
    (unless (field-type-p type)
      (fail "unknown field type ~a for field ~a" (shown type) (shown name)))
    (loop :for (k v) :on options :by #'cddr
          :unless (member k (field-type-options type))
            :do (fail "option ~a is not allowed on ~(~a~) field ~a" (option-name k) type (shown name))
          :do (check-option-value name k v))
    (when (and (eq type :select) (null (getf options :options)))
      (fail "select field ~a needs options" (shown name)))
    (when (and (eq type :reference) (null (getf options :model)))
      (fail "reference field ~a needs model" (shown name)))
    (when (and (eq type :custom) (null (getf options :custom-field)))
      (fail "custom field ~a needs customField" (shown name)))
    (when (and (eq type :repeater) (null (getf options :custom-fields)))
      (fail "repeater ~a needs customFields" (shown name)))
    (when (equal (getf options :was) name)
      (fail "field ~a: was must name the field it was renamed from, not itself" (shown name)))
    (%make-field :name name :key (name-key name) :type type :options options)))

(defun field-option (field key &optional default)
  (getf (field-options field) key default))

(defun field-was (field)
  (field-option field :was))

(defun forget-rename (options)
  (loop :for (key value) :on options :by #'cddr
        :unless (eq key :was) :append (list key value)))

(defun field-forget-rename (field)
  (if (field-was field)
      (%make-field :name (field-name field) :key (field-key field) :type (field-type field)
                   :options (forget-rename (field-options field))
                   :fields (field-fields field))
      field))

(defstruct (custom-field (:constructor %make-custom-field))
  name
  fields)

(defun make-custom-field (name fields)
  (let ((name (camel-name name)))
    (unless (field-name-p name)
      (fail "custom field name ~a must be a camelCase identifier" (shown name)))
    (when (null fields)
      (fail "custom field ~a has no fields" (shown name)))
    (let ((names (mapcar #'field-name fields)))
      (when (/= (length names) (length (remove-duplicates names :test #'string=)))
        (fail "custom field ~a has duplicate field names" (shown name))))
    (dolist (field fields)
      (when (string= (field-name field) "fieldId")
        (fail "custom field ~a: fieldId names a row's custom field and cannot be a field" (shown name)))
      (when (member (field-type field) '(:slug :custom :repeater))
        (fail "custom field ~a: a ~(~a~) field cannot be inside a custom field" (shown name) (field-type field)))
      (when (field-option field :unique)
        (fail "custom field ~a: field ~a cannot be unique inside a custom field" (shown name) (shown (field-name field))))
      (when (field-was field)
        (fail "custom field ~a: field ~a cannot be renamed with was inside a custom field" (shown name) (shown (field-name field)))))
    (refuse-internal-fields fields (format nil "custom field ~a" (shown name)))
    (%make-custom-field :name name :fields fields)))

(defun field-row-kinds (field) (field-fields field))

(defun field-row-kind (field name)
  (find name (field-row-kinds field) :key #'custom-field-name :test #'equal))

(defun field-value (object field)
  (access object (field-key field) :test #'eq))

(define-setf-expander field-value (object field &environment env)
  (get-setf-expansion `(access ,object (field-key ,field) :test #'eq) env))

(defun without-field (object field)
  (values (rem-plist-val (field-key field) object :test #'eq)))

(defun row-field-id (row)
  (access row :field-id :test #'eq))

(defun row-fields (row)
  (values (rem-plist-val :field-id row :test #'eq)))

(defun row-kind (field row)
  (let ((id (and (listp row) (row-field-id row))))
    (values (field-row-kind field id) id)))

(defun map-data-fields (fields data fn)
  (labels ((walk (fields data outer)
             (let ((out (copy-list data)))
               (dolist (field fields out)
                 (multiple-value-bind (value found) (field-value out field)
                   (case (field-type field)
                     (:custom
                      (when (and found (listp value))
                        (setf (field-value out field) (walk (field-fields field) value field))))
                     (:repeater
                      (when (array-p value)
                        (setf (field-value out field)
                              (map 'vector (lambda (row)
                                             (let ((kind (row-kind field row)))
                                               (if kind (walk (custom-field-fields kind) row field) row)))
                                   value))))
                     (t (setf out (funcall fn field value found out outer)))))))))
    (walk fields data nil)))

(defun field-path-parts (path)
  (let* ((bracket (position #\[ path))
         (dot (position #\. path))
         (end (or bracket dot)))
    (if (null end)
        (values path nil nil)
        (values (subseq path 0 end)
                (and bracket (subseq path (1+ bracket) (position #\] path)))
                (and dot (subseq path (1+ dot)))))))

(defun field-required-p (field) (and (field-option field :required) t))
(defun field-unique-p (field) (or (eq (field-type field) :slug) (and (field-option field :unique) t)))
(defun field-many-p (field) (and (field-option field :many) t))
(defun field-internal-p (field) (and (field-option field :internal) t))

(defun webhook-label (webhook) (getf webhook :label))
(defun webhook-url (webhook) (getf webhook :url))
(defun webhook-only (webhook)
  (getf webhook :only))

(defun webhook-on (webhook)
  (getf webhook :on))

(defparameter +webhook-events+ '("publish" "unpublish" "delete" "draft" "discard" "deploy" "submit"))

(defun webhook-takes-p (webhook event)
  (let ((on (webhook-on webhook)))
    (if on
        (and (member event on :test #'string=) t)
        (string/= event "submit"))))

(defun normalize-on (label on)
  (let ((names (cond ((null on) '())
                     ((or (symbolp on) (stringp on)) (list on))
                     ((listp on) on)
                     (t (fail "webhook ~a: on must be an event or a list of them, got ~a" (shown label) (shown on))))))
    (let ((names (mapcar (lambda (n)
                           (let ((n (if (symbolp n) (string-downcase (symbol-name n)) n)))
                             (unless (member n +webhook-events+ :test #'equal)
                               (fail "webhook ~a: on must name events (~{~a~^, ~}), got ~a"
                                     (shown label) +webhook-events+ (shown n)))
                             n))
                         names)))
      (when (/= (length names) (length (remove-duplicates names :test #'string=)))
        (fail "webhook ~a: on names the same event twice" (shown label)))
      names)))

(defun webhook-covers-p (webhook model-name)
  (let ((only (webhook-only webhook)))
    (or (null only) (and (member model-name only :test #'string=) t))))

(defun webhook-sends-contents-p (webhook model-name)
  (and (webhook-covers-p webhook model-name)
       (some (lambda (event) (webhook-takes-p webhook event)) (remove "submit" +webhook-events+ :test #'string=))
       t))

(defun normalize-only (label only)
  (let ((names (cond ((null only) '())
                     ((or (symbolp only) (stringp only)) (list only))
                     ((listp only) only)
                     (t (fail "webhook ~a: only must be a model name or a list of them, got ~a" (shown label) (shown only))))))
    (let ((names (mapcar (lambda (n)
                           (let ((n (if (symbolp n) (string-downcase (symbol-name n)) n)))
                             (unless (slug-name-p n)
                               (fail "webhook ~a: only must name models, got ~a" (shown label) (shown n)))
                             n))
                         names)))
      (when (/= (length names) (length (remove-duplicates names :test #'string=)))
        (fail "webhook ~a: only names the same model twice" (shown label)))
      names)))

(defun webhook-fields (webhook)
  (getf webhook :fields))

(defun webhook-fields-of (webhook model-name)
  (let ((entry (assoc model-name (webhook-fields webhook) :test #'string=)))
    (if entry (rest entry) :all)))

(defun normalize-model-fields (label entry)
  (unless (and (consp entry) (listp (rest entry)))
    (fail "webhook ~a: fields must list models, each with its fields, got ~s" (shown label) entry))
  (destructuring-bind (model . names) entry
    (let ((model (if (symbolp model) (string-downcase (symbol-name model)) model))
          (names (mapcar #'camel-name names)))
      (unless (slug-name-p model)
        (fail "webhook ~a: fields must name models, got ~a" (shown label) (shown model)))
      (dolist (name names)
        (unless (field-name-p name)
          (fail "webhook ~a: fields of ~a must name fields, got ~a" (shown label) model (shown name))))
      (when (/= (length names) (length (remove-duplicates names :test #'string=)))
        (fail "webhook ~a: fields of ~a names the same field twice" (shown label) model))
      (cons model names))))

(defun normalize-webhook-fields (label fields)
  (unless (listp fields)
    (fail "webhook ~a: fields must list models, each with its fields, got ~a" (shown label) (shown fields)))
  (let ((entries (mapcar (lambda (entry) (normalize-model-fields label entry)) fields)))
    (when (/= (length entries) (length (remove-duplicates entries :key #'first :test #'string=)))
      (fail "webhook ~a: fields names the same model twice" (shown label)))
    entries))

(defun web-url-p (url)
  (or (and (> (length url) 7) (string-equal "http://" url :end2 7))
      (and (> (length url) 8) (string-equal "https://" url :end2 8))))

(defun make-webhook (label url &key only on fields)
  (unless (and (stringp label) (plusp (length label))) (fail "webhook label must be a non-empty string, got ~a" (shown label)))
  (unless (and (stringp url) (plusp (length url))) (fail "webhook ~a: url must be a non-empty string, got ~a" (shown label) (shown url)))
  (unless (web-url-p url) (fail "webhook ~a: url ~a must start with http:// or https://" (shown label) (shown url)))
  (let ((only (normalize-only label only))
        (on (normalize-on label on))
        (fields (normalize-webhook-fields label fields)))
    (append (list :label label :url url) (and only (list :only only)) (and on (list :on on))
            (and fields (list :fields fields)))))

(defun normalize-webhook (entry)
  (if (and (consp entry) (keywordp (first entry)))
      (make-webhook (getf entry :label) (getf entry :url)
                    :only (getf entry :only) :on (getf entry :on) :fields (getf entry :fields))
      (fail "a webhook must be (webhook label url), got ~s" entry)))

(defun normalize-webhooks (webhooks where)
  (unless (listp webhooks)
    (fail "~a: webhooks must be a list, got ~a" where (shown webhooks)))
  (let ((hooks (mapcar #'normalize-webhook webhooks)))
    (let ((labels (mapcar #'webhook-label hooks)))
      (when (/= (length labels) (length (remove-duplicates labels :test #'string=)))
        (fail "~a: webhook labels must be unique" where)))
    hooks))

(defstruct (model (:constructor %make-model))
  name
  kind
  fields
  options
  statuses)

(defparameter +inquiry-field-types+ '(:text :textarea :number :boolean :date :datetime :select))

(defun status-name (status) (getf status :name))
(defun status-archived-p (status) (getf status :archived))
(defun status-was (status) (getf status :was))

(defun status-name-p (value)
  (and (stringp value) (plusp (length value))))

(defun make-status (model-name given)
  (let* ((given (if (consp given) given (list given)))
         (name (first given))
         (options (rest given)))
    (unless (and (null (cdr (last given))) (evenp (length options)))
      (fail "model ~a: a status is a name, or a name with archived and was, got ~s" (shown model-name) given))
    (loop :for (key) :on options :by #'cddr
          :unless (member key '(:archived :was))
            :do (fail "model ~a: a status takes archived and was, not ~a" (shown model-name) (option-name key)))
    (let ((archived (getf options :archived))
          (was (getf options :was)))
      (unless (status-name-p name)
        (fail "model ~a: a status must be a non-empty string, got ~a" (shown model-name) (shown name)))
      (unless (member archived '(t nil))
        (fail "model ~a: status ~a: archived must be true or false, got ~a" (shown model-name) (shown name) (shown archived)))
      (when was
        (unless (status-name-p was)
          (fail "model ~a: status ~a: was must be a non-empty string, got ~a" (shown model-name) (shown name) (shown was)))
        (when (string= was name)
          (fail "model ~a: status ~a: was must name the status it was renamed from, not itself" (shown model-name) (shown name))))
      (append (list :name name) (and archived (list :archived t)) (and was (list :was was))))))

(defun check-statuses (model-name statuses)
  (when (null statuses)
    (fail "model ~a: an inquiry model needs at least one status" (shown model-name)))
  (let ((names (mapcar #'status-name statuses))
        (renames (remove nil (mapcar #'status-was statuses))))
    (when (/= (length names) (length (remove-duplicates names :test #'string=)))
      (fail "model ~a has duplicate statuses" (shown model-name)))
    (when (/= (length renames) (length (remove-duplicates renames :test #'string=)))
      (fail "model ~a: two statuses are renamed from the same status" (shown model-name)))
    (dolist (was renames)
      (when (member was names :test #'string=)
        (fail "model ~a: a status is renamed from ~a, which the model still declares" (shown model-name) (shown was)))))
  (when (status-archived-p (first statuses))
    (fail "model ~a: the first status is where an inquiry starts, so it cannot be archived" (shown model-name))))

(defun check-inquiry-fields (model-name fields)
  (dolist (field fields)
    (unless (member (field-type field) +inquiry-field-types+)
      (fail "model ~a: an inquiry model has no ~(~a~) field" (shown model-name) (field-type field)))
    (when (field-option field :unique)
      (fail "model ~a: field ~a cannot be unique in an inquiry model" (shown model-name) (shown (field-name field))))
    (when (field-option field :default)
      (fail "model ~a: field ~a cannot have a default in an inquiry model, which keeps what was sent"
            (shown model-name) (shown (field-name field))))
    (when (string= (field-name field) "status")
      (fail "model ~a: status is an inquiry's own and cannot be a field" (shown model-name)))
    (when (and (field-internal-p field) (field-required-p field))
      (fail "model ~a: field ~a is internal, filled in later in the admin UI, so it cannot be required"
            (shown model-name) (shown (field-name field))))))

(defun refuse-internal-fields (fields where)
  (dolist (field fields)
    (when (field-internal-p field)
      (fail "~a: field ~a cannot be internal; only an inquiry model has internal fields" where (shown (field-name field))))))

(defun check-field-renames (model-name fields)
  (let ((names (mapcar #'field-name fields))
        (renames (remove nil (mapcar #'field-was fields))))
    (when (/= (length renames) (length (remove-duplicates renames :test #'string=)))
      (fail "model ~a: two fields are renamed from the same field" (shown model-name)))
    (dolist (was renames)
      (when (member was names :test #'string=)
        (fail "model ~a: a field is renamed from ~a, which the model still declares" (shown model-name) (shown was))))))

(defun name-designator (value)
  (cond ((stringp value) (string-downcase value))
        ((and value (symbolp value)) (string-downcase (symbol-name value)))
        (t value)))

(defun make-model (name kind fields &key preview-url public-url label was history (statuses nil statuses-given))
  (let ((name (string-downcase (string name)))
        (was (name-designator was))
        (label (if (and label (symbolp label)) (camel-name label) label)))
    (dolist (url (list preview-url public-url))
      (unless (or (null url) (stringp url))
        (fail "model ~a: URL templates must be strings" (shown name)))
      (unless (or (null url) (web-url-p url))
        (fail "model ~a: URL template ~a must start with http:// or https://" (shown name) (shown url))))
    (unless (or (null label) (stringp label))
      (fail "model ~a: label must name a field" (shown name)))
    (unless (member history '(t nil))
      (fail "model ~a: history must be true or false, got ~a" (shown name) (shown history)))
    (unless (slug-name-p name)
      (fail "model name ~a must be lowercase letters, digits and hyphens" (shown name)))
    (when was
      (unless (slug-name-p was)
        (fail "model ~a: was ~a must be a model name" (shown name) (shown was)))
      (when (string= was name)
        (fail "model ~a: was must name the model it was renamed from, not itself" (shown name))))
    (unless (member kind '(:list :object :inquiry))
      (fail "model ~a: kind must be \"list\", \"object\" or \"inquiry\", got ~a" (shown name) (shown kind)))
    (unless (listp statuses)
      (fail "model ~a: statuses must be a list, got ~a" (shown name) (shown statuses)))
    (cond ((eq kind :inquiry)
           (when (or preview-url public-url history)
             (fail "model ~a: an inquiry model has no preview or public URL and no history" (shown name)))
           (setf statuses (mapcar (lambda (status) (make-status name status)) statuses))
           (check-statuses name statuses)
           (check-inquiry-fields name fields))
          (statuses-given
           (fail "model ~a: only an inquiry model has statuses" (shown name))))
    (unless (eq kind :inquiry)
      (refuse-internal-fields fields (format nil "model ~a" (shown name))))
    (let ((names (mapcar #'field-name fields)))
      (when (/= (length names) (length (remove-duplicates names :test #'string=)))
        (fail "model ~a has duplicate field names" (shown name))))
    (check-field-renames name fields)
    (%make-model :name name :kind kind :fields fields :statuses statuses
                 :options (append (and preview-url (list :preview-url preview-url))
                                  (and public-url (list :public-url public-url))
                                  (and label (list :label label))
                                  (and history (list :history t))
                                  (and was (list :was was))))))

(defun model-preview-url (model) (getf (model-options model) :preview-url))
(defun model-public-url (model) (getf (model-options model) :public-url))

(defun model-label (model)
  (getf (model-options model) :label))

(defun model-history-p (model)
  (getf (model-options model) :history))

(defun model-was (model)
  (getf (model-options model) :was))

(defun model-forget-renames (model)
  (%make-model :name (model-name model) :kind (model-kind model)
               :fields (mapcar #'field-forget-rename (model-fields model))
               :options (forget-rename (model-options model))
               :statuses (mapcar #'forget-rename (model-statuses model))))

(defun model-slug-field (model)
  (let ((slugs (remove-if-not (lambda (field) (eq (field-type field) :slug)) (model-fields model))))
    (and (eq (model-kind model) :list) (= (length slugs) 1) (first slugs))))

(defun model-field (model name)
  (find (camel-name name) (model-fields model)
        :key #'field-name :test #'string=))

(defstruct (schema (:constructor %make-schema))
  webhooks
  custom-fields
  models)

(defun resolve-custom-fields (model custom-fields)
  (flet ((named (name) (find name custom-fields :key #'custom-field-name :test #'string=)))
    (flet ((resolve (field)
             (case (field-type field)
               (:custom
                (let ((custom (named (field-option field :custom-field))))
                  (%make-field :name (field-name field) :key (field-key field) :type :custom :options (field-options field)
                               :fields (and custom (custom-field-fields custom)))))
               (:repeater
                (%make-field :name (field-name field) :key (field-key field) :type :repeater :options (field-options field)
                             :fields (remove nil (mapcar #'named (field-option field :custom-fields)))))
               (t field))))
      (%make-model :name (model-name model) :kind (model-kind model)
                   :fields (mapcar #'resolve (model-fields model))
                   :options (model-options model)
                   :statuses (model-statuses model)))))

(defun make-schema (&key webhooks custom-fields models)
  (let ((names (mapcar #'model-name models)))
    (when (/= (length names) (length (remove-duplicates names :test #'string=)))
      (fail "duplicate model names")))
  (let ((names (mapcar #'custom-field-name custom-fields)))
    (when (/= (length names) (length (remove-duplicates names :test #'string=)))
      (fail "duplicate custom field names")))
  (%make-schema :webhooks (normalize-webhooks webhooks "schema")
                :custom-fields custom-fields
                :models (mapcar (lambda (model) (resolve-custom-fields model custom-fields)) models)))

(defun schema-custom-field (schema name)
  (find name (schema-custom-fields schema) :key #'custom-field-name :test #'string=))

(defun schema-model (schema name)
  (find (string-downcase (string name)) (schema-models schema) :key #'model-name :test #'string=))

(defun schema-errors (schema)
  (let ((errors '()))
    (let ((renames (remove nil (mapcar #'model-was (schema-models schema)))))
      (dolist (was (remove-duplicates renames :test #'string= :from-end t))
        (when (> (count was renames :test #'string=) 1)
          (push (format nil "two models are renamed from ~a; only one of them can have its contents" (shown was))
                errors))))
    (dolist (model (schema-models schema))
      (let ((was (model-was model)))
        (when (and was (schema-model schema was))
          (push (format nil "model ~a is renamed from ~a, which the schema still declares"
                        (model-name model) (shown was))
                errors))))
    (dolist (hook (schema-webhooks schema))
      (dolist (name (webhook-only hook))
        (unless (schema-model schema name)
          (push (format nil "webhook ~a: only names unknown model ~a" (shown (webhook-label hook)) (shown name))
                errors)))
      (loop :with label := (shown (webhook-label hook))
            :for (model-name . names) :in (webhook-fields hook)
            :for model := (schema-model schema model-name)
            :do (if (null model)
                    (push (format nil "webhook ~a: fields names unknown model ~a" label (shown model-name)) errors)
                    (dolist (name names)
                      (let ((field (model-field model name)))
                        (cond ((null field)
                               (push (format nil "webhook ~a: fields names unknown field ~a.~a" label model-name name)
                                     errors))
                              ((field-internal-p field)
                               (push (format nil "webhook ~a: fields names ~a.~a, an internal field, which is never sent"
                                             label model-name name)
                                     errors))))))))
    (dolist (model (schema-models schema))
      (dolist (field (model-fields model))
        (case (field-type field)
          (:reference
           (let* ((target (field-option field :model))
                  (referenced (schema-model schema target)))
             (cond ((null referenced)
                    (push (format nil "~a.~a references unknown model ~a"
                                  (model-name model) (field-name field) (shown target))
                          errors))
                   ((eq (model-kind referenced) :inquiry)
                    (push (format nil "~a.~a references the inquiry model ~a, which has no published contents"
                                  (model-name model) (field-name field) (shown target))
                          errors)))))
          (:custom
           (let ((name (field-option field :custom-field)))
             (unless (schema-custom-field schema name)
               (push (format nil "~a.~a: customField names unknown custom field ~a"
                             (model-name model) (field-name field) (shown name))
                     errors))))
          (:repeater
           (dolist (name (field-option field :custom-fields))
             (unless (schema-custom-field schema name)
               (push (format nil "~a.~a: customFields names unknown custom field ~a"
                             (model-name model) (field-name field) (shown name))
                     errors)))))))
    (dolist (model (schema-models schema))
      (when (and (notany (lambda (field) (eq (field-type field) :slug)) (model-fields model))
                 (some (lambda (url) (and url (search "{CONTENT_SLUG}" url)))
                       (list (model-preview-url model) (model-public-url model))))
        (push (format nil "model ~a: a URL template fills in {CONTENT_SLUG}, and the model has no slug field"
                      (model-name model))
              errors)))
    (dolist (custom (schema-custom-fields schema))
      (dolist (field (custom-field-fields custom))
        (when (eq (field-type field) :reference)
          (let* ((target (field-option field :model))
                 (referenced (schema-model schema target)))
            (cond ((null referenced)
                   (push (format nil "custom field ~a.~a references unknown model ~a"
                                 (custom-field-name custom) (field-name field) (shown target))
                         errors))
                  ((eq (model-kind referenced) :inquiry)
                   (push (format nil "custom field ~a.~a references the inquiry model ~a, which has no published contents"
                                 (custom-field-name custom) (field-name field) (shown target))
                         errors)))))))
    (dolist (model (schema-models schema))
      (let ((label (model-label model)))
        (when label
          (let ((field (model-field model label)))
            (cond ((null field)
                   (push (format nil "model ~a: label refers to unknown field ~a" (model-name model) (shown label))
                         errors))
                  ((not (member (field-type field) '(:text :slug)))
                   (push (format nil "model ~a: label must name a text or slug field, and ~a is ~(~a~)"
                                 (model-name model) label (field-type field))
                         errors)))))))
    (nreverse errors)))

(defun check-schema (schema)
  (let ((errors (schema-errors schema)))
    (when errors
      (fail "~{~a~^; ~}" errors)))
  schema)

(defun comma-errors (where fields)
  (loop :for field :in fields
        :for comma := (find-if (lambda (option) (find #\, option)) (field-option field :options))
        :when comma
          :collect (format nil "~a: field ~a: option ~a holds a comma" where (shown (field-name field)) (shown comma))))

(defun slug-errors (model)
  (let ((slugs (count :slug (model-fields model) :key #'field-type)))
    (cond ((and (eq (model-kind model) :object) (plusp slugs))
           (list (format nil "model ~a: an object model has no slug field" (model-name model))))
          ((> slugs 1)
           (list (format nil "model ~a: a model has one slug field at most, and this one has ~a"
                         (model-name model) slugs))))))

(defun check-deployable (schema)
  (let ((errors (append (loop :for model :in (schema-models schema)
                              :append (comma-errors (format nil "model ~a" (model-name model)) (model-fields model))
                              :append (slug-errors model))
                        (loop :for custom :in (schema-custom-fields schema)
                              :append (comma-errors (format nil "custom field ~a" (custom-field-name custom))
                                                    (custom-field-fields custom))))))
    (when errors
      (fail "~{~a~^; ~}" errors)))
  schema)
