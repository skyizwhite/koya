(defpackage #:koya-spec/server/infra/timezones
  (:use #:cl #:rove)
  (:import-from #:koya-server/infra/timezones #:load-timezones)
  (:import-from #:koya-server/usecases/lib/timezone #:find-timezone #:timezone-names)
  (:import-from #:koya-spec/server/logs #:logged))
(in-package #:koya-spec/server/infra/timezones)

(defun reading-each-zone (hook thunk)
  (sb-int:encapsulate 'local-time::%realize-timezone 'koya-spec
                      (lambda (realize timezone) (funcall hook) (funcall realize timezone)))
  (unwind-protect (funcall thunk)
    (sb-int:unencapsulate 'local-time::%realize-timezone 'koya-spec)))

(deftest the-time-zone-database-is-loaded-from-the-system
  (load-timezones)
  (ok (find-timezone "Asia/Tokyo") "a zone is found by its name once the database is loaded")
  (ok (< 1 (length (timezone-names))) "and offered"))

(deftest a-database-that-cannot-be-read-leaves-the-zones-as-they-were
  (load-timezones)
  (let ((before (timezone-names)))
    (let ((log (logged (lambda () (load-timezones #p"/nonexistent/zoneinfo/")))))
      (ok (search "[WARN ] <KOYA.TIMEZONE>: time zone database not loaded" log)
          "it is logged, and the server goes on")
      (ok (equal (timezone-names) before)))
    (let* ((read 0)
           (log (logged (lambda ()
                          (reading-each-zone (lambda () (when (= (incf read) 10) (error "unreadable zone")))
                                             #'load-timezones)))))
      (ok (search "unreadable zone" log) "nor one that fails partway through")
      (ok (equal (timezone-names) before) "whose zones read so far are not kept either"))))

(deftest zones-are-found-while-the-database-is-read-again
  (load-timezones)
  (let ((seen :unread))
    (reading-each-zone (lambda ()
                         (when (eq seen :unread)
                           (setf seen (bt2:join-thread (bt2:make-thread (lambda () (find-timezone "Asia/Tokyo")))))))
                       #'load-timezones)
    (ok (and seen (not (eq seen :unread))) "another thread still finds a zone halfway through")
    (ok (find-timezone "Asia/Tokyo") "and after")))
