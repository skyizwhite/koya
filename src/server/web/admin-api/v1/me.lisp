(defpackage #:koya-server/web/admin-api/v1/me
  (:use #:cl)
  (:import-from #:koya-core/json #:jobject)
  (:import-from #:koya-server/web/lib/auth #:calling-space)
  (:import-from #:koya-server/version #:+version+)
  (:export #:@get))
(in-package #:koya-server/web/admin-api/v1/me)

(defun @get (params)
  (declare (ignore params))
  (jobject "space" (calling-space)
           "version" +version+))
