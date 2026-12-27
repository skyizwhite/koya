(defpackage #:koya-server/web/app
  (:use #:cl)
  (:import-from #:ningle
                #:process-response #:clear-routing-rules)
  (:import-from #:ningle-fbr
                #:set-routes)
  (:import-from #:ningle-actions
                #:actions-app #:actions-middleware)
  (:import-from #:lack/app/file
                #:lack-app-file)
  (:import-from #:lack-mw
                #:recovery-middleware #:mount-middleware #:session-middleware
                #:trim-trailing-slash-middleware)
  (:import-from #:koya-server/usecases/system #:dev-mode-p)
  (:import-from #:koya-server/web/lib/media #:media-app)
  (:import-from #:koya-server/web/lib/health #:health-app)
  (:import-from #:koya-server/web/lib/http
                #:make-json-app #:set-response-header #:api-recovery-middleware)
  (:import-from #:koya-server/web/lib/plain-printing #:plain-printing-middleware)
  (:import-from #:koya-server/web/lib/temporary-file #:temporary-file-middleware)
  (:import-from #:koya-server/web/lib/request-log #:error-log-middleware #:access-log-middleware)
  (:import-from #:koya-server/web/lib/headers
                #:nosniff-middleware #:admin-ui-headers-middleware
                #:default-cache-control-middleware #:delivery-cors-middleware)
  (:import-from #:koya-server/web/lib/body-limit
                #:max-body-middleware #:public-body-middleware #:guest-body-middleware
                #:+max-body-bytes+)
  (:import-from #:koya-server/web/lib/session
                #:session-cookie-state #:session-cookie-renewal-middleware)
  (:import-from #:smart-buffer)
  (:import-from #:koya-server/usecases/auth #:make-session-store)
  (:import-from #:koya-server/web/lib/auth
                #:delivery-auth-middleware #:admin-auth-middleware #:actions-auth-middleware
                #:pages-auth-middleware)
  (:import-from #:koya-server/web/lib/presenters)
  (:import-from #:koya-server/web/lib/i18n #:language-middleware)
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

(defparameter *trial-app* (make-instance 'ningle:app))

(defun install-routes ()
  (let ((places (list (cons *api-app* "web/api")
                      (cons *admin-api-app* "web/admin-api")
                      (cons *page-app* "web/pages"))))
    (asdf/session:with-asdf-session ()
      (loop :for (nil . dir) :in places
            :do (clear-routing-rules *trial-app*)
                (set-routes *trial-app* :system :koya-server :dir dir))
      (loop :for (app . dir) :in places
            :do (clear-routing-rules app)
                (set-routes app :system :koya-server :dir dir)))))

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

(defun delivery-api-app ()
  (lack:builder (delivery-cors-middleware) (public-body-middleware) (api-recovery-middleware)
                (error-log-middleware) (delivery-auth-middleware) *api-app*))

(defun admin-api-app ()
  (lack:builder (api-recovery-middleware) (error-log-middleware) (admin-auth-middleware) *admin-api-app*))

(defun admin-ui-middleware (session auth)
  (lambda (app)
    (lack:builder (language-middleware) (admin-ui-headers-middleware) (trim-trailing-slash-middleware) session
                  (session-cookie-renewal-middleware) auth (guest-body-middleware) app)))

(defun pages-app (session)
  (lack:builder (admin-ui-middleware session (pages-auth-middleware)) *page-app*))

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
     (actions-middleware (admin-ui-middleware session (actions-auth-middleware)))
     (pages-app session))))

(defvar *app* nil)

(defun app ()
  (or *app* (setf *app* (build-app))))
