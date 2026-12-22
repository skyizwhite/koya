(defpackage #:koya-server/web/api/v1/<space>/inquiries/<model>
  (:use #:cl)
  (:import-from #:koya-core/json #:jobject)
  (:import-from #:koya-server/web/lib/http #:read-json-body #:body-data #:set-response-status)
  (:import-from #:koya-server/domain/inquiry #:inquiry-id)
  (:import-from #:koya-server/usecases/inquiries #:submit)
  (:import-from #:koya-server/web/lib/route #:with-route-model)
  (:export #:@post))
(in-package #:koya-server/web/api/v1/<space>/inquiries/<model>)

(defun @post (params)
  (with-route-model (space model :inquiry) params
    (let ((inquiry (submit space model (body-data (read-json-body "data")))))
      (set-response-status 201)
      (jobject "id" (inquiry-id inquiry)))))
