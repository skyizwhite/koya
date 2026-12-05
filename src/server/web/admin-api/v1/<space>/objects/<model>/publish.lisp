(defpackage #:koya-server/web/admin-api/v1/<space>/objects/<model>/publish
  (:use #:cl)
  (:import-from #:koya-server/web/lib/http #:read-json-body #:body-field #:body-data)
  (:import-from #:koya-server/usecases/contents #:publish-object)
  (:import-from #:koya-server/web/lib/presenters #:admin-content->jobject)
  (:import-from #:koya-server/web/lib/route #:with-route-model)
  (:export #:@post))
(in-package #:koya-server/web/admin-api/v1/<space>/objects/<model>/publish)

(defun @post (params)
  (with-route-model (space model :object) params
    (let ((body (read-json-body "data" "publishedAt")))
      (multiple-value-bind (data given) (body-data body :nullable t)
        (admin-content->jobject (apply #'publish-object space model :published-at (body-field body "publishedAt")
                                       (and given (list :data data)))
                                model)))))
