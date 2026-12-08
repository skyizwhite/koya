(defpackage #:koya-core/ulid
  (:use #:cl)
  (:import-from #:ironclad
                #:random-data)
  (:import-from #:local-time
                #:now
                #:timestamp-to-unix
                #:timestamp-millisecond)
  (:export #:make-ulid))
(in-package #:koya-core/ulid)

(defparameter +alphabet+ "0123456789ABCDEFGHJKMNPQRSTVWXYZ")
(defparameter +length+ 26)

(defun unix-milliseconds ()
  (let ((ts (now)))
    (+ (* 1000 (timestamp-to-unix ts))
       (timestamp-millisecond ts))))

(defun random-80-bits ()
  (let ((bytes (random-data 10))
        (n 0))
    (loop :for b :across bytes
          :do (setf n (logior (ash n 8) b)))
    n))

(defun encode (integer)
  (let ((chars (make-string +length+)))
    (loop :for i :from (1- +length+) :downto 0
          :do (setf (char chars i) (char +alphabet+ (logand integer #x1f)))
              (setf integer (ash integer -5)))
    chars))

(defun make-ulid (&optional (time-ms (unix-milliseconds)))
  (check-type time-ms (integer 0 #.(1- (expt 2 48))))
  (encode (logior (ash time-ms 80) (random-80-bits))))
