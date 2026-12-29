(defpackage #:koya-spec/server/web/pages/deploys
  (:use #:cl #:rove)
  (:import-from #:koya-server/usecases/ports/deploys #:list-deploys)
  (:import-from #:koya-server/usecases/schema #:replace-schema)
  (:import-from #:koya-spec/server/web/pages/support
                #:replaced-url #:count-matches #:post-login #:*secret* #:*cookie* #:request #:call-action #:setup-pages #:teardown-pages #:log-in)
  (:import-from #:koya-server/web/pages/s/<space>/deploys #:browse-deploys)
  (:import-from #:koya-server/usecases/ports/spaces #:delete-space)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-server/usecases/keys #:create-management-key)
  (:import-from #:koya-server/usecases/settings #:set-display-language)
  (:import-from #:koya-core/schema #:make-field #:make-model #:make-schema)
  (:import-from #:koya-core/json #:to-json)
  (:import-from #:koya-core/schema-json #:schema->jobject)
  (:import-from #:koya-server/domain/deploy #:deploy-by))
(in-package #:koya-spec/server/web/pages/deploys)

(setup (setup-pages) (log-in))

(defun summary-of (body opened)
  (let* ((at (search opened body))
         (start (search "<summary" body :from-end t :end2 at)))
    (subseq body start (search "</summary>" body :start2 start))))

(teardown (teardown-pages))

(deftest deploys-page
  (setf *cookie* nil)
  (post-login :form `(("secret" . ,*secret*)))
  (create-space "deployed")
  (replace-schema "deployed"
               (make-schema :models (list (make-model "post" :list (list (make-field :title :text)
                                                                         (make-field :lede :text)))))
               :by "key:ci")
  (replace-schema "deployed"
               (make-schema :models (list (make-model "post" :list (list (make-field :title :text :required t))))))
  (unwind-protect
       (progn
         (multiple-value-bind (status body) (request :get "/s/deployed/deploys")
           (ok (= status 200))
           (ok (search "Schema Deploys" body))
           (ok (search "2 deploys, the newest 100 kept." body))
           (testing "each change is the line plan prints, coloured by what it does"
             (ok (search "<div class=\"text-ok\">+ post.title (text)" body) "something new is green")
             (ok (search "<div class=\"text-ok\">+ post (list)" body))
             (ok (search "<div class=\"text-danger\">! - post.lede (text)" body)
                 "a change that takes stored content away is red")
             (ok (search "<div class=\"text-muted\">~ post.title options tightened (required none -&gt; true)" body)
                 "and a tightened option, which the server checks against what is stored, says which option moved"))
           (testing "each deploy is a row that opens on its changes"
             (ok (= 2 (count-matches "<details" body)) "one row a deploy, closed")
             (ng (search "<details open" body))
             (ok (search "text-danger\">destructive</span>" (summary-of body ">2 changes</span></p>"))
                 "the row of a destructive deploy says so before it is opened")
             (ng (search "destructive" (summary-of body ">3 changes</span>")) "and a row that took nothing away does not"))
           (testing "and an opened row says how much it changed and from where"
             (ok (search ">2 changes</span></p>" body) "a deploy that named nobody says only how much")
             (ok (search ">3 changes</span><span>via API (ci)</span></p>" body)
                 "how much and from where are apart, so a narrow row breaks between them, and a stored key:ci is read out in words")
             (ng (search "management" (subseq body (search "id=\"deploys\"" body)))
                 "a key needs no more name than that: only a management key deploys")))
         (testing "a deploy with no key behind it was made in the admin UI"
           (replace-schema "deployed"
                        (make-schema :models (list (make-model "post" :list (list (make-field :title :text :required t)
                                                                                  (make-field :body :richtext)))))
                        :by "owner")
           (multiple-value-bind (status body) (request :get "/s/deployed/deploys")
             (ok (= status 200))
             (ok (search ">1 change</span><span>via Admin UI</span></p>" body) "and is named as such")))
         (testing "a deploy that came with an import or a copy says so beside where it was made"
           (replace-schema "deployed"
                           (make-schema :models (list (make-model "post" :list (list (make-field :title :text :required t)))))
                           :by "owner" :via "import")
           (replace-schema "deployed"
                           (make-schema :models (list (make-model "post" :list (list (make-field :title :text :required t)
                                                                                     (make-field :lede :text)))))
                           :by "owner" :via "duplicate:website")
           (let ((body (nth-value 1 (request :get "/s/deployed/deploys"))))
             (ok (search ">via Admin UI (imported)</span>" body))
             (ok (search ">via Admin UI (duplicated from website)</span>" body)))
           (unwind-protect
                (progn
                  (set-display-language "ja")
                  (ok (search ">管理画面から（インポート）</span>" (nth-value 1 (request :get "/s/deployed/deploys")))
                      "after the whole of where it was made, which Japanese ends with a particle"))
             (set-display-language "en")))
         (multiple-value-bind (status) (request :get "/s/nope/deploys")
           (ok (= status 404))))
    (delete-space "deployed"))
  (testing "a space that has never been deployed to says so"
    (create-space "quiet")
    (unwind-protect
         (multiple-value-bind (status body) (request :get "/s/quiet/deploys")
           (ok (= status 200))
           (ok (search "Nothing has been deployed yet." body)))
      (delete-space "quiet"))))

(deftest a-deploy-names-whoever-was-authorised

  (setf *cookie* nil)
  (post-login :form `(("secret" . ,*secret*)))
  (create-space "witnessed")
  (let ((key (create-management-key "witnessed" :label "ci")))
    (unwind-protect
         (let ((body (to-json (schema->jobject
                               (make-schema :models (list (make-model "post" :list
                                                                     (list (make-field :title :text)))))))))
           (multiple-value-bind (status)
               (request :put "/admin/api/v1/witnessed/schema" :json body
                        :headers `(("origin" . "http://localhost:3000")
                                   ("authorization" . ,(format nil "Bearer ~a" key))))
             (ok (= status 200)))
           (ok (string= (deploy-by (first (list-deploys "witnessed"))) "key:ci")
               "a session and a key together is the key deploying: the admin API knows no session"))
      (delete-space "witnessed")))
  (testing "and a key on its own is named by its label"
    (create-space "by-key")
    (let ((key (create-management-key "by-key" :label "ci")))
      (unwind-protect
           (let ((body (to-json (schema->jobject
                                 (make-schema :models (list (make-model "post" :list
                                                                       (list (make-field :title :text)))))))))
             (setf *cookie* nil)
             (multiple-value-bind (status)
                 (request :put "/admin/api/v1/by-key/schema" :json body
                          :headers `(("origin" . "http://localhost:3000")
                                     ("authorization" . ,(format nil "Bearer ~a" key))))
               (ok (= status 200)))
             (ok (string= (deploy-by (first (list-deploys "by-key"))) "key:ci")))
        (delete-space "by-key")))))

(deftest deploys-are-paged-in-place
  (log-in)
  (multiple-value-bind (status body headers) (call-action :get (browse-deploys :space "website" :page 1))
    (ok (= status 200))
    (ok (search "id=\"deploys\"" body))
    (ng (search "<html" body))
    (ok (string= (replaced-url headers) "/s/website/deploys")))
  (ok (string= (replaced-url (nth-value 2 (call-action :get (browse-deploys :space "website" :page 9))))
               "/s/website/deploys")
      "a page past the end is the last one")
  (ok (= 404 (call-action :get (browse-deploys :space "nope")))))
