(defpackage #:koya-server/web/admin-api/v1/<space>/objects/<model>/unpublish
  (:use #:cl)
  (:import-from #:koya-server/web/lib/http #:read-json-body)
  (:import-from #:koya-server/usecases/contents #:unpublish #:object-content-id)
  (:import-from #:koya-server/web/lib/presenters #:admin-content->jobject)
  (:import-from #:koya-server/web/lib/route #:with-route-model)
  (:export #:@post))
(in-package #:koya-server/web/admin-api/v1/<space>/objects/<model>/unpublish)

(defun @post (params)
  (with-route-model (space model :object) params
    (read-json-body)
    (admin-content->jobject (unpublish space model (object-content-id space model)) model)))
