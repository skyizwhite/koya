(defpackage #:koya-spec/server/main
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/places #:free-port #:fresh-directory)
  (:import-from #:koya-server #:start #:stop #:run-command)
  (:import-from #:koya-server/infra/main #:open-store #:close-store)
  (:import-from #:koya-server/infra/env #:setting-error #:server-workers #:archive-dir)
  (:import-from #:koya-server/infra/timezones #:load-timezones)
  (:import-from #:koya-server/usecases/lib/timezone #:find-timezone)
  (:import-from #:koya-spec/server/logs #:logged)
  (:import-from #:usocket)
  (:export #:with-env))
(in-package #:koya-spec/server/main)

(defmacro with-env ((&rest bindings) &body body)
  (let ((saved (gensym)))
    `(let ((,saved (list ,@(loop :for (name) :in bindings :collect `(cons ,name (uiop:getenv ,name))))))
       ,@(loop :for (name value) :in bindings :collect `(setf (uiop:getenv ,name) ,value))
       (unwind-protect (progn ,@body)
         (loop :for (name . value) :in ,saved :do (setf (uiop:getenv name) (or value "")))))))

(defun refusal ()
  (handler-case (progn (start :db ":memory:") (stop) nil)
    (setting-error (e) (princ-to-string e))))

(deftest a-bad-setting-stops-the-server-before-it-starts
  (with-env (("KOYA_BASE_URL" "") ("KOYA_PORT" "3100"))
    (ok (search "KOYA_BASE_URL is not set" (or (refusal) ""))
        "a missing base URL is named, as nothing could tell the media URLs and the cookie what they are"))
  (with-env (("KOYA_BASE_URL" "cms.example.com") ("KOYA_PORT" "3100"))
    (ok (search "KOYA_BASE_URL must be an http or https URL, not \"cms.example.com\"" (or (refusal) ""))))
  (dolist (port '("abc" "0" "70000"))
    (with-env (("KOYA_BASE_URL" "https://cms.example.com") ("KOYA_PORT" port))
      (ok (search (format nil "KOYA_PORT must be a port number from 1 to 65535, not ~s" port) (or (refusal) ""))
          (format nil "~s is no port" port))))
  (dolist (workers '("abc" "0" "-1" "2x"))
    (with-env (("KOYA_BASE_URL" "https://cms.example.com") ("KOYA_PORT" "3100") ("KOYA_WORKERS" workers))
      (ok (search (format nil "KOYA_WORKERS must be a whole number of 1 or more, not ~s" workers) (or (refusal) ""))
          (format nil "~s is no number of workers" workers))))
  (with-env (("KOYA_BASE_URL" "") ("KOYA_PORT" "abc") ("KOYA_WORKERS" "0"))
    (let ((message (or (refusal) "")))
      (ok (and (search "KOYA_BASE_URL" message) (search "KOYA_PORT" message) (search "KOYA_WORKERS" message))
          "and every bad one is named at once"))))

(deftest a-number-of-workers-is-taken-or-four-by-default
  (with-env (("KOYA_WORKERS" ""))
    (ok (= (server-workers) 4)))
  (with-env (("KOYA_WORKERS" "2"))
    (ok (= (server-workers) 2))))

(deftest archives-are-kept-beside-the-database
  (with-env (("KOYA_DB_PATH" "/srv/koya/koya.db"))
    (ok (equal (archive-dir) #p"/srv/koya/archives/") "on the database's volume, which has the room a space has")))

(deftest the-server-logs-its-start-and-stop
  (let ((port (free-port)))
    (with-env (("KOYA_BASE_URL" (format nil "http://localhost:~a" port)) ("KOYA_PORT" (princ-to-string port))
               ("KOYA_SECRET" "short-secret"))
      (let ((log (logged (lambda () (start :db ":memory:") (stop)))))
        (ok (search "[INFO ] <KOYA.DB>: applied migrations 1, 2," log) "the migrations a new database takes")
        (ok (search (format nil "[INFO ] <KOYA.SERVER>: koya ~a starting on 127.0.0.1:~a"
                            (asdf:component-version (asdf:find-system "koya-server")) port)
                    log)
            "with the version it runs")
        (ok (search "[WARN ] <KOYA.SERVER>: KOYA_SECRET is shorter than 32 characters: logging in is off until it is replaced" log))
        (ng (search "short-secret" log) "which is never logged")
        (ok (search "[INFO ] <KOYA.SERVER>: server stopped" log))))))

(deftest the-executable-logs-its-version-as-it-starts
  (let ((root (fresh-directory "command-spec"))
        (taken (usocket:socket-listen "0.0.0.0" 0)))
    (unwind-protect
         (with-env (("KOYA_DB_PATH" (namestring (merge-pathnames "koya.db" root)))
                    ("KOYA_MEDIA_DIR" (namestring (merge-pathnames "media/" root)))
                    ("KOYA_BASE_URL" "https://cms.example.com")
                    ("KOYA_PORT" (princ-to-string (usocket:get-local-port taken))) ("KOYA_WORKERS" "1"))
           (ok (search (format nil "[INFO ] <KOYA.SERVER>: koya ~a starting on 0.0.0.0:~a with 1 workers"
                               (asdf:component-version (asdf:find-system "koya-server"))
                               (usocket:get-local-port taken))
                       (logged (lambda ()
                                 (sb-thread:join-thread
                                  (sb-thread:make-thread
                                   (lambda ()
                                     (let ((*standard-output* (make-broadcast-stream)))
                                       (handler-case (run-command '()) (error () nil)))))
                                  :timeout 30 :default nil))))
               "before it listens, here on a port already taken"))
      (close-store)
      (usocket:socket-close taken)
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))))

(deftest the-server-loads-the-time-zone-database-when-it-starts
  (clrhash local-time::*location-name->timezone*)
  (unwind-protect
       (let ((port (free-port)))
         (with-env (("KOYA_BASE_URL" (format nil "http://localhost:~a" port)) ("KOYA_PORT" (princ-to-string port)))
           (ng (find-timezone "Asia/Tokyo") "nothing is loaded before")
           (start :db ":memory:")
           (stop)
           (ok (find-timezone "Asia/Tokyo"))))
    (load-timezones)))

(deftest the-log-thread-is-gone-once-logging-stops
  (let* ((org.shirakumo.verbose:*global-controller* (make-instance 'org.shirakumo.verbose:controller))
         (controller org.shirakumo.verbose:*global-controller*)
         (thread (org.shirakumo.verbose:thread controller))
         (held (bt2:make-thread (lambda ()
                                  (bt:with-lock-held ((org.shirakumo.verbose:queue-lock controller))
                                    (sleep 1.5))))))
    (sleep 0.1)
    (koya-server::stop-logging)
    (ng (sb-thread:thread-alive-p thread)
        "even when the thread is slow to end, as it is while its queue is held, so that the image can be saved")
    (bt2:join-thread held)))

(deftest clack-finds-woo-in-the-executable
  (let ((nicknames (package-nicknames :woo)))
    (unwind-protect
         (progn
           (koya-server::add-woo-handler-nickname)
           (koya-server::add-woo-handler-nickname)
           (ok (eq (find-package "CLACK/HANDLER/WOO") (find-package :woo))
               "under the name it looks for first, as the image holds no system to load it from")
           (ok (null (set-difference nicknames (package-nicknames :woo) :test #'string=))
               "and it keeps the names it had"))
      (rename-package :woo :woo nicknames))))

(deftest the-executable-serves-or-hands-a-command-on
  (let ((root (fresh-directory "command-spec")))
    (unwind-protect
         (with-env (("KOYA_DB_PATH" (namestring (merge-pathnames "data/koya.db" root)))
                    ("KOYA_MEDIA_DIR" (namestring (merge-pathnames "data/media/" root)))
                    ("KOYA_BASE_URL" "https://cms.example.com") ("KOYA_PORT" "3100") ("KOYA_WORKERS" "1"))
           (open-store (namestring (merge-pathnames "data/koya.db" root)))
           (close-store)
           (let ((backup (namestring (merge-pathnames "backup/" root))))
             (ok (eql 0 (run-command (list "backup" backup))) "a command is run")
             (ok (probe-file (merge-pathnames "backup/koya.db" root)))
             (ok (eql 2 (run-command '("nope"))) "and one it does not know is refused")
             (let ((code nil))
               (ok (equal (format nil "koya ~a~%" (asdf:component-version (asdf:find-system "koya-server")))
                          (with-output-to-string (*standard-output*)
                            (setf code (run-command '("--version")))))
                   "the version is printed")
               (ok (eql 0 code) "and it exits rather than serving"))
             (testing "a database a newer koya migrated is not served"
               (let ((connection (dbi:connect :sqlite3 :database-name (namestring (merge-pathnames "data/koya.db" root)))))
                 (unwind-protect
                      (dbi:do-sql connection "INSERT INTO schema_version (version, applied_at) VALUES (99, 'now')")
                   (dbi:disconnect connection)))
               (let ((code nil))
                 (ok (search "version 99"
                             (logged (lambda ()
                                       (setf code (sb-thread:join-thread
                                                   (sb-thread:make-thread (lambda () (run-command '())))
                                                   :timeout 30 :default :still-serving)))))
                     "the refusal is logged")
                 (ok (eql 1 code) "and it exits with 1 rather than serving"))
               (ok (eql 0 (run-command (list "restore" backup)))
                   "and leaves the database to itself, so a backup can be put back"))))
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))))
