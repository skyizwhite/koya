(defpackage #:koya-spec/server/web/pages/keys
  (:use #:cl #:rove)
  (:import-from #:koya-server/domain/key #:key-id)
  (:import-from #:koya-spec/server/web/pages/support
                #:submitting #:request #:call-action #:setup-pages #:log-in #:count-ids)
  (:import-from #:koya-server/web/pages/s/<space>/keys #:create-key #:delete-key #:rotate-secret)
  (:import-from #:koya-server/usecases/keys #:list-delivery-keys #:list-management-keys #:list-inquiry-keys
                #:create-delivery-key #:create-management-key #:create-inquiry-key)
  (:import-from #:koya-server/usecases/ports/spaces #:space-webhook-secret)
  (:import-from #:koya-server/infra/db/connection #:disconnect-db))
(in-package #:koya-spec/server/web/pages/keys)

(setup (setup-pages) (log-in))

(teardown (disconnect-db))

(deftest keys-page
  (multiple-value-bind (status body) (request :get "/s/website/keys")
    (ok (= status 200))
    (ok (search "Delivery keys" body))
    (ok (search "Management keys" body))
    (ok (search "Inquiry keys" body) "every kind of key lives on the space's page")
    (ok (search "Webhook secret" body)))
  (testing "a management key is made here and shown once"
    (multiple-value-bind (status body)
        (call-action :post (create-key :space "website" :kind "management") :form '(("label" . "deploys")))
      (ok (= status 200))
      (ok (search "koya_mgmt_" body) "the plaintext is in the answer that made it"))
    (ok (= (length (list-management-keys "website")) 1))
    (multiple-value-bind (status body) (request :get "/s/website/keys")
      (declare (ignore status))
      (ng (search "koya_mgmt_" body) "and never again"))
    (let ((id (key-id (first (list-management-keys "website")))))
      (ok (= 200 (call-action :post (delete-key :space "website" :kind "management") :form `(("id" . ,id)))))
      (ok (null (list-management-keys "website")))))
  (testing "and so is an inquiry key"
    (multiple-value-bind (status body)
        (call-action :post (create-key :space "website" :kind "inquiry") :form '(("label" . "contact form")))
      (ok (= status 200))
      (ok (search "id=\"inquiry-keys\"" body))
      (ok (search "koya_inq_" body)))
    (let ((id (key-id (first (list-inquiry-keys "website")))))
      (ok (= 200 (call-action :post (delete-key :space "website" :kind "inquiry") :form `(("id" . ,id)))))
      (ok (null (list-inquiry-keys "website"))))))

(deftest keys-are-worked-on-in-place
  (testing "the page's forms call the actions"
    (multiple-value-bind (status body) (request :get "/s/website/keys")
      (ok (= status 200))
      (ok (search (submitting (create-key :space "website" :kind "delivery") "$submit(e)") body))
      (ok (search (submitting (rotate-secret :space "website") "confirm(confirmText) && $submit(e)"
                          :confirm "Rotate the webhook secret? Receivers checking the old one start refusing.")
                  body)
          "rotating asks first, and so does deleting a key")))
  (testing "creating answers the section with the key shown once"
    (multiple-value-bind (status body) (call-action :post (create-key :space "website" :kind "delivery")
                                                    :form '(("label" . "site")))
      (ok (= status 200))
      (ok (search "id=\"delivery-keys\"" body))
      (ok (search "Copy it now" body))
      (ok (search "koya_" body))
      (ng (search "<html" body) "a fragment, not a page"))
    (ok (= (length (list-delivery-keys "website")) 1)))
  (testing "deleting answers the section and a toast out of band"
    (let ((id (key-id (first (list-delivery-keys "website")))))
      (ok (search (submitting (delete-key :space "website" :kind "delivery")
                          "confirm(confirmText) && $submit(e)"
                          :confirm "Delete this key? Whatever uses it stops working.")
                  (nth-value 1 (request :get "/s/website/keys")))
          "a key's form asks before it posts")
      (multiple-value-bind (status body) (call-action :post (delete-key :space "website" :kind "delivery")
                                                      :form `(("id" . ,id)))
        (ok (= status 200))
        (ok (search "No keys yet." body))
        (ok (search "<div id=\"toast\"" body))
        (ok (search "Key deleted." body)))
      (ok (null (list-delivery-keys "website")))))
  (testing "rotating answers the secret's section"
    (let ((before (space-webhook-secret "website")))
      (multiple-value-bind (status body) (call-action :post (rotate-secret :space "website"))
        (ok (= status 200))
        (ok (search (space-webhook-secret "website") body))
        (ng (search before body)))))
  (testing "a space or a kind that does not exist is refused, and the page is left alone"
    (multiple-value-bind (status body) (call-action :post (create-key :space "nope" :kind "delivery"))
      (ok (= status 404))
      (ok (eql 0 (search "<div id=\"toast\"" body)) "the toast alone")
      (ok (= 1 (count-ids body)) "and nothing else to put in the page"))
    (ok (= 404 (call-action :post (create-key :space "website" :kind "admin"))))
    (dolist (url (list (delete-key :space "nope" :kind "delivery") (rotate-secret :space "nope")))
      (multiple-value-bind (status body) (call-action :post url :form '(("id" . "01ARZ3NDEKTSV4RRFFQ69G5FAV")))
        (ok (= status 404) "deleting a key or rotating the secret of a space that is gone too")
        (ok (eql 0 (search "<div id=\"toast\"" body)))
        (ok (= 1 (count-ids body)))))))

(deftest a-key-says-what-kind-it-is
  (let ((delivery (create-delivery-key "website" :label "site"))
        (management (create-management-key "website" :label "repl"))
        (inquiry (create-inquiry-key "website" :label "form")))
    (ok (uiop:string-prefix-p "koya_" delivery))
    (ng (uiop:string-prefix-p "koya_mgmt_" delivery) "a delivery key is not taken for one that deploys")
    (ng (uiop:string-prefix-p "koya_inq_" delivery) "nor for one that sends inquiries")
    (ok (uiop:string-prefix-p "koya_mgmt_" management))
    (ok (uiop:string-prefix-p "koya_inq_" inquiry))))

(deftest a-key-already-gone-is-not-said-to-be-deleted
  (dolist (kind '("delivery" "management"))
    (testing kind
      (let ((id (if (equal kind "delivery")
                    (nth-value 1 (create-delivery-key "website" :label "stale"))
                    (nth-value 1 (create-management-key "website" :label "stale")))))
        (ok (= 200 (call-action :post (delete-key :space "website" :kind kind) :form `(("id" . ,id)))))
        (multiple-value-bind (status body)
            (call-action :post (delete-key :space "website" :kind kind) :form `(("id" . ,id)))
          (ok (= status 404) "a tab still showing a key another deleted is told it is gone")
          (ok (search "does not exist" body))
          (ng (search "Key deleted." body))
          (ok (eql 0 (search "<div id=\"toast\"" body)) "the toast alone, as for any refused action")
          (ok (= 1 (count-ids body)) "and nothing else to put in the page"))))))
