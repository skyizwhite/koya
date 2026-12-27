(defpackage #:koya-server/web/lib/auth
  (:use #:cl)
  (:import-from #:koya-server/web/lib/http
                #:json-response #:error-object #:no-endpoint #:origin-allowed-p)
  (:import-from #:koya-server/usecases/keys
                #:space-for-delivery-key #:space-for-inquiry-key #:space-for-management-key #:management-key-label)
  (:import-from #:koya-server/usecases/auth
                #:check-login)
  (:import-from #:koya-server/usecases/actor
                #:*actor* #:+owner+ #:key-actor)
  (:import-from #:ningle #:*request* #:context)
  (:import-from #:lack/request #:request-env)
  (:import-from #:lack-mw
                #:mw-every #:mw-except)
  (:import-from #:quri #:uri #:uri-path #:uri-query #:make-uri #:render-uri #:url-decode #:uri-error)
  (:import-from #:babel #:character-decoding-error)
  (:import-from #:hsx #:hsx #:render-to-string)
  (:import-from #:koya-server/web/lib/toast #:~toast)
  (:import-from #:koya-server/web/lib/i18n #:say #:say-inline)
  (:export #:calling-space
           #:admin-auth-middleware
           #:actions-auth-middleware
           #:pages-auth-middleware
           #:delivery-auth-middleware
           #:public-path
           #:local-path-p
           #:session-login
           #:session-id
           #:session-logout
           #:session-owner-p
           #:session-env-owner-p))
(in-package #:koya-server/web/lib/auth)

(defun bearer-token (env)
  (let ((auth (gethash "authorization" (getf env :headers))))
    (and auth (> (length auth) 7) (string-equal (subseq auth 0 7) "Bearer ")
         (string-trim " " (subseq auth 7)))))

(defun session-owner-p (&optional (session (context :session)))
  (and session (gethash "owner" session) t))

(defun renew-session-id ()
  (setf (getf (getf (request-env *request*) :lack.session.options) :change-id) t))

(defun session-id ()
  (getf (getf (request-env *request*) :lack.session.options) :id))

(defun session-login (secret &optional code)
  (let ((result (check-login secret code)))
    (when (eq result t)
      (renew-session-id)
      (setf (gethash "owner" (context :session)) t))
    result))

(defun session-logout ()
  (renew-session-id)
  (remhash "owner" (context :session)))

(defun session-env-owner-p (env)
  (let ((session (getf env :lack.session)))
    (and session (gethash "owner" session) t)))

(defun versioned-segments (path)
  (let ((segments (remove "" (uiop:split-string (or path "") :separator "/") :test #'string=)))
    (and (equal (first segments) "v1") (rest segments))))

(defun named-space (path)
  (first (versioned-segments path)))

(defun admin-target (path)
  (let ((segments (versioned-segments path)))
    (if (equal segments '("me"))
        :me
        (first segments))))

(defun unauthorized (message)
  (json-response 401 (error-object "unauthorized" message) :www-authenticate "Bearer"))

(defun calling-space ()
  (space-for-management-key (bearer-token (request-env *request*))))

(defun cross-origin-write-p (env)
  (let ((headers (getf env :headers)))
    (and (member (getf env :request-method) '(:post :put :patch :delete))
         (not (origin-allowed-p (gethash "origin" headers) (gethash "referer" headers) (gethash "host" headers))))))

(defun same-origin-writes-middleware (reject)
  (lambda (app)
    (lambda (env)
      (if (cross-origin-write-p env)
          (funcall reject)
          (funcall app env)))))

(defun admin-auth-middleware ()
  (lambda (app)
    (lambda (env)
      (let* ((key (bearer-token env))
             (space (space-for-management-key key))
             (target (admin-target (getf env :path-info))))
        (cond ((null space)
               (unauthorized "Send a management key as a Bearer token"))
              ((null target)
               (json-response 404 (no-endpoint)))
              ((not (or (eq target :me) (string= target space)))
               (json-response 403 (error-object "forbidden"
                                                (format nil "This management key only reaches space ~a" space))))
              (t (let ((*actor* (let ((label (management-key-label key)))
                                  (if label (key-actor label) "unknown"))))
                   (funcall app env))))))))

(defun html-forbidden (message)
  (list 403 (list :content-type "text/html; charset=utf-8")
        (list (format nil "<p class=\"text-sm text-danger\">~a</p>" message))))

(defvar *public-paths* (make-hash-table :test 'equal))

(defun public-path (url)
  (setf (gethash (subseq url 0 (position #\? url)) *public-paths*) t)
  url)

(defun public-path-p (path)
  (and (gethash path *public-paths*) t))

(defun page-request-p (env)
  (equal (gethash "n-request" (getf env :headers)) "true"))

(defun login-location (env)
  (let* ((referer (gethash "referer" (getf env :headers)))
         (current (and referer (handler-case (uri referer) (uri-error () nil))))
         (next (and current (render-uri (make-uri :path (or (uri-path current) "/") :query (uri-query current))))))
    (if (and next (string/= next "/"))
        (render-uri (make-uri :path "/login" :query `(("next" . ,next))))
        "/login")))

(defun public-request-p (env)
  (let ((path (handler-case (url-decode (or (uri-path (uri (getf env :request-uri))) ""))
                (uri-error () nil)
                (character-decoding-error () nil))))
    (and path (public-path-p path))))

(defun page-requests-only-middleware ()
  (lambda (app)
    (lambda (env)
      (if (page-request-p env)
          (funcall app env)
          (list 400 (list :content-type "text/plain; charset=utf-8") (list "Bad Request"))))))

(defun session-ended (login)
  (render-to-string
   (hsx (~toast :kind :error :clickable t :on-init "koya.closeDialogs()"
                :message (hsx (<> (say-inline "The session has ended. ~a, then try again here."
                                             (hsx (a :href login :target "_blank" :rel "noopener"
                                                     :class "font-semibold underline"
                                                    (say "Log in in a new tab"))))))))))

(defun action-session-middleware ()
  (lambda (app)
    (lambda (env)
      (if (session-env-owner-p env)
          (funcall app env)
          (list 401 (list :content-type "text/html; charset=utf-8")
                (list (session-ended (login-location env))))))))

(defun action-actor-middleware ()
  (lambda (app)
    (lambda (env)
      (if (session-env-owner-p env)
          (let ((*actor* +owner+))
            (funcall app env))
          (funcall app env)))))

(defun actions-auth-middleware ()
  (mw-every (page-requests-only-middleware)
            (mw-except #'public-request-p (action-session-middleware))
            (same-origin-writes-middleware (lambda () (html-forbidden (say "Cross-origin request rejected."))))
            (action-actor-middleware)))

(defun api-key-kind (path)
  (if (equal (second (versioned-segments path)) "inquiries")
      (list :space #'space-for-inquiry-key :missing "Send an inquiry key as a Bearer token"
            :invalid "Invalid inquiry key" :elsewhere "Inquiry key does not belong to this space")
      (list :space #'space-for-delivery-key :missing "Send a delivery key as a Bearer token"
            :invalid "Invalid delivery key" :elsewhere "Delivery key does not belong to this space")))

(defun delivery-auth-middleware ()
  (lambda (app)
    (lambda (env)
      (let* ((kind (api-key-kind (getf env :path-info)))
             (key (bearer-token env))
             (key-space (funcall (getf kind :space) key)))
        (cond ((null key)
               (unauthorized (getf kind :missing)))
              ((null key-space)
               (unauthorized (getf kind :invalid)))
              ((null (named-space (getf env :path-info)))
               (json-response 404 (no-endpoint)))
              ((string/= (named-space (getf env :path-info)) key-space)
               (json-response 403 (error-object "forbidden" (getf kind :elsewhere))))
              (t (funcall app env)))))))

(defun local-path-p (path)
  (and (stringp path)
       (plusp (length path))
       (char= (char path 0) #\/)
       (not (and (> (length path) 1) (char= (char path 1) #\/)))
       (notany (lambda (c) (or (char< c #\Space) (char= c #\\))) path)))

(defun path-and-query (url)
  (let ((uri (uri url)))
    (render-uri (make-uri :path (or (uri-path uri) "/") :query (uri-query uri)))))

(defun page-login-location (env)
  (let ((next (handler-case (path-and-query (getf env :request-uri)) (uri-error () nil))))
    (if (and (local-path-p next) (string/= next "/"))
        (render-uri (make-uri :path "/login" :query `(("next" . ,next))))
        "/login")))

(defun page-session-middleware ()
  (lambda (app)
    (lambda (env)
      (if (session-env-owner-p env)
          (funcall app env)
          (list 302 (list :location (page-login-location env)) '())))))

(defun pages-auth-middleware ()
  (mw-except #'public-request-p (page-session-middleware)))
