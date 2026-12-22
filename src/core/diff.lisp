(defpackage #:koya-core/diff
  (:use #:cl)
  (:import-from #:koya-core/schema
                #:schema-webhooks #:schema-models #:schema-custom-fields #:field-fields
                #:custom-field-name #:custom-field-fields #:field-row-kinds #:field-row-kind
                #:model-name #:model-kind #:model-fields #:model-options #:model-was
                #:model-statuses #:status-name #:status-archived-p #:status-was
                #:field-name #:field-type #:field-options #:field-was #:field-internal-p
                #:forget-rename)
  (:import-from #:koya-core/case
                #:camel-key)
  (:export #:diff-schemas
           #:content-changes
           #:destructive-change-p
           #:dropped-custom-fields
           #:dropped-history-p
           #:destructive-changes-p
           #:tightened-change-p
           #:format-change
           #:change-path))
(in-package #:koya-core/diff)

(defparameter *destructive-ops* '(:remove-model :remove-field :change-kind :change-field-type))

(defun options-tightened-p (from to)
  (flet ((f (k) (getf from k)) (n (k) (getf to k)))
    (or (and (not (f :required)) (n :required))
        (and (not (f :unique)) (n :unique))
        (and (not (f :integer)) (n :integer))
        (not (eq (and (f :many) t) (and (n :many) t)))
        (and (n :max-length) (or (null (f :max-length)) (< (n :max-length) (f :max-length))))
        (and (n :pattern) (not (equal (n :pattern) (f :pattern))))
        (and (n :min) (or (null (f :min)) (> (n :min) (f :min))))
        (and (n :max) (or (null (f :max)) (< (n :max) (f :max))))
        (and (f :options) (set-difference (f :options) (n :options) :test #'equal) t))))

(defun dropped-custom-fields (change)
  (and (eq (getf change :op) :change-field-options)
       (set-difference (getf (getf change :from) :custom-fields) (getf (getf change :to) :custom-fields)
                       :test #'equal)))

(defun dropped-history-p (change)
  (and (eq (getf change :op) :change-model-options)
       (getf (getf change :from) :history)
       (not (getf (getf change :to) :history))))

(defun destructive-change-p (change)
  (or (and (member (getf change :op) *destructive-ops*) t)
      (and (dropped-custom-fields change) t)
      (dropped-history-p change)))

(defun tightened-change-p (change)
  (and (eq (getf change :op) :change-field-options)
       (or (options-tightened-p (getf change :from) (getf change :to))
           (and (dropped-custom-fields change) t))))

(defun destructive-changes-p (changes)
  (some #'destructive-change-p changes))

(defun by-name (items key)
  (mapcar (lambda (item) (cons (funcall key item) item)) items))

(defun diff-named (old new key add-fn remove-fn both-fn)
  (let ((olds (by-name old key))
        (news (by-name new key))
        (changes '()))
    (loop :for (name . item) :in olds
          :unless (assoc name news :test #'string=)
            :do (setf changes (append changes (funcall remove-fn item))))
    (loop :for (name . item) :in news
          :for old-item = (cdr (assoc name olds :test #'string=))
          :do (setf changes (append changes (if old-item (funcall both-fn old-item item) (funcall add-fn item)))))
    changes))

(defun plist-equal (a b)
  (and (= (length a) (length b))
       (loop :for (k v) :on a :by #'cddr
             :always (equal v (getf b k '%missing)))))

(defun rename-pairs (old new key was)
  (loop :for item :in new
        :for was-name = (funcall was item)
        :for match = (and was-name
                          (null (find was-name new :key key :test #'string=))
                          (null (find (funcall key item) old :key key :test #'string=))
                          (find was-name old :key key :test #'string=))
        :when match :collect (cons match item)))

(defun without-renamed (items pairs pick)
  (remove-if (lambda (item) (find item pairs :key pick)) items))

(defun field-target (field)
  (case (field-type field)
    (:reference (getf (field-options field) :model))
    (:custom (getf (field-options field) :custom-field))))

(defun renamed-target (field renames)
  (let ((target (field-target field)))
    (if (eq (field-type field) :reference)
        (or (cdr (assoc target renames :test #'equal)) target)
        target)))

(defun inner-changes (model outer old new renames)
  (flet ((path (field) (format nil "~a.~a" outer (field-name field))))
    (diff-named
     old new #'field-name
     (lambda (f) (list (list :op :add-field :model model :field (path f) :to (field-type f))))
     (lambda (f) (list (list :op :remove-field :model model :field (path f) :from (field-type f))))
     (lambda (o n)
       (mapcar (lambda (change) (list* :op (getf change :op) :model model :field (path n) (nthcdr 6 change)))
               (field-changes model o n renames))))))

(defun field-changes (model old new renames)
  (let ((from (forget-rename (field-options old)))
        (to (forget-rename (field-options new))))
    (cond ((not (eq (field-internal-p old) (field-internal-p new)))
           (list (list :op :remove-field :model model :field (field-name new) :from (field-type old))
                 (list :op :add-field :model model :field (field-name new) :to (field-type new))))
          ((or (not (eq (field-type old) (field-type new)))
               (not (equal (renamed-target old renames) (field-target new))))
           (list (list :op :change-field-type :model model :field (field-name new)
                       :from (field-type old) :to (field-type new)
                       :from-target (field-target old) :to-target (field-target new))))
          (t
           (append (unless (plist-equal from to)
                     (list (list :op :change-field-options :model model :field (field-name new)
                                 :from from :to to)))
                   (case (field-type new)
                     (:custom
                      (inner-changes model (field-name new) (field-fields old) (field-fields new) renames))
                     (:repeater
                      (loop :for kind :in (field-row-kinds new)
                            :for before := (field-row-kind old (custom-field-name kind))
                            :when before
                              :append (inner-changes model (format nil "~a[~a]" (field-name new) (custom-field-name kind))
                                                     (custom-field-fields before) (custom-field-fields kind) renames)))))))))

(defun diff-fields (model old new renames)
  (let ((pairs (rename-pairs old new #'field-name #'field-was)))
    (append
     (loop :for (o . n) :in pairs
           :append (cons (list :op :rename-field :model model :field (field-name n) :from (field-name o))
                         (field-changes model o n renames)))
     (diff-named
      (without-renamed old pairs #'car) (without-renamed new pairs #'cdr) #'field-name
      (lambda (f) (list (list :op :add-field :model model :field (field-name f) :to (field-type f))))
      (lambda (f) (list (list :op :remove-field :model model :field (field-name f) :from (field-type f))))
      (lambda (o n) (field-changes model o n renames))))))

(defun status-changes (model old new)
  (let ((pairs (rename-pairs old new #'status-name #'status-was))
        (from (mapcar #'forget-rename old))
        (to (mapcar #'forget-rename new)))
    (append (loop :for (o . n) :in pairs
                  :collect (list :op :rename-status :model model :status (status-name n) :from (status-name o)))
            (unless (and (= (length from) (length to)) (every #'plist-equal from to))
              (list (list :op :change-statuses :model model :from from :to to))))))

(defun model-changes (old new renames)
  (let ((from (forget-rename (model-options old)))
        (to (forget-rename (model-options new))))
    (append (if (eq (model-kind old) (model-kind new))
                (status-changes (model-name new) (model-statuses old) (model-statuses new))
                (list (list :op :change-kind :model (model-name new)
                            :from (model-kind old) :to (model-kind new))))
            (unless (plist-equal from to)
              (list (list :op :change-model-options :model (model-name new) :from from :to to)))
            (diff-fields (model-name new) (model-fields old) (model-fields new) renames))))

(defun diff-models (old new)
  (let* ((pairs (rename-pairs old new #'model-name #'model-was))
         (renames (mapcar (lambda (pair) (cons (model-name (car pair)) (model-name (cdr pair)))) pairs)))
    (append
     (loop :for (o . n) :in pairs
           :append (cons (list :op :rename-model :model (model-name n) :from (model-name o))
                         (model-changes o n renames)))
     (diff-named
      (without-renamed old pairs #'car) (without-renamed new pairs #'cdr) #'model-name
      (lambda (m) (cons (list :op :add-model :model (model-name m) :to (model-kind m))
                        (diff-fields (model-name m) nil (model-fields m) renames)))
      (lambda (m) (list (list :op :remove-model :model (model-name m))))
      (lambda (o n) (model-changes o n renames))))))

(defun fields-equal (a b)
  (and (= (length a) (length b))
       (every (lambda (x y)
                (and (string= (field-name x) (field-name y))
                     (eq (field-type x) (field-type y))
                     (plist-equal (field-options x) (field-options y))))
              a b)))

(defun custom-fields-equal (a b)
  (and (= (length a) (length b))
       (every (lambda (x y)
                (and (string= (custom-field-name x) (custom-field-name y))
                     (fields-equal (custom-field-fields x) (custom-field-fields y))))
              a b)))

(defun diff-schemas (old new)
  (append (unless (equal (and old (schema-webhooks old)) (schema-webhooks new))
            (list (list :op :change-webhooks
                        :from (and old (schema-webhooks old)) :to (schema-webhooks new))))
          (unless (custom-fields-equal (and old (schema-custom-fields old)) (schema-custom-fields new))
            (list (list :op :change-custom-fields)))
          (diff-models (and old (schema-models old)) (schema-models new))))

(defun content-options (options)
  (loop :for (key value) :on options :by #'cddr
        :unless (member key '(:help :default))
          :append (list key (if (member key '(:options :custom-fields)) (sort (copy-list value) #'string<) value))))

(defun content-change-p (change)
  (case (getf change :op)
    ((:change-webhooks :change-custom-fields :change-model-options) nil)
    (:change-field-options (not (plist-equal (content-options (getf change :from))
                                             (content-options (getf change :to)))))
    (t t)))

(defun content-changes (old new)
  (remove-if-not #'content-change-p (diff-schemas old new)))

(defparameter +absent+ '%missing)

(defun option-value (value)
  (cond ((eq value +absent+) "none")
        ((eq value t) "true")
        ((null value) "false")
        ((and (consp value) (every #'stringp value)) (format nil "~{~s~^, ~}" value))
        (t (princ-to-string value))))

(defun option-differences (from to)
  (let ((keys (sort (remove-duplicates
                     (append (loop :for (k nil) :on from :by #'cddr :collect k)
                             (loop :for (k nil) :on to :by #'cddr :collect k)))
                    #'string< :key #'camel-key)))
    (loop :for key :in keys
          :for was := (getf from key +absent+)
          :for now := (getf to key +absent+)
          :unless (equal was now)
            :collect (format nil "~a ~a -> ~a" (camel-key key) (option-value was) (option-value now)))))

(defun options-detail (change label)
  (let ((differences (option-differences (getf change :from) (getf change :to))))
    (if differences
        (format nil "~a (~{~a~^, ~})" label differences)
        label)))

(defun change-path (change)
  (format nil "~@[~a~]~@[.~a~]"
          (or (getf change :model) (if (eq (getf change :op) :change-custom-fields) "customFields" "webhooks"))
          (if (member (getf change :op) '(:rename-status :change-statuses))
              "statuses"
              (getf change :field))))

(defun statuses-text (statuses)
  (format nil "~:[none~;~:*~{~a~^, ~}~]"
          (mapcar (lambda (status)
                    (format nil "~s~:[~; (archived)~]" (status-name status) (status-archived-p status)))
                  statuses)))

(defun misfit-note (change)
  (let ((ids (remove-duplicates (mapcar (lambda (m) (getf m :id)) (getf change :misfits)) :test #'equal)))
    (and ids (if (not (getf (first (getf change :misfits)) :version))
                 (format nil "~a inquir~:@p ~:*~[~;does~:;do~] not fit" (length ids))
                 (format nil "~a content~:p ~:*~[~;does~:;do~] not fit" (length ids))))))

(defun format-change (change)
  (let ((op (getf change :op)))
    (format nil "~:[ ~;!~] ~a ~a~@[ (~(~a~))~]~@[ ~a~]~@[, ~a~]"
            (destructive-change-p change)
            (case op
              ((:add-model :add-field) "+")
              ((:remove-model :remove-field) "-")
              (t "~"))
            (change-path change)
            (case op
              ((:add-model :add-field) (getf change :to))
              ((:remove-field) (getf change :from))
              (t nil))
            (case op
              ((:rename-model :rename-field)
               (format nil "renamed from ~a" (getf change :from)))
              (:rename-status
               (format nil "~s renamed from ~s" (getf change :status) (getf change :from)))
              (:change-statuses
               (format nil "~a -> ~a" (statuses-text (getf change :from)) (statuses-text (getf change :to))))
              (:change-kind
               (format nil "~(~a~) -> ~(~a~), its contents are deleted" (getf change :from) (getf change :to)))
              (:change-field-type
               (format nil "~(~a~)~@[ to ~a~] -> ~(~a~)~@[ to ~a~]"
                       (getf change :from) (getf change :from-target)
                       (getf change :to) (getf change :to-target)))
              (:change-field-options
               (options-detail change (if (tightened-change-p change) "options tightened" "options changed")))
              (:change-model-options
               (format nil "~a~:[~;, its history is deleted~]"
                       (options-detail change "options changed") (dropped-history-p change)))
              ((:change-webhooks :change-custom-fields) "changed")
              (t nil))
            (misfit-note change))))
