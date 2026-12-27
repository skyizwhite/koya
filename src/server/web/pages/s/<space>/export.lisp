(defpackage #:koya-server/web/pages/s/<space>/export
  (:use #:cl #:hsx)
  (:import-from #:koya-server/usecases/spaces #:find-space)
  (:import-from #:koya-server/web/lib/http #:path-param #:redirect-to)
  (:import-from #:koya-server/web/lib/temporary-file #:+temporary-file-header+)
  (:import-from #:koya-server/usecases/archive
                #:export-space #:archive-file-name)
  (:import-from #:koya-server/domain/errors #:koya-error #:koya-error-text)
  (:import-from #:koya-server/web/lib/i18n #:say #:say-text)
  (:import-from #:koya-server/web/ui/layout #:~missing)
  (:import-from #:koya-server/web/ui/toast #:set-toast)
  (:export #:@get))
(in-package #:koya-server/web/pages/s/<space>/export)

(defun @get (params)
  (let ((name (path-param params :space)))
    (if (null (find-space name))
        (hsx (~missing :message (say "Space not found")))
        (handler-case
            (list 200 (list :content-type "application/zip"
                            :content-disposition (format nil "attachment; filename=\"~a\"" (archive-file-name name))
                            +temporary-file-header+ "1")
                  (export-space name))
          (koya-error (e)
            (set-toast (say-text (koya-error-text e)) :error)
            (redirect-to "/"))))))
