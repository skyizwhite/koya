(defpackage #:koya-server/web/admin-api/v1/<space>/lists/<model>/slugs/<slug>
  (:use #:cl)
  (:import-from #:koya-server/web/lib/http #:path-param #:read-json-body)
  (:import-from #:koya-server/usecases/contents #:content-by-slug)
  (:import-from #:koya-core/schema #:model-name)
  (:import-from #:koya-server/web/lib/route #:with-route-model)
  (:import-from #:koya-server/web/lib/presenters #:admin-content->jobject)
  (:export #:@get))
(in-package #:koya-server/web/admin-api/v1/<space>/lists/<model>/slugs/<slug>)

(defun @get (params)
  (with-route-model (space model :list) params
    (read-json-body)
    (admin-content->jobject (content-by-slug space (model-name model) (path-param params :slug)) model)))
