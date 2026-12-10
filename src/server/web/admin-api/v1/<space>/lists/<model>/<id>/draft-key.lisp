(defpackage #:koya-server/web/admin-api/v1/<space>/lists/<model>/<id>/draft-key
  (:use #:cl)
  (:import-from #:koya-core/json #:jobject)
  (:import-from #:koya-server/web/lib/http #:path-param #:refuse-unknown-keys)
  (:import-from #:koya-server/usecases/contents #:draft-key)
  (:import-from #:koya-server/web/lib/route #:with-route-model)
  (:export #:@post))
(in-package #:koya-server/web/admin-api/v1/<space>/lists/<model>/<id>/draft-key)

(defun @post (params)
  (refuse-unknown-keys)
  (with-route-model (space model :list) params
    (jobject "draftKey" (draft-key space model (path-param params :id)))))
