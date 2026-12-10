(defpackage #:koya-server/usecases/media
  (:use #:cl)
  (:import-from #:koya-server/domain/errors
                #:fail #:koya-error #:koya-error-message #:conflict #:rejected #:too-large)
  (:import-from #:koya-server/domain/lib/image #:sniff-image #:strip-metadata #:+image-types+)
  (:import-from #:koya-server/domain/media
                #:make-media #:media-id #:media-space #:media-filename #:media-mime #:safe-filename
                #:+max-upload-bytes+)
  (:import-from #:koya-server/usecases/ports/media
                #:insert-media #:delete-media #:find-media #:find-media-by-ids #:list-media #:count-media #:update-media
                #:write-media-file #:delete-media-file #:delete-space-media-files
                #:media-file-path #:media-file-exists-p)
  (:import-from #:koya-server/domain/references #:media-fields #:mentioned-ids #:referrers)
  (:import-from #:koya-server/usecases/ports/spaces #:load-schema)
  (:import-from #:koya-server/usecases/ports/contents #:contents-mentioning #:space-contents)
  (:import-from #:koya-server/usecases/ports/store #:with-transaction)
  (:import-from #:koya-server/domain/id #:new-id)
  (:export #:store-upload
           #:store-uploads
           #:remove-media
           #:remove-each
           #:remove-space-media
           #:find-media
           #:list-media
           #:count-media
           #:update-media
           #:media-references
           #:media-reference-counts
           #:stored-file
           #:check-media-file
           #:call-with-written-media))
(in-package #:koya-server/usecases/media)

(defun media-reference-counts (space ids)
  (let ((counts (make-hash-table :test 'equal)))
    (dolist (id ids) (setf (gethash id counts) 0))
    (when ids
      (let ((fields (media-fields (load-schema space))))
        (dolist (content (space-contents space))
          (dolist (id (mentioned-ids content fields ids))
            (incf (gethash id counts))))))
    counts))

(defun media-references (space id)
  (let* ((schema (load-schema space))
         (fields (media-fields schema)))
    (referrers schema (remove-if-not (lambda (content) (mentioned-ids content fields (list id)))
                                     (contents-mentioning space id)))))

(defun upload-limit-message ()
  (let ((mb (floor +max-upload-bytes+ (* 1024 1024))))
    (format nil "Images are limited to ~a MB each, and ~a MB per upload" mb mb)))

(defun checked-image (bytes)
  (when (zerop (length bytes)) (fail 'rejected "The uploaded file is empty" :code "empty_file"))
  (when (> (length bytes) +max-upload-bytes+)
    (fail 'too-large (upload-limit-message)))
  (multiple-value-bind (mime width height) (sniff-image bytes)
    (unless mime (fail 'rejected "Only PNG, JPEG, GIF and WebP images are accepted" :code "unsupported_type"))
    (list (strip-metadata bytes mime) mime width height)))

(defun store-image (space image &key filename alt)
  (destructuring-bind (bytes mime width height) image
    (loop :for id := (new-id)
          :when (write-media-file space id mime bytes)
            :do (let ((media nil))
                  (unwind-protect
                       (setf media (insert-media (make-media :id id :space space :filename (safe-filename filename)
                                                             :mime mime :size (length bytes) :width width :height height
                                                             :alt alt)))
                    (unless media
                      (handler-case (delete-media-file space id mime) (error () nil))))
                  (when media (return media))))))

(defun store-upload (space bytes &key filename (alt ""))
  (store-image space (checked-image bytes) :filename filename :alt alt))

(defun store-uploads (space files &key (alt ""))
  (when (> (reduce #'+ files :key (lambda (file) (length (first file)))) +max-upload-bytes+)
    (fail 'too-large (upload-limit-message)))
  (let ((images (mapcar (lambda (file) (checked-image (first file))) files))
        (stored '())
        (done nil))
    (unwind-protect
         (progn
           (loop :for file :in files
                 :for image :in images
                 :do (push (store-image space image :filename (second file) :alt alt) stored))
           (setf done t)
           (reverse stored))
      (unless done
        (dolist (media stored)
          (handler-case (remove-unused media 0) (error () nil)))))))

(defun remove-unused (media references)
  (when (plusp references)
    (fail 'conflict (format nil "~a is used by ~a content~:p; remove it from them first"
                            (media-filename media) references)
          :code "in_use"))
  (delete-media (media-space media) (media-id media))
  (delete-media-file (media-space media) (media-id media) (media-mime media)))

(defun remove-media (media)
  (with-transaction
    (remove-unused media (length (media-references (media-space media) (media-id media))))))

(defun remove-each (space ids)
  (handler-case
      (with-transaction
        (let* ((found (find-media-by-ids space ids))
               (counts (media-reference-counts space (loop :for id :being :the :hash-keys :of found :collect id)))
               (done 0) (failed 0) (message nil))
          (dolist (id ids (values done failed message))
            (handler-case
                (let ((media (gethash id found)))
                  (cond ((null media)
                         (incf failed)
                         (unless message (setf message "one was gone already")))
                        (t (remhash id found)
                           (with-transaction (remove-unused media (gethash id counts)))
                           (incf done))))
              (koya-error (e)
                (incf failed)
                (unless message (setf message (koya-error-message e))))
              (error (e)
                (incf failed)
                (unless message (setf message (princ-to-string e))))))))
    (error (e) (values 0 (length ids) (princ-to-string e)))))

(defun remove-space-media (space)
  (delete-space-media-files space))

(defun stored-file (space id extension)
  (let ((mime (car (rassoc extension +image-types+ :test #'string=))))
    (when (and mime (media-file-exists-p space id mime))
      (values (media-file-path space id mime) mime))))

(defun check-media-file (media)
  (unless (media-file-exists-p (media-space media) (media-id media) (media-mime media))
    (fail 'conflict (format nil "The file of ~a (~a) is missing from the media library"
                            (media-filename media) (media-id media)))))

(defun call-with-written-media (space function)
  (let ((written '())
        (done nil))
    (unwind-protect
         (multiple-value-prog1 (funcall function (lambda (id mime) (push (cons id mime) written)))
           (setf done t))
      (unless done
        (loop :for (id . mime) :in written
              :do (delete-media-file space id mime))))))
