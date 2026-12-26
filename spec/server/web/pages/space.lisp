(defpackage #:koya-spec/server/web/pages/space
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/web/pages/support
                #:request #:call-action #:setup-pages #:teardown-pages #:log-in #:submitting #:blog-model)
  (:import-from #:koya-server/web/pages/index #:copy-space #:sync)
  (:import-from #:koya-server/usecases/spaces #:remove-space)
  (:import-from #:koya-server/usecases/schema #:replace-schema)
  (:import-from #:koya-server/usecases/ports/spaces #:find-model)
  (:import-from #:koya-server/usecases/contents #:create)
  (:import-from #:koya-server/domain/content #:content-id)
  (:import-from #:koya-spec/server/stored #:stored-content)
  (:import-from #:koya-core/schema #:make-schema #:make-model #:make-field))
(in-package #:koya-spec/server/web/pages/space)

(setup (setup-pages) (log-in))

(teardown (teardown-pages))

(defun duplicate (name &rest more)
  (call-action :post (copy-space)
               :form (list* '("source" . "website") (cons "name" name) more)))

(deftest a-copy-is-made-to-sync-from-the-duplicate-dialog
  (let ((body (nth-value 1 (request :get "/"))))
    (ok (search "<input type=\"checkbox\" name=\"sync\"" body) "the dialog has a box to enable sync"))
  (ok (= 200 (duplicate "plain")))
  (ok (= 200 (duplicate "dev" '("sync" . "on"))))
  (testing "a copy made without it has no sync"
    (ng (search "sync-space-plain" (nth-value 1 (request :get "/")))))
  (testing "one made with it names its origin and offers the sync behind a dialog"
    (let* ((body (nth-value 1 (request :get "/")))
           (menu (search "<div id=\"space-menu-dev\"" body))
           (dialog (search "<dialog id=\"sync-space-dev\"" body)))
      (ok (search ">fork of website</span>" body))
      (ok (< menu (search "commandfor=\"sync-space-dev\" command=\"show-modal\"" body) (search "</div>" body :start2 menu))
          "in the space's menu")
      (ok (search (submitting (sync) "$submit(e)") body :start2 dialog :end2 (search "</dialog>" body :start2 dialog)))))
  (testing "nor has the origin"
    (ng (search "sync-space-website" (nth-value 1 (request :get "/")))))
  (dolist (space '("plain" "dev")) (remove-space space)))

(deftest a-copy-is-synced-from-its-menu
  (duplicate "dev" '("sync" . "on"))
  (let ((post (content-id (create "website" (find-model "website" "blog") (list :title "From the origin") :publish t))))
    (multiple-value-bind (status body) (call-action :post (sync) :form '(("name" . "dev")))
      (ok (= status 200))
      (ok (search "<div id=\"spaces\">" body) "it answers the list, its dialogs closed")
      (ok (search "Space dev synced from website." body) "and a toast"))
    (ok (stored-content "dev" post) "and the copy holds the origin's contents"))
  (remove-space "dev"))

(deftest a-copy-whose-models-differ-is-not-synced
  (duplicate "dev" '("sync" . "on"))
  (replace-schema "dev" (make-schema :models (list (blog-model)
                                                   (make-model "about" :object (list (make-field :body :richtext))
                                                               :history t)
                                                   (make-model "tag" :list (list (make-field :name :text))))))
  (testing "its dialog says what differs in place of offering the sync"
    (let* ((body (nth-value 1 (request :get "/")))
           (start (search "<dialog id=\"sync-space-dev\"" body))
           (dialog (subseq body start (search "</dialog>" body :start2 start))))
      (ok (search "differ from those of" dialog))
      (ok (search "- tag" dialog) "naming each difference as a deploy does")
      (ng (search "type=\"submit\"" dialog))))
  (testing "and the sync is refused in the dialog"
    (multiple-value-bind (status body) (call-action :post (sync) :form '(("name" . "dev")))
      (ok (= status 409))
      (ok (search "<p id=\"sync-error-dev\"" body))
      (ng (search "<dialog" body))
      (ok (search "differ" body))))
  (testing "an unknown space is not synced"
    (ok (= 404 (call-action :post (sync) :form '(("name" . "ghost"))))))
  (remove-space "dev"))
