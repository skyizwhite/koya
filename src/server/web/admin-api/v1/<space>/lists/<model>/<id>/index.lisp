(defpackage #:koya-server/web/admin-api/v1/<space>/lists/<model>/<id>/index
  (:use #:cl)
  (:import-from #:koya-core/json #:jobject)
  (:import-from #:koya-core/schema #:model-name)
  (:import-from #:koya-server/web/lib/http #:path-param #:read-json-body #:body-data)
  (:import-from #:koya-server/usecases/contents #:update-draft #:destroy #:resolve-content)
  (:import-from #:koya-server/web/lib/presenters #:admin-content->jobject)
  (:import-from #:koya-server/web/lib/route #:with-route-model)
  (:export #:@get #:@patch #:@delete))
(in-package #:koya-server/web/admin-api/v1/<space>/lists/<model>/<id>/index)

(defun @get (params)
  (with-route-model (space model :list) params
    (read-json-body)
    (admin-content->jobject (resolve-content space (model-name model) (path-param params :id)) model)))

(defun @patch (params)
  (with-route-model (space model :list) params
    (admin-content->jobject (update-draft space model (path-param params :id) (body-data (read-json-body "data"))) model)))

(defun @delete (params)
  (with-route-model (space model :list) params
    (read-json-body)
    (destroy space model (path-param params :id))
    (jobject "deleted" t)))
