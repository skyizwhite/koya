(defpackage #:koya-server/web/admin-api/v1/<space>/objects/<model>/draft-key
  (:use #:cl)
  (:import-from #:koya-server/web/lib/http #:read-json-body)
  (:import-from #:koya-core/json #:jobject)
  (:import-from #:koya-server/usecases/contents #:draft-key #:object-content-id)
  (:import-from #:koya-server/web/lib/route #:with-route-model)
  (:export #:@post))
(in-package #:koya-server/web/admin-api/v1/<space>/objects/<model>/draft-key)

(defun @post (params)
  (with-route-model (space model :object) params
    (read-json-body)
    (jobject "draftKey" (draft-key space model (object-content-id space model)))))
