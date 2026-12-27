(defpackage #:koya-server/usecases/schema
  (:use #:cl)
  (:import-from #:koya-core/schema
                #:check-schema #:check-deployable #:schema-model #:model-field #:make-model
                #:field-name #:field-option #:field-unique-p #:field-internal-p #:model-kind #:field-fields #:field-row-kind
                #:field-path-parts #:custom-field-fields #:field-key #:field-value #:name-key #:row-field-id
                #:model-statuses #:status-name #:schema-models #:model-name)
  (:import-from #:koya-core/validate #:validate-content #:validate-fields #:blank-value-p)
  (:import-from #:koya-core/data #:array-p)
  (:import-from #:koya-core/text #:text #:render)
  (:import-from #:access #:access)
  (:import-from #:koya-server/usecases/ports/contents #:space-contents #:model-contents #:update-content)
  (:import-from #:koya-server/usecases/ports/store #:with-transaction)
  (:import-from #:koya-server/usecases/ports/inquiries #:model-inquiries)
  (:import-from #:koya-server/domain/inquiry #:inquiry-id #:inquiry-status #:inquiry-data #:inquiry-label)
  (:import-from #:koya-server/domain/content
                #:content-id #:content-model #:content-published #:content-draft #:content-slugs
                #:content-published-p #:content-draft-p #:content-label)
  (:import-from #:koya-server/domain/deploy #:changes-by-served-model)
  (:import-from #:koya-server/usecases/webhooks #:notify-webhooks)
  (:import-from #:koya-core/diff #:diff-schemas #:destructive-changes-p #:tightened-change-p)
  (:import-from #:koya-server/domain/errors #:fail #:conflict #:not-found)
  (:import-from #:koya-server/usecases/ports/spaces
                #:find-space #:load-schema #:find-model #:save-schema #:space-webhook-secret #:list-spaces
                #:model-order #:set-model-order)
  (:import-from #:koya-server/usecases/settings #:totp-enabled-p)
  (:import-from #:koya-server/usecases/ports/deploys
                #:list-deploys #:count-deploys #:+deploys-kept+)
  (:import-from #:koya-server/usecases/actor #:*actor*)
  (:import-from #:koya-server/usecases/spaces #:resolve-space)
  (:import-from #:koya-server/log #:log-info)
  (:export #:spaces-with-inquiries
           #:load-schema
           #:find-model
           #:resolve-model
           #:resolve-content-model
           #:resolve-list-model
           #:resolve-object-model
           #:resolve-inquiry-model
           #:space-schema
           #:ordered-models
           #:arrange-models
           #:plan
           #:deploy
           #:replace-schema
           #:list-deploys
           #:count-deploys
           #:+deploys-kept+))
(in-package #:koya-server/usecases/schema)

(defun existing-space (name)
  (or (find-space name)
      (fail 'not-found (format nil "Space ~a does not exist; create it in the admin UI" name))))

(defun resolve-model (space-name model-name)
  (let* ((space (resolve-space space-name))
         (model (or (find-model space model-name)
                    (fail 'not-found (format nil "Model ~a does not exist" model-name)))))
    (values space model)))

(defun resolve-content-model (space-name model-name)
  (multiple-value-bind (space model) (resolve-model space-name model-name)
    (when (eq (model-kind model) :inquiry)
      (fail 'not-found (format nil "~a is an inquiry model, which has no contents" model-name)))
    (values space model)))

(defun resolve-inquiry-model (space-name model-name)
  (multiple-value-bind (space model) (resolve-model space-name model-name)
    (unless (eq (model-kind model) :inquiry)
      (fail 'not-found (format nil "~a is no inquiry model" model-name)))
    (values space model)))

(defun resolve-list-model (space-name model-name)
  (multiple-value-bind (space model) (resolve-content-model space-name model-name)
    (when (eq (model-kind model) :object)
      (fail 'not-found (format nil "~a is an object model; its content is reached through the model, not an id" model-name)))
    (values space model)))

(defun resolve-object-model (space-name model-name)
  (multiple-value-bind (space model) (resolve-content-model space-name model-name)
    (unless (eq (model-kind model) :object)
      (fail 'not-found (format nil "~a is a list model; a content of it is reached through its id" model-name)))
    (values space model)))

(defun space-schema (name)
  (load-schema (existing-space name)))

(defun ordered-models (space)
  (let* ((models (schema-models (load-schema space)))
         (placed (loop :for name :in (model-order space)
                       :for model := (find name models :key #'model-name :test #'string=)
                       :when model :collect model)))
    (append placed (remove-if (lambda (model) (member model placed)) models))))

(defun place-every-model (space)
  (set-model-order space (mapcar #'model-name (ordered-models space))))

(defun arrange-models (space-name names)
  (let ((space (resolve-space space-name)))
    (with-transaction
      (set-model-order space names)
      (place-every-model space))))

(defun made-anew-p (changes model)
  (find-if (lambda (c) (and (eq (getf c :op) :change-kind) (equal (getf c :model) model))) changes))

(defun outer-name (path)
  (values (field-path-parts path)))

(defun inner-fields (field kind)
  (if kind
      (let ((custom (field-row-kind field kind)))
        (and custom (custom-field-fields custom)))
      (field-fields field)))

(defun changed-field (schema change)
  (multiple-value-bind (outer kind inner) (field-path-parts (getf change :field))
    (let ((field (model-field (schema-model schema (getf change :model)) outer)))
      (if inner
          (find inner (inner-fields field kind) :key #'field-name :test #'string=)
          field))))

(defun inquiry-model-p (schema name)
  (let ((model (schema-model schema name)))
    (and model (eq (model-kind model) :inquiry))))

(defun stored-name (changes op model &optional field)
  (let ((rename (find-if (lambda (c) (and (eq (getf c :op) op) (equal (getf c :model) model)
                                          (or (null field) (equal (getf c :field) field))))
                         changes)))
    (if rename (getf rename :from) (or field model))))

(defun versions (content)
  (remove nil (list (and (content-published-p content) (list "published" (content-published content)))
                    (and (content-draft-p content) (list "draft" (content-draft content))))))

(defun misfit (content version field message)
  (list :id (content-id content) :field field :version version :message (render message)))

(defun gone-inside (changes model outer)
  (loop :for change :in changes
        :when (and (getf change :field) (member (getf change :op) '(:remove-field :change-field-type))
                   (equal (getf change :model) model))
          :append (multiple-value-bind (name kind inner) (field-path-parts (getf change :field))
                    (and inner (string= name outer) (list (cons kind inner))))))

(defun stored-value (data name)
  (access data (name-key name) :test #'eq))

(defun without-gone (object kind gone)
  (loop :for (key value) :on object :by #'cddr
        :unless (find-if (lambda (g) (and (equal (car g) kind) (eq (name-key (cdr g)) key))) gone)
          :append (list key value)))

(defun as-deployed (value gone)
  (cond ((null gone) value)
        ((listp value) (without-gone value nil gone))
        ((array-p value)
         (map 'vector (lambda (row)
                        (if (listp row) (without-gone row (row-field-id row) gone) row))
              value))
        (t value)))

(defun value-misfits (contents field key &optional gone)
  (let ((check (make-model "check" :list (list field))))
    (loop :for content :in contents
          :append (loop :for (version data) :in (versions content)
                        :append (multiple-value-bind (value found) (stored-value data key)
                                  (mapcar (lambda (e) (misfit content version (getf e :field) (getf e :message)))
                                          (validate-content check (and found (list (field-key field) (as-deployed value gone))))))))))

(defun object-misfits (content version check inner object path)
  (multiple-value-bind (value found) (field-value object inner)
    (mapcar (lambda (e) (misfit content version (format nil "~a.~a" path (getf e :field)) (getf e :message)))
            (validate-content check (and found (list (field-key inner) value))))))

(defun inner-misfits (contents outer kind inner key gone)
  (let ((check (make-model "check" :list (list inner))))
    (loop :for content :in contents
          :append (loop :for (version data) :in (versions content)
                        :for (value found) := (multiple-value-list (stored-value data key))
                        :for deployed := (as-deployed value gone)
                        :append (cond ((and (null kind) found (listp deployed))
                                       (object-misfits content version check inner deployed (field-name outer)))
                                      ((and kind (array-p deployed))
                                       (loop :for row :across deployed
                                             :for index :from 0
                                             :when (and (listp row) (equal (row-field-id row) kind))
                                               :append (object-misfits content version check inner row
                                                                       (format nil "~a[~a]" (field-name outer) index))))
                                      (t '()))))))

(defun unique-misfits (contents field key)
  (let ((owners (make-hash-table :test 'equal))
        (name (field-name field)))
    (dolist (content contents)
      (loop :for (version data) :in (versions content)
            :for value := (stored-value data key)
            :unless (blank-value-p value)
              :do (pushnew (content-id content) (gethash value owners) :test #'equal)))
    (loop :for content :in contents
          :append (loop :for (version data) :in (versions content)
                        :for value := (stored-value data key)
                        :when (and (not (blank-value-p value)) (rest (gethash value owners)))
                          :collect (misfit content version name "must be unique")))))

(defun labelled (misfits contents model)
  (mapcar (lambda (misfit)
            (list* :label (content-label (find (getf misfit :id) contents :key #'content-id :test #'equal) model)
                   misfit))
          misfits))

(defun status-misfits (space before schema changes change)
  (let* ((model (getf change :model))
         (stored-model (stored-name changes :rename-model model))
         (kept (mapcar #'status-name (model-statuses (schema-model schema model))))
         (renamed (loop :for c :in changes
                        :when (and (eq (getf c :op) :rename-status) (equal (getf c :model) model))
                          :collect (cons (getf c :from) (getf c :status))))
         (taken-away (set-difference (mapcar #'status-name (getf change :from))
                                     (append kept (mapcar #'car renamed))
                                     :test #'string=)))
    (loop :for inquiry :in (and taken-away (model-inquiries space stored-model))
          :for status := (inquiry-status inquiry)
          :unless (member (or (cdr (assoc status renamed :test #'string=)) status) kept :test #'string=)
            :collect (list :id (inquiry-id inquiry)
                           :label (inquiry-label inquiry (schema-model before stored-model))
                           :field "status"
                           :message (format nil "is ~s, which the model no longer has" status)))))

(defun inquiry-field-misfits (space before schema changes change)
  (let* ((model (getf change :model))
         (field (changed-field schema change))
         (stored-model (stored-name changes :rename-model model))
         (key (stored-name changes :rename-field model (field-name field))))
    (loop :for inquiry :in (model-inquiries space stored-model)
          :append (multiple-value-bind (value found) (stored-value (inquiry-data inquiry) key)
                    (mapcar (lambda (e)
                              (list :id (inquiry-id inquiry)
                                    :label (inquiry-label inquiry (schema-model before stored-model))
                                    :field (getf e :field)
                                    :message (render (getf e :message))))
                            (validate-fields (list field) (and found (list (field-key field) value)) nil))))))

(defun field-misfits (before schema changes change contents)
  (let* ((model (getf change :model))
         (outer (outer-name (getf change :field)))
         (field (model-field (schema-model schema model) outer))
         (stored-model (stored-name changes :rename-model model))
         (key (stored-name changes :rename-field model outer))
         (of-model (remove-if-not (lambda (c) (equal (content-model c) stored-model)) contents))
         (gone (gone-inside changes model outer))
         (misfits (if (nth-value 2 (field-path-parts (getf change :field)))
                      (inner-misfits of-model field (nth-value 1 (field-path-parts (getf change :field)))
                                     (changed-field schema change) key gone)
                      (append (value-misfits of-model field key gone)
                              (and (field-unique-p field) (unique-misfits of-model field key))))))
    (labelled misfits of-model (schema-model before stored-model))))

(defun inquiry-misfits (space before schema changes change)
  (cond ((eq (getf change :op) :change-statuses)
         (status-misfits space before schema changes change))
        ((and (tightened-change-p change) (field-internal-p (changed-field schema change)))
         (inquiry-field-misfits space before schema changes change))))

(defun content-misfits (before schema changes change contents)
  (when (and (not (made-anew-p changes (getf change :model)))
             (or (tightened-change-p change)
                 (and (eq (getf change :op) :add-field)
                      (field-option (changed-field schema change) :required))))
    (field-misfits before schema changes change contents)))

(defun with-misfits (space before schema changes)
  (let ((contents (space-contents space)))
    (mapcar (lambda (change)
              (let ((misfits (if (inquiry-model-p schema (getf change :model))
                                 (inquiry-misfits space before schema changes change)
                                 (content-misfits before schema changes change contents))))
                (if misfits
                    (append change (list :misfits misfits))
                    change)))
            changes)))

(defun inquiry-model-in-p (schema)
  (some (lambda (model) (eq (model-kind model) :inquiry)) (schema-models schema)))

(defun check-two-factor (schema)
  (when (and (inquiry-model-in-p schema) (not (totp-enabled-p)))
    (fail 'conflict
          (text "An inquiry model holds visitors' personal data; turn on two-factor login before deploying one")
          :code "two_factor_required")))

(defun spaces-with-inquiries ()
  (loop :for space :in (list-spaces)
        :when (inquiry-model-in-p (load-schema (getf space :name)))
          :collect (getf space :name)))

(defun plan (name schema)
  (check-deployable schema)
  (check-two-factor schema)
  (let* ((space (existing-space name))
         (before (load-schema space)))
    (with-misfits space before schema (diff-schemas before schema))))

(defun changes-of (space schema)
  (check-schema schema)
  (diff-schemas (load-schema space) schema))

(defun slug-change-p (change)
  (case (getf change :op)
    (:add-field (eq (getf change :to) :slug))
    (:remove-field (eq (getf change :from) :slug))
    (:change-field-type (or (eq (getf change :from) :slug) (eq (getf change :to) :slug)))))

(defun store-schema (space schema changes by &optional (via ""))
  (with-transaction
    (save-schema space schema changes :by by :via via)
    (when (model-order space)
      (place-every-model space))
    (let ((models (remove-duplicates (mapcar (lambda (change) (getf change :model))
                                             (remove-if-not #'slug-change-p changes))
                                     :test #'equal)))
      (when models
        (let ((stored (load-schema space)))
          (dolist (name models)
            (let ((model (schema-model stored name)))
              (when model
                (dolist (content (model-contents space name))
                  (apply #'update-content content (content-slugs model content)))))))))))

(defun replace-schema (space schema &key (by *actor*) (via ""))
  (check-two-factor schema)
  (let ((changes (changes-of space schema)))
    (store-schema space schema changes by via)
    changes))

(defun never-served-p (kept old)
  (every (lambda (model) (or (null model) (eq (model-kind model) :inquiry))) (list kept old)))

(defun notify-deploy (space before changes)
  (loop :for (model-name . model-changes) :in (changes-by-served-model changes)
        :for kept := (find-model space model-name)
        :for old := (and before (schema-model before (stored-name changes :rename-model model-name)))
        :unless (never-served-p kept old)
          :do (notify-webhooks space (or kept (schema-model before model-name)) nil :deploy
                               :changes model-changes :secret (space-webhook-secret space)
                               :covered-in (and (not kept) before))))

(defun deploy (name schema &key force)
  (check-deployable schema)
  (multiple-value-bind (space before changes)
      (with-transaction
        (check-two-factor schema)
        (let* ((space (existing-space name))
               (before (load-schema space))
               (changes (with-misfits space before schema (changes-of space schema))))
          (when (some (lambda (change) (getf change :misfits)) changes)
            (fail 'conflict "Some contents do not fit the new schema; change them before deploying it"
                  :code "contents_do_not_fit" :details changes))
          (when (and (destructive-changes-p changes) (not force))
            (fail 'conflict "Schema deploy contains destructive changes; retry with force=true"
                  :code "destructive_changes" :details changes))
          (store-schema space schema changes *actor*)
          (values space before changes)))
    (log-info :koya.schema "space ~a deployed a schema with ~a change~:p" space (length changes))
    (notify-deploy space before changes)
    changes))
