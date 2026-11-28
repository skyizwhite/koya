(defpackage #:koya-spec/server/web/pages/space
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/web/pages/support
                #:request #:call-action #:setup-pages #:log-in #:moved-to #:asked-first #:blog-model)
  (:import-from #:koya-server/infra/db/connection #:disconnect-db)
  (:import-from #:koya-server/web/pages/index #:duplicate-space-action)
  (:import-from #:koya-server/web/pages/s/<space>/index #:sync-space-action)
  (:import-from #:koya-server/usecases/spaces #:remove-space)
  (:import-from #:koya-server/usecases/schema #:replace-schema)
  (:import-from #:koya-server/usecases/ports/spaces #:find-model)
  (:import-from #:koya-server/usecases/contents #:create)
  (:import-from #:koya-server/domain/content #:content-id)
  (:import-from #:koya-spec/server/stored #:stored-content)
  (:import-from #:koya-core/schema #:make-schema #:make-model #:make-field))
(in-package #:koya-spec/server/web/pages/space)

(setup (setup-pages) (log-in))

(teardown (disconnect-db))

(defun duplicate (name &rest more)
  (call-action :post (duplicate-space-action)
               :form (list* '("source" . "website") (cons "name" name) more)))

(deftest a-copy-is-made-to-sync-from-the-duplicate-dialog
  (let ((body (nth-value 1 (request :get "/"))))
    (ok (search "<input type=\"checkbox\" name=\"sync\"" body) "the dialog has a box to enable sync"))
  (ok (= 200 (duplicate "plain")))
  (ok (= 200 (duplicate "dev" '("sync" . "on"))))
  (testing "a copy made without it has no sync"
    (let ((body (nth-value 1 (request :get "/s/plain"))))
      (ng (search "Sync" body))
      (ng (search "sync-space" body))))
  (testing "one made with it names its origin and offers the sync behind a dialog"
    (let ((body (nth-value 1 (request :get "/s/dev"))))
      (ok (search "<span class=\"text-sm font-normal text-muted\">fork of <a href=\"/s/website\"" body)
          "beside its name, linking to the origin")
      (ng (search "<section class=\"mb-8 rounded-md" body) "in no section of its own")
      (ok (asked-first body "sync-space" (sync-space-action :space "dev")))
      (ok (search "commandfor=\"sync-space\" command=\"show-modal\" class=\"btn\">" body) "a button on")
      (ok (< (search "/s/dev/keys" body) (search "commandfor=\"sync-space\"" body) (search "/s/dev/export" body))
          "between Keys and Export")))
  (testing "nor has the origin"
    (ng (search "sync-space" (nth-value 1 (request :get "/s/website")))))
  (dolist (space '("plain" "dev")) (remove-space space)))

(deftest a-copy-is-synced-from-its-page
  (duplicate "dev" '("sync" . "on"))
  (let ((post (content-id (create "website" (find-model "website" "blog") (list :title "From the origin") :publish t))))
    (multiple-value-bind (status body headers) (call-action :post (sync-space-action :space "dev"))
      (declare (ignore body))
      (ok (= status 200))
      (ok (string= (moved-to headers) "/s/dev") "it answers the space's page")
      (ok (search "Space dev synced from website." (nth-value 1 (request :get "/s/dev"))) "with a toast"))
    (ok (stored-content "dev" post) "which holds the origin's contents"))
  (remove-space "dev"))

(deftest a-copy-whose-models-differ-is-not-synced
  (duplicate "dev" '("sync" . "on"))
  (replace-schema "dev" (make-schema :models (list (blog-model)
                                                   (make-model "about" :object (list (make-field :body :richtext))
                                                               :history t)
                                                   (make-model "tag" :list (list (make-field :name :text))))))
  (testing "its button is off, and the page says what differs"
    (let ((body (nth-value 1 (request :get "/s/dev"))))
      (ok (search "commandfor=\"sync-space\" command=\"show-modal\" class=\"btn\" disabled title=\"" body))
      (let ((title (subseq body (search "disabled title=\"" body))))
        (ok (search "differ from those of website" title) "and its title says why")
        (ok (search "- tag" title) "naming each difference as a deploy does"))))
  (testing "and the sync is refused in the dialog"
    (multiple-value-bind (status body) (call-action :post (sync-space-action :space "dev"))
      (ok (= status 409))
      (ok (search "<p id=\"sync-error\"" body))
      (ng (search "<dialog" body))
      (ok (search "differ" body))))
  (testing "an unknown space is not synced"
    (ok (= 404 (call-action :post (sync-space-action :space "ghost")))))
  (remove-space "dev"))
