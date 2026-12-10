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
                #:with-args #:*mw-trim-trailing-slash* #:*mw-recovery*
                #:*mw-mount* #:*mw-session* #:mw-except)
  (:import-from #:koya-server/usecases/system #:dev-mode-p #:public-url)
  (:import-from #:koya-server/web/lib/media #:media-app)
  (:import-from #:koya-server/web/lib/health #:health-app)
  (:import-from #:koya-server/web/lib/http
                #:make-json-app #:set-response-header #:internal-error)
  (:import-from #:koya-server/web/lib/request-log #:*mw-error-log* #:*mw-access-log*)
  (:import-from #:koya-server/web/lib/middlewares
                #:*mw-temporary-file* #:*mw-max-body* #:*mw-session-cookie-renewal* #:*mw-plain-printing*
                #:*mw-default-cache-control* #:*mw-nosniff* #:adding-headers #:*mw-delivery-cors* #:+max-body-bytes+
                #:*mw-readable-body* #:*mw-public-body* #:make-cookie-header-state)
  (:import-from #:smart-buffer)
  (:import-from #:koya-server/usecases/auth #:make-session-store #:+session-seconds+)
  (:import-from #:koya-server/web/lib/auth
                #:*mw-delivery-auth* #:*mw-admin-auth* #:*mw-actions-auth* #:*mw-pages-auth*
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

(defun admin-ui-headers ()
  (apply #'adding-headers
         :content-security-policy "frame-ancestors 'none'"
         :x-frame-options "DENY"
         :referrer-policy "same-origin"
         (and (over-https-p) (list :strict-transport-security "max-age=15552000"))))

(defun api-recovery ()
  (with-args *mw-recovery* :logger nil
                           :on-error (lambda (condition env) (declare (ignore env)) (internal-error condition))))

(defun delivery-api-app ()
  (lack:builder *mw-delivery-cors* *mw-public-body* (api-recovery) *mw-error-log* *mw-delivery-auth* *api-app*))

(defun admin-api-app ()
  (lack:builder (api-recovery) *mw-error-log* *mw-admin-auth* *admin-api-app*))

(defun guest-body ()
  (mw-except #'session-env-owner-p *mw-public-body*))

(defun pages-app (session)
  (lack:builder (admin-ui-headers) *mw-trim-trailing-slash* session *mw-session-cookie-renewal* *mw-pages-auth*
                (guest-body) *mw-readable-body* *page-app*))

(defun build-app ()
  (setf smart-buffer:*default-disk-limit* +max-body-bytes+)
  (let ((session (with-args *mw-session*
                   :store (make-session-store)
                   :state (session-cookie-state)
                   :keep-empty nil)))
    (lack:builder
     *mw-plain-printing*
     *mw-nosniff*
     (with-args *mw-mount* "/health" #'health-app)
     *mw-temporary-file*
     *mw-access-log*
     *mw-default-cache-control*
     (with-args *mw-recovery* :dev-mode (dev-mode-p) :logger nil)
     *mw-error-log*
     *mw-max-body*
     (with-args *mw-mount* "/assets" (make-instance 'lack-app-file :root #p"assets/"))
     (with-args *mw-mount* "/media" #'media-app)
     (with-args *mw-mount* "/api" (delivery-api-app))
     (with-args *mw-mount* "/admin/api" (admin-api-app))
     (actions-middleware (admin-ui-headers) *mw-trim-trailing-slash* session *mw-session-cookie-renewal*
                         *mw-actions-auth* (guest-body) *mw-readable-body*)
     (pages-app session))))

(defvar *app* nil)

(defun app ()
  (or *app* (setf *app* (build-app))))
