(defpackage #:koya-server/usecases/spaces
  (:use #:cl)
  (:import-from #:koya-core/schema #:slug-name-p)
  (:import-from #:koya-core/text #:text)
  (:import-from #:koya-server/domain/errors #:fail #:conflict #:invalid-input #:not-found)
  (:import-from #:koya-server/domain/key #:new-webhook-secret)
  (:import-from #:koya-server/usecases/ports/store #:with-transaction)
  (:import-from #:koya-server/usecases/ports/spaces
                #:insert-space #:delete-space #:find-space #:list-spaces)
  (:import-from #:koya-server/usecases/media #:remove-space-media)
  (:import-from #:koya-server/log #:log-info)
  (:export #:space-name
           #:create-space
           #:remove-space
           #:find-space
           #:resolve-space
           #:list-spaces))
(in-package #:koya-server/usecases/spaces)

(defun space-name (name)
  (let ((name (string-downcase (string-trim " " name))))
    (unless (slug-name-p name)
      (fail 'invalid-input (text "Space name ~s must be lowercase letters, digits and hyphens" name)))
    name))

(defun create-space (name)
  (let ((name (space-name name)))
    (with-transaction
      (when (find-space name)
        (fail 'conflict (text "Space ~a already exists" name)))
      (insert-space name (new-webhook-secret)))
    (log-info :koya.spaces "space ~a created" name)
    name))

(defun remove-space (name)
  (delete-space name)
  (log-info :koya.spaces "space ~a deleted" name)
  (remove-space-media name))

(defun resolve-space (space-name)
  (or (find-space space-name)
      (fail 'not-found (text "Space ~a does not exist" space-name))))
