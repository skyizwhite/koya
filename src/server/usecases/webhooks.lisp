(defpackage #:koya-server/usecases/webhooks
  (:use #:cl)
  (:import-from #:koya-core/data #:blank-p)
  (:import-from #:koya-core/schema #:model-name #:schema-webhooks #:webhook-covers-p #:webhook-takes-p #:webhook-fields-of #:+webhook-events+ #:webhook-label #:webhook-url)
  (:import-from #:koya-server/usecases/ports/spaces #:space-webhooks)
  (:import-from #:quri #:uri #:uri-host #:uri-error)
  (:import-from #:koya-server/domain/lib/address #:addresses-reach)
  (:import-from #:koya-server/usecases/ports/webhooks
                #:record-delivery #:send-webhook #:resolve-host #:list-deliveries #:count-deliveries
                #:delivery-labels #:delivery-models #:+deliveries-kept+)
  (:import-from #:koya-server/usecases/ports/presenters #:webhook-payload)
  (:import-from #:bordeaux-threads-2 #:make-thread)
  (:import-from #:koya-server/log #:log-error #:log-warn #:one-line)
  (:export #:space-webhooks
           #:notify-webhooks
           #:*webhook-async*
           #:list-deliveries
           #:count-deliveries
           #:delivery-labels
           #:delivery-models
           #:+deliveries-kept+))
(in-package #:koya-server/usecases/webhooks)

(defun webhooks-for (space-name model)
  (let ((name (model-name model)))
    (remove-if-not (lambda (hook) (webhook-covers-p hook name)) (space-webhooks space-name))))

(defun webhooks-that-covered (space-name model schema)
  (let* ((name (model-name model))
         (covered (mapcar #'webhook-label
                         (remove-if-not (lambda (hook) (webhook-covers-p hook name)) (schema-webhooks schema)))))
    (remove-if-not (lambda (hook) (or (webhook-covers-p hook name) (member (webhook-label hook) covered :test #'string=)))
                   (space-webhooks space-name))))

(defvar *webhook-async* t)

(defun ok-status-p (status)
  (and (integerp status) (<= 200 status 299)))

(defun elapsed-ms (start)
  (round (* 1000 (- (get-internal-real-time) start)) internal-time-units-per-second))

(defun url-host (url)
  (let ((host (handler-case (uri-host (uri url)) (uri-error () nil))))
    (and (not (blank-p host)) (string-trim "[]" host))))

(defun url-reach (url)
  (let* ((host (url-host url))
         (addresses (and host (resolve-host host)))
         (reach (addresses-reach addresses)))
    (case reach
      ((nil) (values nil (if host (format nil "~a does not resolve" host) "The URL has no host")))
      (:forbidden (values nil (format nil "~a is a link-local, multicast or reserved address, which is never sent to" host)))
      (t (values reach nil (first addresses))))))

(defun logged-label (hook)
  (one-line (uiop:frob-substrings (webhook-label hook) (list (webhook-url hook)) "<url>")))

(defun send-and-log (hook space model id event payload headers)
  (let ((start (get-internal-real-time))
        (status nil) (body nil) (failure nil) (location nil))
    (handler-case
        (multiple-value-bind (reach refusal address) (url-reach (webhook-url hook))
          (if refusal
              (setf failure refusal)
              (progn
                (multiple-value-setq (status body failure location)
                  (send-webhook (webhook-url hook) payload headers address))
                (when (eq reach :internal) (setf body nil location nil))
                (when (and (null failure) (member status '(301 302 303 307 308)))
                  (setf failure (cond ((eq reach :internal) "Redirected; where to is not kept for an internal address")
                                      (location (format nil "Redirected to ~a; change the webhook URL to go there" location))
                                      (t "Redirected, with no Location")))))))
      (error (e) (setf status nil body nil failure (princ-to-string e))))
    (let ((ok (and (null failure) (ok-status-p status)))
          (status (and (integerp status) status)))
      (unless ok
        (log-warn :koya.webhook "webhook ~a of ~a failed on ~a: ~:[no answer~;answered ~:*~a~]"
                  (logged-label hook) space event status))
      (handler-case
          (record-delivery space
                           :label (webhook-label hook)
                           :url (webhook-url hook)
                           :model model
                           :event event
                           :content-id (or id "")
                           :ok ok
                           :status status
                           :response body
                           :error failure
                           :duration-ms (elapsed-ms start))
        (error (e) (log-error :koya.webhook "the call of webhook ~a of ~a could not be recorded: ~a"
                              (logged-label hook) space e))))))

(defun notify-webhooks (space-name model id event &key old new changes (async *webhook-async*) secret covered-in)
  (let* ((event-name (string-downcase (symbol-name event)))
         (hooks (remove-if-not (lambda (hook) (webhook-takes-p hook event-name))
                               (if covered-in
                                   (webhooks-that-covered space-name model covered-in)
                                   (webhooks-for space-name model))))
         (headers (and secret (list (cons "X-KOYA-WEBHOOK-KEY" secret)))))
    (assert (member event-name +webhook-events+ :test #'string=))
    (when hooks
      (let* ((model-name (model-name model))
             (payloads (loop :for hook :in hooks
                             :collect (webhook-payload space-name model id event old new :changes changes
                                                       :fields (webhook-fields-of hook model-name)))))
        (flet ((send ()
                 (loop :for hook :in hooks
                       :for payload :in payloads
                       :do (send-and-log hook space-name model-name id event-name payload headers))))
          (if async
              (make-thread #'send :name "koya-webhook")
              (send)))))))
