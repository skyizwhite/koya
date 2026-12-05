(defpackage #:koya-spec/server/web/lib/http
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/web/api-support
                #:*secret* #:*management-key* #:*api-key* #:request #:admin #:delivery #:setup-api
                #:reset-api)
  (:import-from #:koya-server/web/app #:app)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-server/usecases/keys #:create-management-key)
  (:import-from #:koya-server/infra/db/connection #:disconnect-db)
  (:import-from #:koya-server/web/lib/http #:origin-allowed-p #:param #:integer-param #:integer-text)
  (:import-from #:koya-core/json #:jobject #:jget #:jkeys)
  (:import-from #:alexandria #:alist-hash-table))
(in-package #:koya-spec/server/web/lib/http)

(setup (setup-api))

(teardown (disconnect-db))

(defhook :before (reset-api))

(deftest a-param-is-a-string
  (ok (string= (param '(("q" . "lisp")) "q") "lisp") "text is taken as it is")
  (ok (null (param '(("q" . "")) "q")) "a blank one is none")
  (with-input-from-string (file "lisp")
    (ok (null (param (list (list "q" file "q.txt" "text/plain")) "q"))
        "and so is a file sent under its name")))

(deftest integer-text
  (ok (= (integer-text "42") 42) "is the number the text says")
  (ok (null (integer-text "forty-two")) "or none when it is no number")
  (ok (null (integer-text nil)) "or no text at all"))

(deftest an-integer-param
  (ok (= (integer-param '(("page" . "3")) "page") 3) "is the number its text says")
  (ok (null (integer-param '(("page" . "three")) "page")) "or none when the text is no number")
  (ok (null (integer-param '(("page" . "")) "page")) "or blank")
  (ok (null (integer-param '() "page")) "or missing")
  (with-input-from-string (file "3")
    (ok (null (integer-param (list (list "page" file "page.txt" "text/plain")) "page"))
        "or a file")))

(deftest origin-check
  (flet ((allowed (origin referer host) (origin-allowed-p origin referer host "https://cms.example.com")))
    (ok (allowed nil nil "cms.example.com") "no Origin or Referer: non-browser client")
    (ok (allowed "https://cms.example.com" nil "cms.example.com"))
    (ok (allowed "https://cms.example.com:443" nil "cms.example.com") "default port is dropped")
    (ok (allowed "https://cms.example.com" nil "cms.example.com:443"))
    (ok (allowed "http://localhost:3000" nil "localhost:3000"))
    (ok (allowed "https://cms.example.com" nil "10.0.0.5:3000") "KOYA_BASE_URL behind a proxy")
    (ok (allowed nil "https://cms.example.com/s/website/keys" "cms.example.com") "Referer fallback")
    (ng (allowed "https://evil.example" nil "cms.example.com"))
    (ng (allowed "http://cms.example.com:3000" nil "cms.example.com") "other port is another origin")
    (ng (allowed "null" nil "cms.example.com") "Origin: null is rejected")
    (ng (allowed "garbage" nil "cms.example.com"))
    (ng (allowed "https://evil.example" "https://cms.example.com/" "cms.example.com") "Origin wins over Referer")))

(defun raw-request (method path headers)
  (funcall (app) (list :request-method method :script-name "" :path-info path :query-string nil
                       :server-name "localhost" :server-port 3000 :server-protocol :http/1.1
                       :request-uri path :url-scheme "http" :remote-addr "127.0.0.1"
                       :headers (alist-hash-table headers :test 'equal)
                       :content-type nil :content-length nil :raw-body nil)))

(deftest admin-auth
  (multiple-value-bind (status json) (request :get "/admin/api/v1/me")
    (ok (= status 401))
    (ok (string= (jget json "error" "code") "unauthorized")))
  (destructuring-bind (status headers body) (raw-request :get "/admin/api/v1/me" '(("authorization" . "Bearer wrong")))
    (declare (ignore body))
    (ok (= status 401))
    (ok (string= (getf headers :www-authenticate) "Bearer") "a 401 says how to authenticate"))
  (multiple-value-bind (status) (request :get "/admin/api/v1/me" :headers '(("authorization" . "Bearer wrong")))
    (ok (= status 401)))
  (multiple-value-bind (status) (request :get "/admin/api/v1/me" :headers `(("authorization" . ,(format nil "Bearer ~a" *secret*))))
    (ok (= status 401) "the owner secret logs into the UI; it is not a management key"))
  (ok (= 401 (request :get "/admin/api/v1/me" :headers `(("authorization" . ,(format nil "Bearer ~a" *api-key*)))))
      "nor is a delivery key, though it is sent the same way")
  (multiple-value-bind (status) (request :get "/admin/api/v1/me" :headers '(("authorization" . "Bearer 鍵")))
    (ok (= status 401) "a token that is not even ASCII is just wrong, not an error"))
  (multiple-value-bind (status) (request :get "/api/v1/website/lists/blog" :headers '(("authorization" . "Bearer 鍵")))
    (ok (= status 401)))
  (multiple-value-bind (status json) (admin :get "/admin/api/v1/me")
    (ok (= status 200))
    (ok (string= (jget json "space") "website") "a management key says which space it may reach")
    (ok (equal (sort (jkeys json) #'string<) '("space" "version"))))
  (testing "the key decides, wherever the request comes from"
    (multiple-value-bind (status)
        (request :post "/admin/api/v1/website/schema/plan" :body (jobject "koyaSchema" 1 "models" #())
                 :headers `(("authorization" . ,(format nil "Bearer ~a" *management-key*)) ("origin" . "https://elsewhere.example")))
      (ok (= status 200) "a write from another origin, as a key sends no cookie to forge"))))

(deftest api-cache-control
  (multiple-value-bind (status json raw) (delivery "/api/v1/website/lists/blog")
    (declare (ignore json raw))
    (ok (= status 200)))
  (let ((env (list :request-method :get :script-name "" :path-info "/api/v1/website/lists/blog" :query-string nil
                   :server-name "localhost" :server-port 3000 :server-protocol :http/1.1
                   :request-uri "/api/v1/website/lists/blog" :url-scheme "http" :remote-addr "127.0.0.1"
                   :headers (alist-hash-table `(("authorization" . ,(format nil "Bearer ~a" *api-key*))) :test 'equal)
                   :content-type nil :content-length nil :raw-body nil)))
    (destructuring-bind (status headers body) (funcall (app) env)
      (declare (ignore body))
      (ok (= status 200))
      (ok (string= (getf headers :cache-control) "no-store") "delivery responses are not cached by intermediaries"))))

(deftest delivery-auth
  (multiple-value-bind (status json) (delivery "/api/v1/website/lists/blog" :key nil)
    (ok (= status 401))
    (ok (string= (jget json "error" "code") "unauthorized")))
  (dolist (headers '(() (("authorization" . "Bearer koya_wrong"))))
    (destructuring-bind (status response-headers body) (raw-request :get "/api/v1/website/lists/blog" headers)
      (declare (ignore body))
      (ok (= status 401))
      (ok (string= (getf response-headers :www-authenticate) "Bearer")
          (format nil "a 401 says how to authenticate, ~:[without a key~;with a wrong one~]" headers))))
  (ok (= 401 (request :get "/api/v1/website/lists/blog" :headers `(("x-koya-delivery-key" . ,*api-key*))))
      "a delivery key is a Bearer token, and is read nowhere else")
  (dolist (header (list *api-key* (format nil "Basic ~a" *api-key*) "Bearer" "Bearer " "Bearer    "))
    (ok (= 401 (request :get "/api/v1/website/lists/blog" :headers `(("authorization" . ,header))))
        (format nil "~s is no Bearer token" header)))
  (ok (= 200 (request :get "/api/v1/website/lists/blog" :headers `(("authorization" . ,(format nil "bearer ~a" *api-key*)))))
      "while the scheme is read whatever its case")
  (ok (= 401 (request :get "/api/v1/website/lists/blog" :headers `(("authorization" . ,(format nil "Bearer ~a" *management-key*)))))
      "and a management key is no delivery key")
  (multiple-value-bind (status) (delivery "/api/v1/website/lists/blog" :key "koya_wrong")
    (ok (= status 401)))
  (multiple-value-bind (status json) (delivery "/api/v1/other/lists/blog")
    (ok (= status 403))
    (ok (string= (jget json "error" "code") "forbidden")))
  (multiple-value-bind (status json) (delivery "/api/v1/website/lists/nope")
    (ok (= status 404))
    (ok (string= (jget json "error" "code") "not_found")))
  (multiple-value-bind (status json) (request :get "/api/nothing/here")
    (ok (= status 401) "a path that is no route is refused before it is looked for")
    (ok (string= (jget json "error" "code") "unauthorized")))
  (dolist (path '("/api/foo" "/api" "/api/v1"))
    (multiple-value-bind (status json) (delivery path)
      (ok (= status 404) (format nil "~a names no space, so a key reaches no route there" path))
      (ok (string= (jget json "error" "code") "not_found"))))
  (dolist (path '("/api/foo" "/api/v1" "/admin/api/v1" "/admin/api/foo"))
    (ok (= 401 (request :get path)) (format nil "~a without a key is refused before it is looked for" path)))
  (multiple-value-bind (status json) (request :post "/api/v1/website/lists/blog" :headers `(("authorization" . ,(format nil "Bearer ~a" *api-key*))))
    (ok (= status 404) "a method the route does not take is no route")
    (ok (string= (jget json "error" "code") "not_found")))
  (multiple-value-bind (status json) (delivery "/api/v1/website/lists/blog/1/nothing/here")
    (ok (= status 404))
    (ok (string= (jget json "error" "code") "not_found"))))

(deftest delivery-cors
  (testing "the preflight is answered without a key"
    (destructuring-bind (status headers body)
        (raw-request :options "/api/v1/website/lists/blog"
                     '(("origin" . "https://example.com")
                       ("access-control-request-method" . "GET")
                       ("access-control-request-headers" . "authorization")))
      (declare (ignore body))
      (ok (= status 204))
      (ok (string= (getf headers :access-control-allow-origin) "*"))
      (ok (string= (getf headers :access-control-allow-methods) "GET"))
      (ok (string-equal (getf headers :access-control-allow-headers) "Authorization"))
      (ok (getf headers :access-control-max-age))))
  (testing "every answer can be read by a page on another origin"
    (destructuring-bind (status headers body)
        (raw-request :get "/api/v1/website/lists/blog" `(("origin" . "https://example.com") ("authorization" . ,(format nil "Bearer ~a" *api-key*))))
      (declare (ignore body))
      (ok (= status 200))
      (ok (string= (getf headers :access-control-allow-origin) "*"))
      (ok (string= (getf headers :cache-control) "no-store")))
    (destructuring-bind (status headers body) (raw-request :get "/api/v1/website/lists/blog" '(("origin" . "https://example.com")))
      (declare (ignore body))
      (ok (= status 401))
      (ok (string= (getf headers :access-control-allow-origin) "*") "errors too, so the page sees why")))
  (testing "the admin API stays same-origin"
    (destructuring-bind (status headers body)
        (raw-request :options "/admin/api/v1/me" '(("origin" . "https://example.com") ("access-control-request-method" . "GET")))
      (declare (ignore status body))
      (ng (getf headers :access-control-allow-origin)))
    (destructuring-bind (status headers body)
        (raw-request :get "/admin/api/v1/me" `(("origin" . "https://example.com")
                                            ("authorization" . ,(format nil "Bearer ~a" *management-key*))))
      (declare (ignore body))
      (ok (= status 200))
      (ng (getf headers :access-control-allow-origin)))))

(deftest a-key-outside-its-space
  (multiple-value-bind (status json)
      (request :post "/admin/api/v1/other/schema/plan" :body (jobject "koyaSchema" 1)
               :headers `(("authorization" . ,(format nil "Bearer ~a" *management-key*))
                          ("origin" . "https://evil.example")))
    (ok (= status 403))
    (ok (search "only reaches space website" (jget json "error" "message"))
        "its space is checked before its origin"))
  (multiple-value-bind (status json) (admin :get "/admin/api/v1")
    (ok (= status 404) "the prefix itself names no space, so there is no route")
    (ok (string= (jget json "error" "code") "not_found")))
  (multiple-value-bind (status json) (admin :put "/admin/api/v1/website/lists/blog")
    (ok (= status 404) "a method the route does not take is no route")
    (ok (string= (jget json "error" "code") "not_found"))))

(deftest the-admin-api-is-reached-through-its-version
  (multiple-value-bind (status json) (admin :get "/admin/api/website/schema")
    (ok (= status 404) "a path without the version is no route, even naming the key's own space")
    (ok (string= (jget json "error" "code") "not_found")))
  (ok (= 404 (admin :get "/admin/api/me")) "me without it is no route")
  (ok (= 404 (admin :get "/admin/api/foo")) "nor is any path too short to name a space")
  (ok (= 404 (admin :get "/admin/api/v2/other/schema")) "nor is another version, whatever space it names"))

(deftest the-delivery-api-is-reached-through-its-version
  (multiple-value-bind (status json) (delivery "/api/website/lists/blog")
    (ok (= status 404) "a path without the version is no route, even naming the key's own space")
    (ok (string= (jget json "error" "code") "not_found")))
  (ok (= 404 (delivery "/api/v2/other/lists/blog")) "nor is another version, whatever space it names"))

(deftest a-space-takes-any-name
  (create-space "me")
  (let ((key (create-management-key "me" :label "test")))
    (multiple-value-bind (status json)
        (request :get "/admin/api/v1/me/schema" :headers `(("authorization" . ,(format nil "Bearer ~a" key))))
      (ok (= status 200) "a space named after a route still has its own")
      (ok (jget json "koyaSchema")))
    (multiple-value-bind (status json)
        (request :get "/admin/api/v1/me" :headers `(("authorization" . ,(format nil "Bearer ~a" key))))
      (ok (= status 200))
      (ok (string= (jget json "space") "me") "and the route is still the route"))))

(deftest trailing-slashes-on-the-apis
  (multiple-value-bind (status json) (admin :get "/admin/api/v1/me/")
    (ok (= status 404) "the admin API has one URL for a route, without the slash")
    (ok (string= (jget json "error" "code") "not_found")))
  (ok (= 404 (admin :post "/admin/api/v1/website/lists/blog/" :body (jobject "data" (jobject "title" "x"))))
      "whatever the method")
  (ok (= 401 (request :get "/admin/api/v1/me/")) "but not without a key: nothing is said of what is there")
  (destructuring-bind (status headers body) (funcall (app) (list :request-method :get :script-name "" :path-info "/api/v1/website/lists/blog/"
                                                             :query-string "limit=1" :request-uri "/api/v1/website/lists/blog/?limit=1"
                                                             :server-name "localhost" :server-port 3000 :server-protocol :http/1.1
                                                             :url-scheme "http" :remote-addr "127.0.0.1"
                                                             :headers (alist-hash-table `(("authorization" . ,(format nil "Bearer ~a" *api-key*))) :test 'equal)
                                                             :content-type nil :content-length nil :raw-body nil))
    (declare (ignore body))
    (ok (= status 404) "nor is the delivery API sent anywhere")
    (ok (null (getf headers :location)))
    (ok (string= (getf headers :access-control-allow-origin) "*") "and a page on another origin sees why"))
  (ok (= 401 (delivery "/api/v1/website/lists/blog/" :key nil)) "but not without a key")
  (destructuring-bind (status headers body)
      (funcall (app) (list :request-method :options :script-name "" :path-info "/api/v1/website/lists/blog/"
                           :query-string nil :request-uri "/api/v1/website/lists/blog/"
                           :server-name "localhost" :server-port 3000 :server-protocol :http/1.1
                           :url-scheme "http" :remote-addr "127.0.0.1"
                           :headers (alist-hash-table '(("origin" . "https://example.com")
                                                        ("access-control-request-method" . "GET"))
                                                      :test 'equal)
                           :content-type nil :content-length nil :raw-body nil))
    (declare (ignore body))
    (ok (= status 204) "a preflight is answered whatever the slash")
    (ok (string= (getf headers :access-control-allow-origin) "*"))))
