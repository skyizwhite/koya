(defpackage #:koya-server/infra/env
  (:use #:cl)
  (:import-from #:koya-core/data #:blank-p)
  (:import-from #:cl-dotenv
                #:read-env)
  (:import-from #:koya-server/usecases/ports/config
                #:public-url #:owner-secret #:dev-mode-p)
  (:import-from #:quri #:uri #:uri-scheme #:uri-host #:uri-error)
  (:export #:env
           #:load-env-file
           #:setting-error
           #:setting-error-problems
           #:check-settings
           #:setting-warnings
           #:secret-setting
           #:dev-mode
           #:koya-env
           #:db-path
           #:media-dir
           #:archive-dir
           #:server-port
           #:server-workers))
(in-package #:koya-server/infra/env)

(defun env (name &optional default)
  (let ((value (uiop:getenv name)))
    (if (blank-p value) default value)))

(defun load-env-file (path)
  (when (probe-file path)
    (maphash (lambda (name value)
               (unless (env name)
                 (setf (uiop:getenv name) value)))
             (read-env path))))

(load-env-file "./.env")

(defun koya-env () (env "KOYA_ENV" "production"))
(defun dev-mode () (string= (koya-env) "dev"))
(defmethod dev-mode-p () (dev-mode))
(defparameter +min-secret-length+ 32)
(defun secret-setting () (env "KOYA_SECRET" ""))
(defun usable-secret ()
  (let ((secret (secret-setting)))
    (and (>= (length secret) +min-secret-length+) secret)))
(defmethod owner-secret () (usable-secret))
(defun db-path () (env "KOYA_DB_PATH" "./data/koya.db"))
(defun media-dir () (env "KOYA_MEDIA_DIR" "./data/media"))
(defun archive-dir ()
  (merge-pathnames "archives/" (uiop:pathname-directory-pathname (db-path))))
(defun server-port () (parse-integer (env "KOYA_PORT" "3100")))
(defun server-workers () (parse-integer (env "KOYA_WORKERS" "4")))
(defmethod public-url () (env "KOYA_BASE_URL"))

(define-condition setting-error (error)
  ((problems :initarg :problems :reader setting-error-problems))
  (:report (lambda (condition stream)
             (format stream "~{~a~^~%~}" (setting-error-problems condition)))))

(defun whole-number (value)
  (let ((number (parse-integer value :junk-allowed t)))
    (and number (= (length (princ-to-string number)) (length value)) number)))

(defun port-problem ()
  (let* ((value (env "KOYA_PORT" "3100"))
         (port (whole-number value)))
    (unless (and port (<= 1 port 65535))
      (format nil "KOYA_PORT must be a port number from 1 to 65535, not ~s" value))))

(defun workers-problem ()
  (let* ((value (env "KOYA_WORKERS" "4"))
         (workers (whole-number value)))
    (unless (and workers (<= 1 workers))
      (format nil "KOYA_WORKERS must be a whole number of 1 or more, not ~s" value))))

(defun base-url-problem ()
  (let ((value (env "KOYA_BASE_URL")))
    (cond ((null value)
           "KOYA_BASE_URL is not set: give the URL the server is reached at, such as https://cms.example.com")
          ((not (let ((uri (handler-case (uri value) (uri-error () nil))))
                  (and uri (member (uri-scheme uri) '("http" "https") :test #'equal)
                       (not (blank-p (uri-host uri))))))
           (format nil "KOYA_BASE_URL must be an http or https URL, not ~s" value)))))

(defun secret-warning ()
  (unless (usable-secret)
    (format nil "KOYA_SECRET is shorter than ~a characters: logging in is off until it is replaced"
            +min-secret-length+)))

(defun setting-warnings ()
  (remove nil (list (secret-warning))))

(defun check-settings ()
  (let ((problems (remove nil (list (base-url-problem) (port-problem) (workers-problem)))))
    (when problems
      (error 'setting-error :problems problems))))
