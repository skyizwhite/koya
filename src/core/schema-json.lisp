(defpackage #:koya-core/schema-json
  (:use #:cl)
  (:import-from #:koya-core/case
                #:camel-key)
  (:import-from #:koya-core/json
                #:jobject
                #:jget
                #:jkeys
                #:json-null-p)
  (:import-from #:koya-core/data #:array-p)
  (:import-from #:koya-core/schema
                #:+schema-version+ #:*field-types* #:field-type-options #:+option-keys+ #:schema-error #:shown
                #:field-name #:field-type #:field-options #:make-field
                #:custom-field-name #:custom-field-fields #:make-custom-field
                #:webhook-label #:webhook-url #:webhook-only #:webhook-on #:webhook-fields #:make-webhook
                #:model-name #:model-kind #:model-fields #:model-preview-url #:model-public-url
                #:model-label #:model-history-p #:model-was #:make-model
                #:model-statuses #:status-name #:status-archived-p #:status-was
                #:schema-webhooks #:schema-custom-fields #:schema-models #:make-schema #:check-schema)
  (:import-from #:koya-core/diff
                #:change-path #:destructive-change-p #:format-change)
  (:export #:schema->jobject
           #:jobject->schema
           #:model->jobject
           #:jobject->model
           #:custom-field->jobject
           #:jobject->custom-field
           #:webhook->jobject
           #:jobject->webhook
           #:forget-slug-options
           #:change->jobject))
(in-package #:koya-core/schema-json)

(defun fail (fmt &rest args)
  (error 'schema-error :message (apply #'format nil fmt args)))

(defun option->jvalue (key value)
  (case key
    ((:options :custom-fields) (coerce value 'vector))
    (t value)))

(defun field->jobject (field)
  (let ((obj (jobject "name" (field-name field)
                      "type" (string-downcase (symbol-name (field-type field))))))
    (let ((pairs (loop :for (k v) :on (field-options field) :by #'cddr :collect (cons k v))))
      (loop :for (k . v) :in (sort pairs #'string< :key (lambda (pair) (camel-key (car pair))))
            :do (setf (gethash (camel-key k) obj) (option->jvalue k v))))
    obj))

(defun webhook->jobject (webhook)
  (let ((obj (jobject "label" (webhook-label webhook)
                      "url" (webhook-url webhook))))
    (when (webhook-only webhook)
      (setf (gethash "only" obj) (coerce (webhook-only webhook) 'vector)))
    (when (webhook-on webhook)
      (setf (gethash "on" obj) (coerce (webhook-on webhook) 'vector)))
    (when (webhook-fields webhook)
      (let ((fields (jobject)))
        (loop :for (model . names) :in (webhook-fields webhook)
              :do (setf (gethash model fields) (coerce names 'vector)))
        (setf (gethash "fields" obj) fields)))
    obj))

(defun json-literal-p (value)
  (or (eq value t) (null value) (json-null-p value)))

(defun refuse-literal-names (value what)
  (if (array-p value)
      (let ((at (position-if #'json-literal-p value)))
        (when at (fail "~a holds ~a" what (shown (aref value at)))))
      (when (json-literal-p value) (fail "~a is ~a" what (shown value)))))

(defun refuse-unknown-keys (strict obj known what)
  (dolist (key (and strict (jkeys obj)))
    (unless (member key known :test #'string=)
      (fail "~a has unknown key ~a" what (shown key)))))

(defun jvalue->webhook-fields (value label)
  (when (json-literal-p value) (fail "webhook ~a: fields is ~a" label (shown value)))
  (unless (hash-table-p value)
    (fail "webhook ~a: fields must list models, each with its fields, got ~a" label (shown value)))
  (loop :for model :in (jkeys value)
        :for names := (jget value model)
        :do (refuse-literal-names names (format nil "webhook ~a: fields of ~a" label model))
        :collect (cons model (if (array-p names) (coerce names 'list) (list names)))))

(defun jobject->webhook (obj &key strict)
  (unless (hash-table-p obj) (fail "each webhook must be an object"))
  (multiple-value-bind (label labelled) (jget obj "label")
    (let* ((url (jget obj "url")) (only (jget obj "only")) (on (jget obj "on")) (name (if labelled label url)))
      (unless (nth-value 1 (jget obj "url"))
        (if labelled (fail "webhook ~a: url is missing" (shown label)) (fail "a webhook's url is missing")))
      (unless (or labelled (and (stringp url) (plusp (length url))))
        (fail "a webhook's url must be a non-empty string, got ~a" (shown url)))
      (when (nth-value 1 (jget obj "only")) (refuse-literal-names only (format nil "webhook ~a: only" (shown name))))
      (when (nth-value 1 (jget obj "on")) (refuse-literal-names on (format nil "webhook ~a: on" (shown name))))
      (refuse-unknown-keys strict obj '("label" "url" "only" "on" "fields") (format nil "webhook ~a" (shown name)))
      (make-webhook name url :only (if (array-p only) (coerce only 'list) only)
                             :on (if (array-p on) (coerce on 'list) on)
                             :fields (and (nth-value 1 (jget obj "fields"))
                                          (jvalue->webhook-fields (jget obj "fields") (shown name)))))))

(defun model->jobject (model)
  (let ((obj (jobject "name" (model-name model)
                      "kind" (string-downcase (symbol-name (model-kind model)))
                      "fields" (map 'vector #'field->jobject (model-fields model)))))
    (when (model-preview-url model) (setf (gethash "previewUrl" obj) (model-preview-url model)))
    (when (model-public-url model) (setf (gethash "publicUrl" obj) (model-public-url model)))
    (when (model-label model) (setf (gethash "label" obj) (model-label model)))
    (when (model-history-p model) (setf (gethash "history" obj) t))
    (when (model-was model) (setf (gethash "was" obj) (model-was model)))
    (when (model-statuses model)
      (setf (gethash "statuses" obj) (map 'vector #'status->jobject (model-statuses model))))
    obj))

(defun status->jobject (status)
  (let ((obj (jobject "name" (status-name status))))
    (when (status-archived-p status) (setf (gethash "archived" obj) t))
    (when (status-was status) (setf (gethash "was" obj) (status-was status)))
    obj))

(defun jobject->status (obj model-name &key strict)
  (unless (hash-table-p obj) (fail "model ~a: each status must be an object" (shown model-name)))
  (let ((name (jget obj "name")))
    (refuse-unknown-keys strict obj '("name" "archived" "was")
                         (format nil "model ~a: status ~a" (shown model-name) (shown name)))
    (dolist (key '("archived" "was"))
      (when (json-null-p (jget obj key))
        (fail "model ~a: status ~a: ~a is null" (shown model-name) (shown name) key)))
    (append (list name)
            (and (jget obj "archived") (list :archived (jget obj "archived")))
            (and (jget obj "was") (list :was (jget obj "was"))))))

(defun custom-field->jobject (custom)
  (jobject "name" (custom-field-name custom)
           "fields" (map 'vector #'field->jobject (custom-field-fields custom))))

(defun schema->jobject (schema)
  (let ((obj (jobject "koyaSchema" +schema-version+
                      "webhooks" (map 'vector #'webhook->jobject (schema-webhooks schema))
                      "models" (map 'vector #'model->jobject (schema-models schema)))))
    (when (schema-custom-fields schema)
      (setf (gethash "customFields" obj) (map 'vector #'custom-field->jobject (schema-custom-fields schema))))
    obj))

(defun jvalue->option (key value)
  (case key
    ((:options :custom-fields) (if (array-p value) (coerce value 'list) value))
    (t value)))

(defun find-keyword (string candidates)
  (and (stringp string)
       (find string candidates :key (lambda (k) (string-downcase (symbol-name k))) :test #'string=)))

(defun jobject->field (obj &key strict)
  (unless (hash-table-p obj) (fail "each field must be an object"))
  (let* ((name (jget obj "name"))
         (type-string (jget obj "type"))
         (type (find-keyword type-string (mapcar #'car *field-types*)))
         (options '()))
    (unless (stringp name) (fail "field without a name"))
    (unless type (fail "field ~a has unknown type ~a" (shown name) (shown type-string)))
    (dolist (key (jkeys obj))
      (unless (member key '("name" "type") :test #'string=)
        (let ((k (find key +option-keys+ :key #'camel-key :test #'string=))
              (value (gethash key obj)))
          (when (and strict (not k)) (fail "field ~a has unknown option ~a" (shown name) (shown key)))
          (when k
            (when (json-null-p value) (fail "field ~a: option ~a is null" (shown name) key))
            (when (and (member k '(:options :custom-fields)) (member k (field-type-options type)) (not (array-p value)))
              (fail "field ~a: option ~a must be an array, got ~a" (shown name) key (shown value)))
            (when (and (member k '(:model :custom-field :custom-fields :options :was)) (member k (field-type-options type)))
              (refuse-literal-names value (format nil "field ~a: option ~a" (shown name) key)))
            (setf options (append options (list k (jvalue->option k value))))))))
    (apply #'make-field name type options)))

(defun jobject->custom-field (obj &key strict)
  (unless (hash-table-p obj) (fail "each custom field must be an object"))
  (let ((name (jget obj "name"))
        (fields (jget obj "fields")))
    (unless (stringp name) (fail "custom field without a name"))
    (unless (array-p fields) (fail "custom field ~a: fields must be an array" (shown name)))
    (refuse-unknown-keys strict obj '("name" "fields") (format nil "custom field ~a" (shown name)))
    (make-custom-field name (map 'list (lambda (f) (jobject->field f :strict strict)) fields))))

(defun forget-slug-options (obj)
  (let ((fields (and (hash-table-p obj) (jget obj "fields")))
        (forgot nil))
    (when (array-p fields)
      (loop :for field :across fields
            :when (and (hash-table-p field) (equal (jget field "type") "slug"))
              :do (let ((from (remhash "from" field))
                        (unique (remhash "unique" field)))
                    (when (or from unique) (setf forgot t)))))
    forgot))

(defun model-value (obj name key)
  (multiple-value-bind (value given) (jget obj key)
    (when (json-null-p value) (fail "model ~a: ~a is null" (shown name) key))
    (when (and given (member key '("label" "was") :test #'string=))
      (refuse-literal-names value (format nil "model ~a: ~a" (shown name) key)))
    value))

(defun jobject->model (obj &key strict)
  (unless (hash-table-p obj) (fail "each model must be an object"))
  (let ((name (jget obj "name"))
        (kind (find-keyword (jget obj "kind") '(:list :object :inquiry)))
        (fields (jget obj "fields"))
        (statuses (model-value obj (jget obj "name") "statuses")))
    (unless (stringp name) (fail "model without a name"))
    (unless kind (fail "model ~a: kind must be \"list\", \"object\" or \"inquiry\"" (shown name)))
    (unless (or (null fields) (array-p fields)) (fail "model ~a: fields must be an array" (shown name)))
    (unless (or (null statuses) (array-p statuses)) (fail "model ~a: statuses must be an array" (shown name)))
    (refuse-unknown-keys strict obj '("name" "kind" "fields" "previewUrl" "publicUrl" "label" "history" "was" "statuses")
                         (format nil "model ~a" (shown name)))
    (apply #'make-model name kind
           (map 'list (lambda (f) (jobject->field f :strict strict)) (or fields #()))
           :preview-url (model-value obj name "previewUrl")
           :public-url (model-value obj name "publicUrl")
           :label (model-value obj name "label")
           :history (model-value obj name "history")
           :was (model-value obj name "was")
           (and (nth-value 1 (jget obj "statuses"))
                (list :statuses (map 'list (lambda (status) (jobject->status status name :strict strict)) statuses))))))

(defun jobject->schema (obj &key strict)
  (unless (hash-table-p obj) (fail "schema must be a JSON object"))
  (multiple-value-bind (version given) (jget obj "koyaSchema")
    (unless given
      (fail "koyaSchema is missing (expected ~a)" +schema-version+))
    (unless (eql version +schema-version+)
      (fail "unsupported koyaSchema version ~a (expected ~a)" (shown version) +schema-version+)))
  (let ((webhooks (jget obj "webhooks"))
        (custom-fields (jget obj "customFields"))
        (models (jget obj "models")))
    (unless (or (null webhooks) (array-p webhooks)) (fail "webhooks must be an array"))
    (unless (or (null custom-fields) (array-p custom-fields)) (fail "customFields must be an array"))
    (unless (or (null models) (array-p models)) (fail "models must be an array"))
    (refuse-unknown-keys strict obj '("koyaSchema" "webhooks" "customFields" "models") "schema")
    (flet ((read-each (reader objects)
             (map 'list (lambda (o) (funcall reader o :strict strict)) (or objects #()))))
      (check-schema (make-schema :webhooks (read-each #'jobject->webhook webhooks)
                                 :custom-fields (read-each #'jobject->custom-field custom-fields)
                                 :models (read-each #'jobject->model models))))))

(defun misfit->jobject (misfit)
  (let ((obj (jobject "id" (getf misfit :id)
                      "label" (getf misfit :label)
                      "field" (getf misfit :field))))
    (when (getf misfit :version) (setf (gethash "version" obj) (getf misfit :version)))
    (setf (gethash "message" obj) (getf misfit :message))
    obj))

(defun change->jobject (change)
  (let ((object (jobject "op" (string-downcase (substitute #\_ #\- (symbol-name (getf change :op))))
                         "path" (change-path change)
                         "destructive" (destructive-change-p change)
                         "description" (string-trim " " (format-change change)))))
    (when (getf change :misfits)
      (setf (gethash "misfits" object) (map 'vector #'misfit->jobject (getf change :misfits))))
    object))
