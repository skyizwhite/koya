(defpackage #:koya-server/usecases/releases
  (:use #:cl)
  (:import-from #:bordeaux-threads-2 #:make-thread #:make-lock #:with-lock-held)
  (:import-from #:koya-server/usecases/ports/releases #:latest-release)
  (:export #:release-status
           #:make-release-check
           #:*release-check*
           #:*answer-seconds*))
(in-package #:koya-server/usecases/releases)

(defparameter *answer-seconds* 60)

(defstruct release-check
  (lock (make-lock :name "koya-release-check"))
  (asking nil)
  (answer nil)
  (answered-at nil))

(defvar *release-check* (make-release-check))

(defun seconds-now ()
  (/ (get-internal-real-time) internal-time-units-per-second))

(defun ask (check repository)
  (let ((answer nil))
    (unwind-protect (setf answer (multiple-value-list (latest-release repository)))
      (with-lock-held ((release-check-lock check))
        (setf (release-check-answer check) answer
              (release-check-answered-at check) (seconds-now)
              (release-check-asking check) nil)))))

(defun fresh-answer-p (check)
  (let ((answered-at (release-check-answered-at check)))
    (and answered-at (< (- (seconds-now) answered-at) *answer-seconds*))))

(defun latest-known (repository)
  (let ((check *release-check*))
    (with-lock-held ((release-check-lock check))
      (cond ((release-check-asking check) :asking)
            ((fresh-answer-p check) (release-check-answer check))
            (t (make-thread (lambda () (ask check repository)) :name "koya-release-check")
               (setf (release-check-asking check) t)
               :asking)))))

(defun release-status (version repository)
  (let ((known (latest-known repository)))
    (if (eq known :asking)
        :asking
        (destructuring-bind (&optional latest url) known
          (values (cond ((null latest) :unknown)
                        ((uiop:version< version latest) :behind)
                        (t :current))
                  latest
                  url)))))
