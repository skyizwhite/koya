(defpackage #:koya-server/web/admin-api/v1/<space>/keys/index
  (:use #:cl)
  (:import-from #:koya-core/json #:jobject)
  (:import-from #:koya-server/web/lib/http #:path-param #:read-json-body #:body-field #:set-response-status #:fail-api)
  (:import-from #:koya-server/usecases/keys
                #:space-webhook-secret #:create-delivery-key #:list-delivery-keys)
  (:import-from #:koya-server/domain/key #:key-id #:key-label #:key-created-at)
  (:import-from #:koya-server/usecases/spaces #:resolve-space)
  (:export #:@get #:@post))
(in-package #:koya-server/web/admin-api/v1/<space>/keys/index)

(defun key->jobject (key)
  (jobject "id" (key-id key) "label" (key-label key) "createdAt" (key-created-at key)))

(defun @get (params)
  (read-json-body)
  (let ((space (resolve-space (path-param params :space))))
    (jobject "keys" (map 'vector #'key->jobject (list-delivery-keys space))
             "webhookSecret" (space-webhook-secret space))))

(defun @post (params)
  (let ((space (resolve-space (path-param params :space)))
        (label (body-field (read-json-body "label") "label" "")))
    (unless (stringp label) (fail-api 400 "bad_request" "\"label\" must be a string"))
    (multiple-value-bind (key id) (create-delivery-key space :label label)
      (set-response-status 201)
      (jobject "id" id "label" label "key" key))))
