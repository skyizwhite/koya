(defpackage #:koya-server/usecases/duplicate
  (:use #:cl)
  (:import-from #:koya-server/domain/errors #:fail #:conflict)
  (:import-from #:koya-server/domain/key #:new-webhook-secret)
  (:import-from #:koya-server/domain/deploy #:duplicated-from)
  (:import-from #:koya-server/domain/content
                #:make-content #:content-id #:content-model #:content-status
                #:content-published #:content-draft #:content-draft-key
                #:content-created-at #:content-updated-at #:content-published-at #:content-revised-at
                #:content-slugs #:new-draft-key)
  (:import-from #:koya-server/domain/revision
                #:revision-event #:revision-data #:revision-by #:revision-created-at)
  (:import-from #:koya-server/domain/media
                #:make-media #:media-id #:media-space #:media-filename #:media-mime #:media-size
                #:media-width #:media-height #:media-alt #:media-created-at)
  (:import-from #:koya-server/domain/references #:media-mover)
  (:import-from #:koya-core/schema #:schema-model #:model-history-p)
  (:import-from #:koya-core/diff #:content-changes)
  (:import-from #:koya-server/usecases/ports/store #:with-transaction)
  (:import-from #:koya-server/usecases/ports/spaces
                #:find-space #:insert-space #:load-schema #:space-origin #:set-space-origin)
  (:import-from #:koya-server/usecases/ports/contents
                #:space-contents #:insert-content #:delete-content #:content-history #:record-revision)
  (:import-from #:koya-server/usecases/ports/media
                #:space-media #:insert-media #:delete-media #:media-file-exists-p #:copy-media-file
                #:delete-media-file)
  (:import-from #:koya-server/usecases/spaces #:space-name #:resolve-space)
  (:import-from #:koya-server/usecases/schema #:replace-schema)
  (:import-from #:koya-server/log #:log-info)
  (:export #:duplicate-space
           #:sync-space
           #:space-sync))
(in-package #:koya-server/usecases/duplicate)

(defun check-free (name)
  (when (find-space name)
    (fail 'conflict (format nil "Space ~a already exists" name))))

(defun copied-media (media space)
  (unless (media-file-exists-p (media-space media) (media-id media) (media-mime media))
    (fail 'conflict (format nil "The file of ~a (~a) is missing from the media library"
                            (media-filename media) (media-id media))))
  (values (make-media :id (media-id media) :space space :filename (media-filename media) :mime (media-mime media)
                      :size (media-size media) :width (media-width media) :height (media-height media)
                      :alt (media-alt media) :created-at (media-created-at media))
          (copy-media-file (media-space media) (media-id media) (media-mime media) space (media-id media))))

(defun call-with-copied-media (source space function)
  (let ((moves '())
        (written '())
        (done nil))
    (unwind-protect
         (progn
           (dolist (media (space-media source))
             (multiple-value-bind (copy new) (copied-media media space)
               (push (cons media copy) moves)
               (when new (push copy written))))
           (multiple-value-prog1 (funcall function (reverse moves))
             (setf done t)))
      (unless done
        (dolist (m written)
          (delete-media-file space (media-id m) (media-mime m)))))))

(defun copied-content (content space model move)
  (make-content :id (content-id content) :space space :model (content-model content)
                :status (content-status content)
                :published (funcall move model (content-published content))
                :draft (funcall move model (content-draft content))
                :draft-key (and (content-draft-key content) (new-draft-key))
                :created-at (content-created-at content) :updated-at (content-updated-at content)
                :published-at (content-published-at content) :revised-at (content-revised-at content)))

(defun check-media-unchanged (source moves)
  (unless (equal (sort (mapcar #'media-id (space-media source)) #'string<)
                 (sort (mapcar (lambda (move) (media-id (car move))) moves) #'string<))
    (fail 'conflict (format nil "The media of ~a changed while they were copied; try again" source))))

(defun copy-contents (source space schema moves)
  (check-media-unchanged source moves)
  (let ((move (media-mover source space)))
    (loop :for (nil . m) :in moves
          :do (insert-media space (media-id m) :filename (media-filename m) :mime (media-mime m)
                                               :size (media-size m) :width (media-width m) :height (media-height m)
                                               :alt (media-alt m) :created-at (media-created-at m)))
    (dolist (content (space-contents source))
      (let* ((model (schema-model schema (content-model content)))
             (copy (copied-content content space model move)))
        (apply #'insert-content copy (content-slugs model copy))
        (when (model-history-p model)
          (dolist (r (content-history source (content-id content)))
            (record-revision space (content-id content) (revision-event r) (funcall move model (revision-data r))
                             :by (revision-by r) :created-at (revision-created-at r))))))))

(defun duplicate-space (source name &key sync)
  (let ((space (space-name name)))
    (resolve-space source)
    (check-free space)
    (call-with-copied-media
     source space
     (lambda (moves)
       (with-transaction
         (resolve-space source)
         (check-free space)
         (let ((schema (load-schema source)))
           (insert-space space (new-webhook-secret))
           (replace-schema space schema :via (duplicated-from source))
           (when sync (set-space-origin space source))
           (copy-contents source space schema moves)))))
    (log-info :koya.spaces "space ~a duplicated as ~a~:[~; to sync from it~]" source space sync)
    space))

(defun space-sync (space)
  (let ((origin (space-origin space)))
    (and origin
         (list :origin origin :changes (content-changes (load-schema space) (load-schema origin))))))

(defun syncable-origin (space)
  (let ((sync (or (space-sync space)
                  (fail 'conflict (format nil "Space ~a has no origin to sync from" space)))))
    (when (getf sync :changes)
      (fail 'conflict (format nil "The models of ~a and ~a differ; deploy the same models to both to sync"
                              space (getf sync :origin))))
    (getf sync :origin)))

(defun clear-contents (space)
  (dolist (content (space-contents space))
    (delete-content space (content-id content)))
  (let ((media (space-media space)))
    (dolist (m media) (delete-media space (media-id m)))
    media))

(defun sync-space (space)
  (resolve-space space)
  (let* ((origin (syncable-origin space))
         (gone (call-with-copied-media
                origin space
                (lambda (moves)
                  (with-transaction
                    (syncable-origin space)
                    (let ((cleared (clear-contents space)))
                      (copy-contents origin space (load-schema space) moves)
                      (remove-if (lambda (m) (find (media-id m) moves :key (lambda (move) (media-id (car move)))
                                                                      :test #'string=))
                                 cleared)))))))
    (dolist (m gone)
      (delete-media-file space (media-id m) (media-mime m)))
    (log-info :koya.spaces "space ~a synced from ~a" space origin)
    origin))
