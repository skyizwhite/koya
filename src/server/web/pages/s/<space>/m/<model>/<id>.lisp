(defpackage #:koya-server/web/pages/s/<space>/m/<model>/<id>
  (:use #:cl #:hsx)
  (:import-from #:koya-core/schema #:model-kind #:model-name)
  (:import-from #:koya-server/usecases/contents #:find-content)
  (:import-from #:koya-server/usecases/inquiries #:resolve-inquiry)
  (:import-from #:koya-server/web/lib/http #:path-param)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:import-from #:koya-server/domain/errors #:not-found)
  (:import-from #:koya-server/web/ui/layout #:~missing #:~missing-model)
  (:import-from #:koya-server/web/ui/content/editor #:new-p #:show-editor)
  (:import-from #:koya-server/web/ui/inquiry/detail #:show-inquiry)
  (:import-from #:koya-server/usecases/schema #:resolve-model)
  (:export #:@get))
(in-package #:koya-server/web/pages/s/<space>/m/<model>/<id>)

(defun missing (params message)
  (hsx (~missing :space (path-param params :space) :message message)))

(defun @get (params)
  (handler-case
      (multiple-value-bind (space model) (resolve-model (path-param params :space) (path-param params :model))
        (let ((id (path-param params :id)))
          (case (model-kind model)
            (:inquiry
             (let ((inquiry (handler-case (resolve-inquiry space model id) (not-found () nil))))
               (if inquiry
                   (show-inquiry space model inquiry)
                   (missing params (say "Inquiry not found")))))
            (:object (missing params (say "Content not found")))
            (t
             (let ((content (and (not (new-p id)) (find-content space (model-name model) id))))
               (if (or content (new-p id))
                   (show-editor params space model content)
                   (missing params (say "Content not found"))))))))
    (not-found ()
      (hsx (~missing-model :space (path-param params :space))))))
