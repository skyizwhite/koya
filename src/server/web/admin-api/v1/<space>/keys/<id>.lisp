(defpackage #:koya-server/web/admin-api/v1/<space>/keys/<id>
  (:use #:cl)
  (:import-from #:koya-core/json #:jobject)
  (:import-from #:koya-server/web/lib/http #:path-param #:read-json-body)
  (:import-from #:koya-server/usecases/keys #:remove-delivery-key)
  (:export #:@delete))
(in-package #:koya-server/web/admin-api/v1/<space>/keys/<id>)

(defun @delete (params)
  (read-json-body)
  (remove-delivery-key (path-param params :space) (path-param params :id))
  (jobject "deleted" t))
