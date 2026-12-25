(defpackage #:koya-spec/server/logs
  (:use #:cl)
  (:import-from #:org.shirakumo.verbose
                #:*process-locally* #:*global-controller* #:ansi-colors #:output #:repl-faucet #:sync)
  (:import-from #:piping #:find-place)
  (:import-from #:rove/core/suite/package #:run-suite-tests #:suite)
  (:export #:logged))
(in-package #:koya-spec/server/logs)

(defun call-with-log-to (stream thunk)
  (let ((*process-locally* nil))
    (sync))
  (let* ((faucet (find-place *global-controller* 'repl-faucet))
         (output (output faucet))
         (colors (ansi-colors faucet))
         (locally *process-locally*))
    (setf (output faucet) stream
          (ansi-colors faucet) nil
          *process-locally* t)
    (unwind-protect (funcall thunk)
      (setf (output faucet) output
            (ansi-colors faucet) colors
            *process-locally* locally))))

(defmethod run-suite-tests :around ((suite suite))
  (call-with-log-to (make-broadcast-stream) #'call-next-method))

(defun logged (thunk)
  (let ((out (make-string-output-stream)))
    (call-with-log-to out thunk)
    (get-output-stream-string out)))
