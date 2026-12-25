(defpackage #:koya-spec/server/web/pages/support
  (:use #:cl #:rove)
  (:import-from #:koya-server/usecases/schema #:replace-schema)
  (:import-from #:koya-spec/server/web/requests #:send)
  (:import-from #:koya-server/web/ui/content/editor #:edit-content)
  (:import-from #:koya-server/infra/db/connection #:connect-db #:disconnect-db)
  (:import-from #:koya-server/infra/db/migrations #:migrate)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-spec/server/usecases/media #:media-root #:multipart-body)
  (:import-from #:koya-server/usecases/webhooks #:*webhook-async*)
  (:import-from #:koya-spec/server/fake-webhooks #:*webhook-sender*)
  (:import-from #:koya-spec/server/overrides #:override #:restore-overrides)
  (:import-from #:koya-server/web/app #:*app*)
  (:import-from #:koya-core/schema #:make-field #:make-model #:make-schema)
  (:export #:*secret* #:*cookie* #:*set-cookie* #:blog-model #:request #:location #:request-url #:call-action #:edit #:moved-to #:post-login #:setup-pages #:teardown-pages #:log-in
           #:asked-first #:count-ids #:replaced-url #:bound #:acting #:submitting #:searching #:revealing #:escaped #:count-matches #:list-columns))
(in-package #:koya-spec/server/web/pages/support)

(defparameter *secret* "ui-secret-long-enough-to-log-in-with-it")

(defvar *cookie* nil)

(defvar *set-cookie* nil)

(defun escaped (url)
  (cl-ppcre:regex-replace-all "&" url "&amp;"))

(defun count-matches (needle haystack)
  (loop :for start := 0 :then (+ found (length needle))
        :for found := (search needle haystack :start2 start)
        :while found :count t))

(defun blog-model ()
  (make-model "blog" :list (list (make-field :title :text :required t)
                                 (make-field :slug :slug)
                                 (make-field :body :richtext)
                                 (make-field :featured :boolean)
                                 (make-field :category :select :options '("news" "tech"))
                                 (make-field :labels :select :options '("a" "b") :many t)
                                 (make-field :count :number)
                                 (make-field :when :datetime)
                                 (make-field :cover :media :help "1200x630, shown when the post is shared")
                                 (make-field :related :reference :model "blog" :many t))
              :label :title
              :history t
              :preview-url "https://site.test/blog/{CONTENT_ID}?draft-key={DRAFT_KEY}"
              :public-url "https://site.test/blog/{CONTENT_ID}"))

(defun request (method path &key form multipart json body content-type headers query)
  (multiple-value-bind (content content-type)
      (cond (form (values form "application/x-www-form-urlencoded"))
            (multipart (multipart-body multipart))
            (json (values json "application/json"))
            (t (values body content-type)))
    (multiple-value-bind (status answer response-headers)
        (send method path :query query :content content :content-type content-type
                          :headers (append headers (and *cookie* (list (cons "cookie" *cookie*)))))
      (let ((set-cookie (gethash "set-cookie" response-headers)))
        (when set-cookie
          (setf *set-cookie* set-cookie
                *cookie* (subseq set-cookie 0 (position #\; set-cookie)))))
      (values status (if (pathnamep answer) "" answer) response-headers))))

(defun location (headers) (gethash "location" headers))

(defun request-url (method url &rest args)
  (let ((q (position #\? url)))
    (apply #'request method (subseq url 0 q) :query (and q (subseq url (1+ q))) args)))

(defun edit (path &key form headers)
  (destructuring-bind (s space m model &optional id) (rest (uiop:split-string path :separator "/"))
    (declare (ignore s m))
    (call-action :post (edit-content :space space :model model :id id
                                      :op (or (cdr (assoc "action" form :test #'equal)) "save"))
                 :form (append (remove "action" form :key #'car :test #'equal)
                               (and (null (assoc "updated-at" form :test #'equal)) '(("updated-at" . ""))))
                 :headers headers)))

(defun attribute (string)
  (uiop:frob-substrings (uiop:frob-substrings string '("&") "&amp;") '("\"") "&quot;"))

(defun bound (name js)
  (format nil "~a=\"~a\"" name (attribute js)))

(defun acting (event url code &key confirm)
  (format nil "~a~@[ ~a~] ~a"
          (bound "data-action" url) (and confirm (bound "data-confirm-text" confirm)) (bound event code)))

(defun submitting (url code &key confirm (scope t))
  (format nil "method=\"post\" ~a~@[ ~a~]~:[~; n-scope~] ~a"
          (bound "action" url) (and confirm (bound "data-confirm-text" confirm)) scope (bound "n-on-submit.prevent" code)))

(defun searching (url &key changes-only)
  (format nil "method=\"get\" n-scope=\"koya.search()\" ~a ~a~@[ ~a~] ~a"
          (bound "data-action" url)
          (bound "n-on-submit.prevent" "ask(action, $el, true)")
          (and (not changes-only) (bound "n-on-input.debounce300" "ask(action, $el)"))
          (bound "n-on-change" "ask(action, $el)")))

(defun revealing (url)
  (format nil "~a n-on-init=\"koya.reveal(e)\" n-on-revealed=\"$get(action)\""
          (bound "data-action" url)))

(defun moved-to (headers)
  (gethash "n-redirect" headers))

(defun replaced-url (headers)
  (gethash "n-replace-url" headers))

(defun count-ids (html)
  (loop :for start := (search " id=\"" html) :then (search " id=\"" html :start2 (1+ start))
        :while start :count t))

(defun asked-first (body dialog post)
  (let* ((post (bound "action" post))
         (start (search (format nil "<dialog id=\"~a\"" dialog) body))
         (end (and start (search "</dialog>" body :start2 start)))
         (at (search post body)))
    (and (search (format nil "commandfor=\"~a\" command=\"show-modal\"" dialog) body)
         start end at (< start at end)
         (null (search "command=" body :start2 (position #\< body :end at :from-end t) :end2 (position #\> body :start at)))
         (null (search post body :start2 (1+ at))))))

(defun call-action (method url &rest args &key headers &allow-other-keys)
  (apply #'request-url method url
         :headers (append headers '(("n-request" . "true") ("origin" . "http://localhost:3000")))
         (loop :for (k v) :on args :by #'cddr :unless (eq k :headers) :append (list k v))))

(defun setup-pages ()
  (override "KOYA_SECRET" *secret*)
  (override "KOYA_BASE_URL" "http://localhost:3000")
  (override "KOYA_MEDIA_DIR" (namestring (media-root)))
  (override "KOYA_DB_PATH" (namestring (merge-pathnames "koya.db" (media-root))))
  (override '*webhook-async* nil)
  (override '*webhook-sender* (lambda (url payload headers) (declare (ignore url payload headers))))
  (setf *app* nil)
  (connect-db ":memory:")
  (migrate)
  (create-space "website")
  (replace-schema "website"
               (make-schema :models (list (blog-model)
                                          (make-model "about" :object (list (make-field :body :richtext)) :history t)))))

(defun teardown-pages ()
  (disconnect-db)
  (setf *app* nil)
  (restore-overrides))

(defun post-login (&rest args &key form headers)
  (declare (ignore form headers))
  (apply #'call-action :post (koya-server/web/pages/login:log-in) args))

(defun log-in ()
  (setf *cookie* nil)
  (post-login :form `(("secret" . ,*secret*))))

(defun list-columns (body)
  (flet ((texts (regex from to)
           (let ((found '()))
             (cl-ppcre:do-register-groups (text) (regex body (nreverse found)
                                                        :start (search from body) :end (search to body))
               (push text found)))))
    (values (texts "<span class=\"[^\"]*truncate[^\"]*\">([^<]*)</span>" "<thead" "</thead>")
            (texts "<div class=\"line-clamp-2[^\"]*\">([^<]*)</div>" "<tbody" "</tbody>"))))
