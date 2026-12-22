(defpackage #:koya-server/web/pages/s/<space>/m/<model>/<id>
  (:use #:cl #:hsx)
  (:import-from #:koya-core/schema #:model-kind #:model-name)
  (:import-from #:koya-server/usecases/contents #:find-content)
  (:import-from #:koya-server/usecases/inquiries #:resolve-inquiry)
  (:import-from #:koya-server/web/lib/http #:path-param #:set-response-status)
  (:import-from #:koya-server/domain/errors #:not-found)
  (:import-from #:koya-server/web/ui/layout #:~layout #:~missing-model)
  (:import-from #:koya-server/web/ui/content/editor #:new-p #:show-editor)
  (:import-from #:koya-server/web/ui/inquiry/detail #:show-inquiry)
  (:import-from #:koya-server/usecases/schema #:resolve-model)
  (:export #:@get))
(in-package #:koya-server/web/pages/s/<space>/m/<model>/<id>)

(defun missing (params what)
  (set-response-status 404)
  (hsx (~layout :space (path-param params :space) (h1 :class "text-xl font-bold" (format nil "~a not found" what)))))

(defun @get (params)
  (handler-case
      (multiple-value-bind (space model) (resolve-model (path-param params :space) (path-param params :model))
        (let ((id (path-param params :id)))
          (case (model-kind model)
            (:inquiry
             (let ((inquiry (handler-case (resolve-inquiry space model id) (not-found () nil))))
               (if inquiry
                   (show-inquiry space model inquiry)
                   (missing params "Inquiry"))))
            (:object (missing params "Content"))
            (t
             (let ((content (and (not (new-p id)) (find-content space (model-name model) id))))
               (if (or content (new-p id))
                   (show-editor params space model content)
                   (missing params "Content")))))))
    (not-found ()
      (hsx (~missing-model :space (path-param params :space))))))
