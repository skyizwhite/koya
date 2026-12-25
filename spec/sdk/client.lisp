(defpackage #:koya-spec/sdk/client
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/schema #:with-two-factor)
  (:import-from #:koya-spec/server/places #:free-port)
  (:import-from #:koya-server #:start #:stop)
  (:import-from #:koya-server/usecases/keys #:create-delivery-key #:create-management-key)
  (:import-from #:koya-server/usecases/webhooks #:*webhook-async*)
  (:import-from #:koya-spec/server/fake-webhooks #:*webhook-sender*)
  (:import-from #:koya-spec/server/overrides #:override #:restore-overrides)
  (:import-from #:koya-server/web/app #:*app*)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-sdk/config #:defmodel #:clear-schema)
  (:import-from #:koya-core/schema #:schema-models #:model-name)
  (:import-from #:koya-sdk/client
                #:configure #:koya-error #:koya-error-status #:koya-error-code #:koya-error-message
                #:koya-unreachable #:koya-unreachable-cause #:pull #:get-list
                #:get-list-content #:get-list-content-by-slug #:get-object #:admin-get-list
                #:admin-get-list-content #:admin-get-list-content-by-slug
                #:admin-create-list-content #:admin-update-list-content #:admin-publish-list-content
                #:admin-unpublish-list-content #:admin-discard-list-content-draft
                #:admin-delete-list-content #:admin-list-content-draft-key #:list-delivery-keys
                #:delete-delivery-key #:webhook-secret #:list-media #:get-media #:upload-media
                #:update-media #:delete-media #:deploy #:admin-get-object #:admin-update-object
                #:admin-publish-object #:admin-unpublish-object #:admin-discard-object-draft
                #:admin-object-draft-key #:me #:*management-key*)
  (:import-from #:koya-spec/server/usecases/media #:png-bytes #:media-root)
  (:import-from #:usocket #:socket-connect #:socket-close #:socket-error
                #:socket-listen #:socket-accept #:socket-stream #:get-local-port)
  (:import-from #:bordeaux-threads-2 #:make-thread #:join-thread)
  (:import-from #:koya-server/usecases/ports/inquiries #:insert-inquiry)
  (:import-from #:koya-server/domain/inquiry #:make-inquiry))
(in-package #:koya-spec/sdk/client)

(defvar *port*)
(defparameter *secret* "client-test-secret-long-enough-to-log-in")

(defun wait-for-server (port)
  (loop :repeat 200
        :do (handler-case (progn (socket-close (socket-connect "127.0.0.1" port))
                                 (return))
              (socket-error () (sleep 0.05)))
        :finally (error "Nothing listens on port ~a" port)))

(defun declare-site ()
  (clear-schema)
  (defmodel blog (:kind :list)
    (title :text :required t)
    (slug :slug)
    (body :richtext)
    (tags :reference :model tag :many t)
    (cover :media))
  (defmodel tag (:kind :list :label name)
    (name :text :required t))
  (defmodel about (:kind :object)
    (body :richtext)))

(setup
  (setf *port* (free-port))
  (override "KOYA_SECRET" *secret*)
  (override "KOYA_MEDIA_DIR" (namestring (media-root)))
  (override "KOYA_BASE_URL" (format nil "http://127.0.0.1:~a" *port*))
  (override '*webhook-async* nil)
  (override '*webhook-sender* (lambda (url payload headers) (declare (ignore url payload headers))))
  (setf *app* nil)
  (dolist (name '(koya-sdk/client:*base-url* koya-sdk/client:*management-key* koya-sdk/client:*delivery-key*
                  koya-sdk/client:*space*))
    (override name nil))
  (start :server :woo :port *port* :db ":memory:")
  (wait-for-server *port*)
  (create-space "website")
  (configure :base-url (format nil "http://127.0.0.1:~a" *port*)
             :management-key (create-management-key "website" :label "client")
             :space "website")
  (declare-site))

(teardown
  (stop)
  (clear-schema)
  (setf *app* nil)
  (restore-overrides))

(deftest deploy-plan-pull
  (let ((changes (koya-sdk/client:plan :stream (make-broadcast-stream))))
    (ok (= (length changes) 10) "everything is new"))
  (let ((applied (deploy :stream (make-broadcast-stream))))
    (ok (= (length applied) 10)))
  (ok (null (koya-sdk/client:plan :stream (make-broadcast-stream))) "nothing left to change")
  (let ((remote (pull)))
    (ok (equal (mapcar #'model-name (schema-models remote)) '("blog" "tag" "about"))))
  (testing "a management key reaches its own space and no other"
    (let ((e (handler-case (pull :space "other") (koya-error (e) e))))
      (ok (= (koya-error-status e) 403))
      (ok (string= (koya-error-code e) "forbidden"))))
  (testing "destructive push without confirmation is refused"
    (unwind-protect
         (progn
           (clear-schema)
           (defmodel blog (:kind :list) (title :text :required t))
           (ok (null (deploy :confirm nil :stream (make-broadcast-stream))))
           (ok (deploy :force t :stream (make-broadcast-stream))))
      (declare-site)
      (deploy :force t :stream (make-broadcast-stream)))))

(deftest a-deploy-asks-before-it-destroys-and-says-what-does-not-fit
  (flet ((answering (answer thunk)
           (let ((*query-io* (make-two-way-stream (make-string-input-stream (format nil "~a~%" answer))
                                                  (make-broadcast-stream))))
             (funcall thunk))))
    (unwind-protect
         (progn
           (clear-schema)
           (defmodel blog (:kind :list) (title :text :required t))
           (let ((said (make-string-output-stream)))
             (ok (null (answering "n" (lambda () (deploy :stream said)))) "a no applies nothing")
             (ok (search "The deploy contains destructive changes:" (get-output-stream-string said))
                 "after saying what would be destroyed")
             (ok (= (length (schema-models (pull))) 3) "and the space is untouched"))
           (ok (answering "y" (lambda () (deploy :stream (make-broadcast-stream)))) "a yes applies them")
           (ok (= (length (schema-models (pull))) 1)))
      (declare-site)
      (deploy :force t :stream (make-broadcast-stream))))
  (let ((tag (admin-create-list-content 'tag '(:name "lisp") :publish t))
        (post (admin-create-list-content 'blog '(:title "Hello"))))
    (unwind-protect
         (progn
           (clear-schema)
           (declare-site)
           (defmodel tag (:kind :list :label name) (name :text :required t :max-length 2))
           (defmodel blog (:kind :list)
             (title :text :required t :max-length 2)
             (slug :slug)
             (body :richtext)
             (tags :reference :model tag :many t)
             (cover :media))
           (let* ((said (make-string-output-stream))
                  (e (handler-case (progn (deploy :force t :stream said) nil) (koya-error (e) e)))
                  (text (get-output-stream-string said)))
             (ok (and e (= (koya-error-status e) 409) (string= (koya-error-code e) "contents_do_not_fit"))
                 "a deploy that stored contents do not fit is refused even with force, and the refusal is signalled")
             (ok (search "The deploy is refused: these contents or inquiries do not fit it yet:" text) "after saying so")
             (ok (search (format nil "lisp (~a) name (" (getf tag :id)) text)
                 "naming each content by its label and id, and the field that does not fit")
             (ok (search (format nil "    ~a title (" (getf post :id)) text) "or by its id alone in a model without a label")
             (ng (search "Applied" text))))
      (admin-delete-list-content 'tag (getf tag :id))
      (admin-delete-list-content 'blog (getf post :id))
      (declare-site)
      (deploy :force t :stream (make-broadcast-stream))))
  (unwind-protect
       (with-two-factor
         (defmodel contact (:kind :inquiry :label email :statuses ("New" "Done")) (email :text))
         (deploy :stream (make-broadcast-stream))
         (insert-inquiry (make-inquiry :id "inq1" :space "website" :model "contact" :status "Done"
                                       :data '(:email "a@example.com")
                                       :created-at "2026-12-23T00:00:00.000Z" :updated-at "2026-12-23T00:00:00.000Z"))
         (defmodel contact (:kind :inquiry :label email :statuses ("New")) (email :text))
         (let ((said (make-string-output-stream)))
           (handler-case (deploy :force t :stream said) (koya-error () nil))
           (ok (search "    a@example.com (inq1) status: is \"Done\"" (get-output-stream-string said))
               "an inquiry at a status taken away is named with no version, since it has none")))
    (declare-site)
    (deploy :force t :stream (make-broadcast-stream))))

(deftest contents-and-delivery
  (configure :delivery-key (create-delivery-key "website" :label "client"))
  (let* ((tag (admin-create-list-content 'tag '(:name "lisp") :publish t))
         (post (admin-create-list-content 'blog (list :title "Hello" :body "# Hi" :tags (list (getf tag :id))))))
    (ok (string= (getf tag :status) "published"))
    (ok (string= (getf post :status) "draft"))
    (ok (null (getf (get-list 'blog) :contents)) "draft not delivered")
    (let ((published (admin-publish-list-content 'blog (getf post :id))))
      (ok (string= (getf published :status) "published"))
      (ok (string= (getf (getf published :published) :body) "# Hi")))
    (let ((list (get-list 'blog :query '(:limit 5 :orders "-publishedAt" :include ("tags")))))
      (ok (= (getf list :total-count) 1))
      (ok (= (getf list :limit) 5))
      (let ((item (first (getf list :contents))))
        (ok (string= (getf item :title) "Hello"))
        (ok (string= (getf (first (getf item :tags)) :name) "lisp") "included references expand into plists")
        (ok (getf item :published-at))))
    (ok (stringp (first (getf (get-list-content 'blog (getf post :id)) :tags))) "references are ids by default")
    (let ((item (get-list-content 'blog (getf post :id) :query '(:fields "title"))))
      (ok (equal (sort (loop :for k :in item :by #'cddr :collect k) #'string<)
                 '(:created-at :id :published-at :revised-at :title :updated-at))
          "fields narrows the data, and the system fields stay"))
    (testing "an unpublished draft previews with a nil publishedAt"
      (let* ((draft (admin-create-list-content 'blog '(:title "Only a draft")))
             (item (get-list-content 'blog (getf draft :id) :query (list :draft-key (getf draft :draft-key)))))
        (ok (string= (getf item :title) "Only a draft"))
        (ok (member :published-at item) "key is present")
        (ok (null (getf item :published-at)) "but nil, not the null symbol")
        (admin-delete-list-content 'blog (getf draft :id))))
    (testing "drafts and preview"
      (admin-update-list-content 'blog (getf post :id) '(:title "Hello v2"))
      (ok (string= (getf (get-list-content 'blog (getf post :id)) :title) "Hello"))
      (let ((key (admin-list-content-draft-key 'blog (getf post :id))))
        (ok (string= (getf (get-list-content 'blog (getf post :id) :query (list :draft-key key)) :title) "Hello v2")))
      (ok (string= (getf (admin-get-list-content 'blog (getf post :id)) :status) "published+draft"))
      (ok (= (getf (admin-get-list 'blog) :total-count) 1)))
    (testing "a list content is read by its slug"
      (admin-update-list-content 'blog (getf post :id) '(:slug "hello"))
      (admin-publish-list-content 'blog (getf post :id))
      (admin-update-list-content 'blog (getf post :id) '(:slug "hello-v2"))
      (ok (string= (getf (get-list-content-by-slug 'blog "hello") :id) (getf post :id)) "by its published slug")
      (let ((key (admin-list-content-draft-key 'blog (getf post :id))))
        (ok (string= (getf (get-list-content-by-slug 'blog "hello-v2" :query (list :draft-key key)) :slug) "hello-v2")
            "its draft's slug previews with its draft key"))
      (ok (string= (getf (admin-get-list-content-by-slug 'blog "hello-v2") :id) (getf post :id))
          "the admin API finds it by either slug")
      (flet ((status (thunk) (handler-case (progn (funcall thunk) nil) (koya-error (e) (koya-error-status e)))))
        (ok (eql (status (lambda () (get-list-content-by-slug 'blog "nothing"))) 404) "a slug no content holds is not found")
        (ok (eql (status (lambda () (admin-get-list-content-by-slug 'blog "nothing"))) 404)))
      (admin-discard-list-content-draft 'blog (getf post :id)))
    (testing "object model"
      (ok (string= (getf (admin-update-object 'about '(:body "about")) :status) "draft") "the first save makes its content")
      (ok (string= (getf (admin-publish-object 'about) :status) "published"))
      (ok (string= (getf (get-object 'about) :body) "about"))
      (admin-update-object 'about '(:body "about v2"))
      (ok (string= (getf (get-object 'about :query (list :draft-key (admin-object-draft-key 'about))) :body) "about v2"))
      (ok (string= (getf (admin-get-object 'about) :status) "published+draft"))
      (ok (string= (getf (admin-discard-object-draft 'about) :status) "published"))
      (ok (string= (getf (getf (admin-publish-object 'about :data '(:body "given")) :published) :body) "given"))
      (ok (string= (getf (admin-unpublish-object 'about) :status) "draft")))
    (testing "errors become koya-error"
      (let ((e (handler-case (get-list-content 'blog "01ARZ3NDEKTSV4RRFFQ69G5FAV") (koya-error (e) e))))
        (ok (= (koya-error-status e) 404))
        (ok (string= (koya-error-code e) "not_found")))
      (let ((e (handler-case (admin-create-list-content 'blog '(:body "no title")) (koya-error (e) e))))
        (ok (= (koya-error-status e) 422))
        (ok (string= (koya-error-code e) "validation_failed"))))
    (testing "discard a draft"
      (ok (string= (getf (admin-update-list-content 'blog (getf post :id) '(:title "Scratch")) :status) "published+draft"))
      (ok (string= (getf (admin-discard-list-content-draft 'blog (getf post :id)) :status) "published")))
    (testing "unpublish and delete"
      (ok (string= (getf (admin-unpublish-list-content 'blog (getf post :id)) :status) "draft"))
      (ok (getf (admin-delete-list-content 'blog (getf post :id)) :deleted))
      (ok (= (getf (admin-get-list 'blog) :total-count) 0)))
    (testing "import with explicit dates"
      (let ((imported (admin-create-list-content 'tag '(:name "imported") :publish t
                                      :created-at "2024-12-31T00:00:00.000Z"
                                      :updated-at "2025-01-03T00:00:00.000Z"
                                      :published-at "2025-01-02T03:04:05.000Z"
                                      :revised-at "2025-01-02T04:00:00.000Z")))
        (ok (string= (getf imported :created-at) "2024-12-31T00:00:00.000Z"))
        (ok (string= (getf imported :updated-at) "2025-01-03T00:00:00.000Z"))
        (ok (string= (getf imported :published-at) "2025-01-02T03:04:05.000Z"))
        (ok (string= (getf imported :revised-at) "2025-01-02T04:00:00.000Z"))
        (ok (string= (getf (get-list-content 'tag (getf imported :id)) :name) "imported"))))
    (testing "webhook secret"
      (ok (= (length (webhook-secret)) 48)))
    (testing "media"
      (let ((file (merge-pathnames "client-upload.png" (media-root))))
        (ensure-directories-exist file)
        (with-open-file (out file :direction :output :element-type '(unsigned-byte 8) :if-exists :supersede)
          (write-sequence (png-bytes 6 4) out))
        (let ((media (upload-media file :alt "Uploaded")))
          (ok (string= (getf media :filename) "client-upload.png"))
          (ok (= (getf media :width) 6))
          (ok (search "/media/website/" (getf media :url)))
          (ok (= (getf (list-media) :total-count) 1))
          (ok (= (getf (get-media (getf media :id)) :references) 0))
          (ok (string= (getf (update-media (getf media :id) :alt "Changed") :alt) "Changed"))
          (let ((post (admin-create-list-content 'blog (list :title "Covered" :cover (getf media :id)) :publish t)))
            (ok (string= (getf (getf (get-list-content 'blog (getf post :id)) :cover) :alt) "Changed")
                "delivery expands :media into a plist")
            (ok (= (getf (get-media (getf media :id)) :references) 1))
            (admin-delete-list-content 'blog (getf post :id)))
          (ok (getf (delete-media (getf media :id)) :deleted))
          (ok (= (getf (list-media) :total-count) 0)))))
    (testing "delivery keys"
      (ok (= (length (list-delivery-keys)) 1))
      (multiple-value-bind (key id) (koya-sdk/client:create-delivery-key :label "extra")
        (ok (stringp key))
        (ok (= (length (list-delivery-keys)) 2))
        (delete-delivery-key id)
        (ok (= (length (list-delivery-keys)) 1))))))

(deftest me-names-the-keys-space-and-the-servers-version
  (ok (equal (me) (list :space "website" :version (asdf:component-version (asdf:find-system "koya-server")))))
  (let ((*management-key* "koya_mgmt_unknown"))
    (let ((e (handler-case (progn (me) nil) (koya-error (e) e))))
      (ok (and e (= (koya-error-status e) 401)) "a key the server does not know is refused"))))

(deftest a-missing-setting-names-its-variable
  (let ((saved (uiop:getenv "KOYA_URL"))
        (koya-sdk/client:*base-url* nil))
    (sb-posix:unsetenv "KOYA_URL")
    (unwind-protect
         (let ((message (handler-case (progn (get-list 'blog) nil)
                          (error (e) (princ-to-string e)))))
           (ok (search "set koya-sdk:*base-url* or KOYA_URL" message)
               "the message names the variable to set, not its value"))
      (when saved (setf (uiop:getenv "KOYA_URL") saved)))))

(defun answer-once (reply &key (wait 0))
  (let* ((listener (socket-listen "127.0.0.1" 0 :reuse-address t :element-type 'character))
         (port (get-local-port listener)))
    (values (format nil "http://127.0.0.1:~a" port)
            (make-thread
             (lambda ()
               (unwind-protect
                    (let* ((connection (socket-accept listener))
                           (stream (socket-stream connection))
                           (length 0))
                      (loop :for line := (string-right-trim '(#\Return) (read-line stream nil ""))
                            :until (string= line "")
                            :when (uiop:string-prefix-p "content-length:" (string-downcase line))
                              :do (setf length (parse-integer line :start 15)))
                      (dotimes (i length) (read-char stream))
                      (when reply
                        (write-string reply stream)
                        (force-output stream))
                      (sleep wait)
                      (socket-close connection))
                 (socket-close listener)))))))

(defun closed-port-url ()
  (let* ((listener (socket-listen "127.0.0.1" 0 :reuse-address t))
         (port (get-local-port listener)))
    (socket-close listener)
    (format nil "http://127.0.0.1:~a" port)))

(defun crlf-lines (&rest lines)
  (format nil "~{~a~c~c~}" (loop :for line :in lines :append (list line #\Return #\Newline))))

(defun signalled-at (base-url thunk)
  (let ((koya-sdk/client:*base-url* base-url))
    (handler-case (progn (funcall thunk) nil) (error (e) e))))

(deftest (no-answer-is-koya-unreachable :marks (:slow))
  (testing "a refused connection"
    (let* ((dexador:*default-connect-timeout* 1)
           (url (closed-port-url))
           (e (signalled-at url (lambda () (get-list-content 'blog "x" :query '(:draft-key "secret-draft-key"))))))
      (ok (typep e 'koya-unreachable) "not the socket library's own condition")
      (ng (typep e 'koya-error) "and not koya-error, which is an answer from the server")
      (ok (typep (koya-unreachable-cause e) 'socket-error) "the condition underneath is kept")
      (ok (search url (princ-to-string e)) "the report names the server")
      (ng (search "secret-draft-key" (princ-to-string e)) "and leaves out the path and query, where a draft key may be")))
  (testing "a connection closed with no answer"
    (multiple-value-bind (url receiver) (answer-once nil)
      (ok (typep (signalled-at url (lambda () (get-list 'blog))) 'koya-unreachable))
      (join-thread receiver)))
  (testing "a garbled answer"
    (multiple-value-bind (url receiver) (answer-once (crlf-lines "garbage" ""))
      (ok (typep (signalled-at url (lambda () (get-list 'blog))) 'koya-unreachable))
      (join-thread receiver)))
  (testing "an answer that does not come in time"
    (multiple-value-bind (url receiver) (answer-once nil :wait 3/2)
      (let ((dexador:*default-read-timeout* 1))
        (let ((e (signalled-at url (lambda () (get-list 'blog)))))
          (ok (typep e 'koya-unreachable))
          (ok (typep (koya-unreachable-cause e) 'sb-sys:io-timeout) "for the time it took, not the connection closed later")))
      (join-thread receiver)))
  (testing "a status that is no HTTP status"
    (multiple-value-bind (url receiver)
        (answer-once (crlf-lines "HTTP/1.1 000 Nothing" "Content-Length: 0" "Connection: close" ""))
      (ok (typep (signalled-at url (lambda () (get-list 'blog))) 'koya-unreachable)
          "not a koya-error, whose status is an HTTP status")
      (join-thread receiver)))
  (testing "a file to upload that is not there is not the server's fault"
    (let ((e (handler-case (progn (upload-media "/nonexistent/koya-spec.png") nil) (error (e) e))))
      (ok (typep e 'file-error))
      (ng (typep e 'koya-unreachable))))
  (testing "nor is a directory given as the file to upload"
    (let ((e (handler-case (progn (upload-media (uiop:getcwd)) nil) (error (e) e))))
      (ok (typep e 'error))
      (ng (typep e 'koya-unreachable))))
  (testing "nor a server URL with no scheme"
    (let ((e (signalled-at "127.0.0.1:1" (lambda () (get-list 'blog)))))
      (ok (typep e 'error))
      (ng (typep e 'koya-unreachable))
      (ok (search "http:// or https://" (princ-to-string e)) "the message says what the URL lacks")))
  (testing "nor a server URL with no host"
    (dolist (url '("http://" "http:example.com" "http:/example.com"))
      (let ((e (signalled-at url (lambda () (get-list 'blog)))))
        (ok (typep e 'error) url)
        (ng (typep e 'koya-unreachable) url)))))

(deftest an-error-answer-not-from-koya-is-http-error
  (dolist (case (list (list "a body that is not JSON" "Content-Length: 11" "Bad Gateway")
                      (list "an empty body" "Content-Length: 0" "")))
    (destructuring-bind (what length body) case
      (testing what
        (multiple-value-bind (url receiver)
            (answer-once (crlf-lines "HTTP/1.1 502 Bad Gateway" "Content-Type: text/plain" length
                                     "Connection: close" "" body))
          (let ((e (signalled-at url (lambda () (get-list 'blog)))))
            (ok (typep e 'koya-error))
            (ok (eql (koya-error-status e) 502))
            (ok (equal (koya-error-code e) "http_error") "the code says it is no error object of koya's")
            (ok (equal (koya-error-message e) "HTTP 502")))
          (join-thread receiver))))))

(deftest a-2xx-answer-that-is-not-json-is-http-error
  (dolist (case (list (list "HTML from something in front of the server"
                            (crlf-lines "HTTP/1.1 200 OK" "Content-Type: text/html" "Content-Length: 15"
                                        "Connection: close" "" "<html></html>"))
                      (list "a body cut off before its end"
                            (crlf-lines "HTTP/1.1 200 OK" "Content-Type: application/json" "Content-Length: 50"
                                        "Connection: close" "" "{\"a\":1"))))
    (destructuring-bind (what reply) case
      (testing what
        (multiple-value-bind (url receiver) (answer-once reply)
          (let ((e (signalled-at url (lambda () (get-list 'blog)))))
            (ok (typep e 'koya-error) "not the JSON library's own condition")
            (ok (eql (koya-error-status e) 200))
            (ok (equal (koya-error-code e) "http_error")))
          (join-thread receiver))))))
