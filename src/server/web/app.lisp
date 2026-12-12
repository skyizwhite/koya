(defpackage #:koya-server/web/app
  (:use #:cl)
  (:import-from #:ningle
                #:process-response)
  (:import-from #:ningle-fbr
                #:set-routes)
  (:import-from #:ningle-actions
                #:actions-app #:actions-middleware)
  (:import-from #:lack/app/file
                #:lack-app-file)
  (:import-from #:lack-mw
                #:trim-trailing-slash-middleware #:recovery-middleware
                #:mount-middleware #:session-middleware #:mw-except)
  (:import-from #:koya-server/usecases/system #:dev-mode-p #:public-url)
  (:import-from #:koya-server/web/lib/media #:media-app)
  (:import-from #:koya-server/web/lib/health #:health-app)
  (:import-from #:koya-server/web/lib/http
                #:make-json-app #:set-response-header #:internal-error)
  (:import-from #:koya-server/web/lib/request-log #:error-log-middleware #:access-log-middleware)
  (:import-from #:koya-server/web/lib/middlewares
                #:temporary-file-middleware #:max-body-middleware #:session-cookie-renewal-middleware
                #:plain-printing-middleware #:default-cache-control-middleware #:nosniff-middleware
                #:headers-middleware #:delivery-cors-middleware #:+max-body-bytes+
                #:readable-body-middleware #:body-values-middleware #:public-body-middleware #:make-cookie-header-state)
  (:import-from #:smart-buffer)
  (:import-from #:koya-server/usecases/auth #:make-session-store #:+session-seconds+)
  (:import-from #:koya-server/web/lib/auth
                #:delivery-auth-middleware #:admin-auth-middleware #:actions-auth-middleware
                #:pages-auth-middleware
                #:session-env-owner-p)
  (:import-from #:koya-server/web/lib/presenters)
  (:import-from #:koya-server/web/lib/document
                #:~document #:page-title)
  (:export #:app
           #:*app*
           #:*api-app*
           #:*page-app*
           #:install-routes
           #:build-app))
(in-package #:koya-server/web/app)

(defparameter *api-app* (make-json-app))

(defparameter *admin-api-app* (make-json-app))

(defparameter *page-app* (make-instance 'ningle:app))

(defun install-routes ()
  (set-routes *api-app* :system :koya-server :dir "web/api")
  (set-routes *admin-api-app* :system :koya-server :dir "web/admin-api")
  (set-routes *page-app* :system :koya-server :dir "web/pages"))

(install-routes)

(defmethod process-response :around ((app (eql *page-app*)) result)
  (if (and (consp result) (integerp (first result)))
      (call-next-method)
      (progn
        (set-response-header :content-type "text/html; charset=utf-8")
        (call-next-method app (and result (hsx:render-to-string
                                           (hsx:hsx (~document :title (page-title) result))))))))

(defmethod process-response :around ((app actions-app) result)
  (set-response-header :content-type "text/html; charset=utf-8")
  (call-next-method app (and result (hsx:render-to-string (hsx:hsx result)))))

(defun over-https-p ()
  (and (>= (length (public-url)) 8) (string-equal "https://" (public-url) :end2 8)))

(defun session-cookie-state ()
  (make-cookie-header-state :httponly t
                            :samesite :lax
                            :expires +session-seconds+
                            :secure (over-https-p)))

(defun admin-ui-headers-middleware ()
  (apply #'headers-middleware
         :content-security-policy "frame-ancestors 'none'"
         :x-frame-options "DENY"
         :referrer-policy "same-origin"
         (and (over-https-p) (list :strict-transport-security "max-age=15552000"))))

(defun api-recovery-middleware ()
  (recovery-middleware :logger nil
                       :on-error (lambda (condition env) (declare (ignore env)) (internal-error condition))))

(defun delivery-api-app ()
  (lack:builder (delivery-cors-middleware) (public-body-middleware) (api-recovery-middleware)
                (error-log-middleware) (delivery-auth-middleware) *api-app*))

(defun admin-api-app ()
  (lack:builder (api-recovery-middleware) (error-log-middleware) (admin-auth-middleware) (body-values-middleware)
                *admin-api-app*))

(defun guest-body-middleware ()
  (mw-except #'session-env-owner-p (public-body-middleware)))

(defun pages-app (session)
  (lack:builder (admin-ui-headers-middleware) (trim-trailing-slash-middleware) session
                (session-cookie-renewal-middleware) (pages-auth-middleware)
                (guest-body-middleware) (body-values-middleware) (readable-body-middleware) *page-app*))

(defun build-app ()
  (setf smart-buffer:*default-disk-limit* +max-body-bytes+)
  (let ((session (session-middleware :store (make-session-store)
                                     :state (session-cookie-state)
                                     :keep-empty nil)))
    (lack:builder
     (plain-printing-middleware)
     (nosniff-middleware)
     (mount-middleware "/health" #'health-app)
     (temporary-file-middleware)
     (access-log-middleware)
     (default-cache-control-middleware)
     (recovery-middleware :dev-mode (dev-mode-p) :logger nil)
     (error-log-middleware)
     (max-body-middleware)
     (mount-middleware "/assets" (make-instance 'lack-app-file :root #p"assets/"))
     (mount-middleware "/media" #'media-app)
     (mount-middleware "/api" (delivery-api-app))
     (mount-middleware "/admin/api" (admin-api-app))
     (actions-middleware (admin-ui-headers-middleware) (trim-trailing-slash-middleware) session
                         (session-cookie-renewal-middleware) (actions-auth-middleware)
                         (guest-body-middleware) (body-values-middleware) (readable-body-middleware))
     (pages-app session))))

(defvar *app* nil)

(defun app ()
  (or *app* (setf *app* (build-app))))
