(defpackage #:koya-server/web/api/v1/<space>/objects/<model>
  (:use #:cl)
  (:import-from #:koya-server/domain/query #:parse-query #:query-fields)
  (:import-from #:koya-server/web/lib/http #:param #:read-json-body)
  (:import-from #:koya-server/usecases/delivery #:delivered-object)
  (:import-from #:koya-server/web/lib/presenters #:delivered->jobject)
  (:import-from #:koya-server/web/lib/route #:with-route-model)
  (:export #:@get))
(in-package #:koya-server/web/api/v1/<space>/objects/<model>)

(defun @get (params)
  (with-route-model (space model :object) params
    (read-json-body)
    (let ((query (parse-query params)))
      (delivered->jobject (delivered-object space model query :draft-key (param params "draftKey"))
                          :fields (query-fields query)))))
