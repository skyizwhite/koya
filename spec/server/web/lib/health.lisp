(defpackage #:koya-spec/server/web/lib/health
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/web/pages/support #:*cookie* #:request #:setup-pages #:teardown-pages)
  (:import-from #:koya-server/infra/db/connection #:exec)
  (:import-from #:koya-core/json #:parse-json #:jget)
  (:import-from #:koya-spec/server/logs #:logged))
(in-package #:koya-spec/server/web/lib/health)

(setup (setup-pages))

(teardown (teardown-pages))

(deftest health-reads-the-database
  (let ((*cookie* nil))
    (testing "a database that answers is ok, as JSON like the APIs, with nothing of a page around it"
      (let (status body headers log)
        (setf log (logged (lambda () (multiple-value-setq (status body headers) (request :get "/health")))))
        (ok (= status 200))
        (ok (search "application/json" (gethash "content-type" headers)))
        (ok (string= (jget (parse-json body) "status") "ok"))
        (ng (gethash "set-cookie" headers) "it starts no session")
        (ok (string= log "") "and is left out of the access log, which it would fill")))
    (testing "a database whose tables cannot be read is not"
      (exec "ALTER TABLE spaces RENAME TO spaces_away")
      (unwind-protect
           (multiple-value-bind (status body headers) (request :get "/health")
             (ok (= status 503))
             (ok (search "application/json" (gethash "content-type" headers)))
             (ok (string= (jget (parse-json body) "error" "code") "unavailable") "an error as every error is"))
        (exec "ALTER TABLE spaces_away RENAME TO spaces")))))
