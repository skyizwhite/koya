(defpackage #:koya-server/web/pages/s/<space>/index
  (:use #:cl #:hsx)
  (:import-from #:koya-core/schema #:model-name)
  (:import-from #:koya-server/web/lib/http #:path-param #:redirect-to)
  (:import-from #:koya-server/web/lib/urls #:model-url #:keys-url)
  (:import-from #:koya-server/web/ui/layout #:~missing)
  (:import-from #:koya-server/usecases/schema #:ordered-models)
  (:import-from #:koya-server/usecases/spaces #:find-space)
  (:export #:@get))
(in-package #:koya-server/web/pages/s/<space>/index)

(defun @get (params)
  (let ((space (path-param params :space)))
    (if (null (find-space space))
        (hsx (~missing :what "Space"))
        (let ((model (first (ordered-models space))))
          (redirect-to (if model
                           (model-url space (model-name model))
                           (keys-url space)))))))
