(defpackage #:koya-server/web/admin-api/not-found
  (:use #:cl)
  (:import-from #:koya-server/web/lib/http #:no-endpoint)
  (:export #:@not-found))
(in-package #:koya-server/web/admin-api/not-found)

(defun @not-found ()
  (no-endpoint))
