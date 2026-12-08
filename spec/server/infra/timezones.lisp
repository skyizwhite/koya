(defpackage #:koya-spec/server/infra/timezones
  (:use #:cl #:rove)
  (:import-from #:koya-server/infra/timezones #:load-timezones)
  (:import-from #:koya-server/domain/timezone #:find-timezone #:timezone-names)
  (:import-from #:koya-spec/server/logs #:logged))
(in-package #:koya-spec/server/infra/timezones)

(deftest the-time-zone-database-is-loaded-from-the-system
  (load-timezones)
  (ok (find-timezone "Asia/Tokyo") "a zone is found by its name once the database is loaded")
  (ok (< 1 (length (timezone-names))) "and offered"))

(deftest a-database-that-cannot-be-read-leaves-the-zones-as-they-were
  (let ((before (timezone-names))
        (log (logged (lambda () (load-timezones #p"/nonexistent/zoneinfo/")))))
    (ok (search "[WARN ] <KOYA.TIMEZONE>: time zone database not loaded, UTC only" log)
        "it is logged, and the server goes on")
    (ok (equal (timezone-names) before))))
