(defpackage #:koya-server/web/admin-api/v1/<space>/objects/<model>/unpublish
  (:use #:cl)
  (:import-from #:koya-server/web/lib/http #:refuse-unknown-keys)
  (:import-from #:koya-server/usecases/contents #:unpublish #:object-content-id)
  (:import-from #:koya-server/web/lib/presenters #:admin-content->jobject)
  (:import-from #:koya-server/web/lib/route #:with-route-model)
  (:export #:@post))
(in-package #:koya-server/web/admin-api/v1/<space>/objects/<model>/unpublish)

(defun @post (params)
  (refuse-unknown-keys)
  (with-route-model (space model :object) params
    (admin-content->jobject (unpublish space model (object-content-id space model)) model)))
