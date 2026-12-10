(defpackage #:koya-server/web/admin-api/v1/<space>/media/<id>
  (:use #:cl)
  (:import-from #:koya-core/json #:jobject)
  (:import-from #:koya-server/web/lib/http #:path-param #:read-json-body #:body-field #:fail-api)
  (:import-from #:koya-server/web/lib/presenters #:media->jobject)
  (:import-from #:koya-server/usecases/media
                #:remove-media #:find-media #:update-media #:media-references)
  (:import-from #:koya-server/domain/media #:media-space #:media-id)
  (:import-from #:koya-server/usecases/spaces #:resolve-space)
  (:export #:@get #:@patch #:@delete))
(in-package #:koya-server/web/admin-api/v1/<space>/media/<id>)

(defun require-media (params)
  (let ((space (resolve-space (path-param params :space))))
    (or (find-media space (path-param params :id))
        (fail-api 404 "not_found" "Media does not exist"))))

(defun with-references (media)
  (let ((obj (media->jobject media)))
    (setf (gethash "references" obj) (length (media-references (media-space media)
                                                               (media-id media))))
    obj))

(defun @get (params)
  (read-json-body)
  (with-references (require-media params)))

(defun @patch (params)
  (let ((media (require-media params))
        (alt (body-field (read-json-body "alt") "alt")))
    (unless (stringp alt) (fail-api 400 "bad_request" "\"alt\" must be a string"))
    (media->jobject (update-media (media-space media)
                                  (media-id media) :alt alt))))

(defun @delete (params)
  (read-json-body)
  (let ((media (require-media params)))
    (remove-media media)
    (jobject "deleted" t)))
