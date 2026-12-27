(defpackage #:koya-spec/server/web/pages/webhooks
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/schema #:with-schema)
  (:import-from #:koya-spec/server/web/pages/support
                #:replaced-url #:searching #:blog-model #:request #:call-action #:setup-pages #:teardown-pages #:log-in)
  (:import-from #:koya-server/web/pages/s/<space>/webhooks #:browse-deliveries)
  (:import-from #:koya-server/infra/db/connection #:exec)
  (:import-from #:koya-server/usecases/ports/webhooks #:record-delivery)
  (:import-from #:koya-server/domain/content #:content-id)
  (:import-from #:koya-core/schema #:make-webhook)
  (:import-from #:koya-core/schema #:make-field #:make-model #:make-schema))
(in-package #:koya-spec/server/web/pages/webhooks)

(setup (setup-pages) (log-in))

(teardown (teardown-pages))

(defun cards (body)
  (let ((cards '()))
    (cl-ppcre:do-register-groups (dialog label)
        ("<button type=\"button\" commandfor=\"(webhook-\\d+)\" command=\"show-modal\"[^>]*>([^<]*)</button>" body (nreverse cards))
      (push (list dialog label) cards))))

(defun settings (body n)
  (let* ((start (search (format nil "<dialog id=\"webhook-~a\"" n) body))
         (dialog (subseq body start (search "</dialog>" body :start2 start))))
    (string-trim " " (cl-ppcre:regex-replace-all "(?:<[^>]*>|\\s)+" dialog " "))))

(deftest a-webhook-shows-its-settings
  (with-schema ("website" (make-schema
                           :webhooks (list (make-webhook "everything" "https://site.test/all")
                                           (make-webhook "narrow" "https://site.test/narrow"
                                                         :only '(blog contact) :on '(:publish :submit)
                                                         :fields '((blog :title :slug) (contact)))
                                           (make-webhook "inbox" "https://site.test/inbox" :only '(blog about contact) :on :submit)
                                           (make-webhook "idle" "https://site.test/idle" :only 'contact)
                                           (make-webhook "rebuild" "https://site.test/rebuild" :on '(:deploy :submit)))
                           :models (list (blog-model)
                                         (make-model "about" :object (list (make-field :body :richtext)))
                                         (make-model "contact" :inquiry (list (make-field :name :text) (make-field :note :text :internal t)) :statuses '("New")))))
    (let ((body (nth-value 1 (request :get "/s/website/webhooks"))))
      (ok (string= (settings body 1)
                   (format nil "everything URL https:&#x2F;&#x2F;site.test&#x2F;all Events publish, unpublish, delete, draft, discard, deploy ~
                                Models blog title, slug, body, featured, category, labels, count, when, cover, related about body"))
          "one that narrows nothing lists every event, model and field it is sent, without the inquiry model it is sent nothing of")
      (ok (string= (settings body 2)
                   (format nil "narrow URL https:&#x2F;&#x2F;site.test&#x2F;narrow Events publish, submit ~
                                Models blog title, slug contact -"))
          "one that names its models, events and fields shows those, and a dash for a model with no field")
      (ok (string= (settings body 3)
                   (format nil "inbox URL https:&#x2F;&#x2F;site.test&#x2F;inbox Events submit ~
                                Models contact name"))
          "a model it names but is sent no event of is left out, and so is an internal field")
      (ok (search "Models -" (settings body 4)) "and one for a webhook sent nothing of any model it names")
      (ok (search "Models blog - about - contact name" (settings body 5))
          "and one for a model of which it is sent only deploys, which carry no content"))))

(deftest webhook-log-page
  (let ((hooked (make-schema :webhooks (list (make-webhook "revalidate" "https://site.test/api/revalidate")
                                             (make-webhook "blog-build" "https://site.test/api/build" :only '(blog))
                                             (make-webhook "search-index" "https://site.test/api/index"
                                                           :only '(blog about) :on '(:publish :delete)))
                             :models (list (blog-model)
                                           (make-model "about" :object (list (make-field :body :richtext)))))))
    (unwind-protect
         (with-schema ("website" hooked)
           (exec "DELETE FROM webhook_deliveries")
           (record-delivery "website" :label "revalidate" :url "https://site.test/api/revalidate"
                                      :model "blog" :event "publish" :content-id "01ARZ3NDEKTSV4RRFFQ69G5FAV"
                                      :ok t :status 200 :response "{\"revalidated\":[\"/blog\"]}"
                                      :error "" :duration-ms 42)
           (record-delivery "website" :label "revalidate" :url "https://site.test/api/revalidate"
                                      :model "blog" :event "draft" :content-id "01ARZ3NDEKTSV4RRFFQ69G5FAW"
                                      :ok nil :status nil :response ""
                                      :error "connection refused" :duration-ms 5001)
           (testing "the webhooks of the schema are above their log"
             (multiple-value-bind (status body) (request :get "/s/website/webhooks")
               (ok (= status 200))
               (ok (< (search "<ul class=\"tiles tiles-3\">" body) (search ">Log</h2>" body) (search "id=\"deliveries\"" body)))
               (ok (equal (cards body) '(("webhook-1" "revalidate") ("webhook-2" "blog-build") ("webhook-3" "search-index")))
                   "each a button of its label alone, which opens its settings")))
           (testing "an object model the webhooks leave out offers no log"
             (multiple-value-bind (status body)
                 (let ((narrow (make-schema :webhooks (list (make-webhook "blog-build" "https://site.test/api/build"
                                                                          :only '(blog)))
                                            :models (list (blog-model)
                                                          (make-model "about" :object (list (make-field :body :richtext)))))))
               (with-schema ("website" narrow)
                 (request :get "/s/website/m/about")))
               (ok (= status 200))
               (ng (search "/s/website/webhooks?model=about" body))))
           (testing "nor does a model whose webhooks take none of its contents' events"
             (with-schema ("website" (make-schema :webhooks (list (make-webhook "inbox" "https://site.test/api/inbox" :on :submit))
                                                  :models (list (blog-model)
                                                                (make-model "about" :object (list (make-field :body :richtext))))))
               (dolist (model '("blog" "about"))
                 (ng (search (format nil "/s/website/webhooks?model=~a" model) (nth-value 1 (request :get (format nil "/s/website/m/~a" model))))
                     (format nil "~a's page" model)))))
           (testing "a model page links to the log narrowed to that model"
             (multiple-value-bind (status body) (request :get "/s/website/m/blog")
               (ok (= status 200))
               (ok (search "/s/website/webhooks?model=blog" body))))
           (testing "an object model has no list page, so its editor carries the link"
             (multiple-value-bind (status body) (request :get "/s/website/m/about")
               (ok (= status 200))
               (ok (search "/s/website/webhooks?model=about" body))))
           (testing "the log shows the outcome and what came back"
             (multiple-value-bind (status body) (request :get "/s/website/webhooks")
               (ok (= status 200))
               (ok (search "200" body) "the status is shown")
               (ok (search "revalidated" body) "so is the response body")
               (ok (search "connection refused" body) "and the error of the call that never arrived")
               (ok (search "42 ms" body))
               (ok (search "no response" body) "a call with no status says so")))
           (testing "the filters can be set from the page itself"
             (multiple-value-bind (status body) (request :get "/s/website/webhooks")
               (ok (= status 200))
               (ok (cl-ppcre:scan "<form id=\"filters\" action=\"/s/website/webhooks\" [^>]*method=\"get\"" body)
                   "an unfiltered page still offers the form")
               (ok (search "name=\"label\"" body))
               (ok (search "name=\"model\"" body))
               (ok (search "<option value=\"revalidate\"" body) "the schema's webhooks are offered")
               (ok (search "<option value=\"blog\"" body))
               (ok (search "<option value=\"about\"" body)
                   "every model of the space is offered, not only the ones that have fired")
               (ng (search ">Filter<" body) "picking one applies it: there is no button")
               (ng (search "Clear" body) "nothing to clear when nothing is filtered")))
           (testing "either filter narrows it"
             (multiple-value-bind (status body) (request :get "/s/website/webhooks" :query "label=revalidate")
               (ok (= status 200))
               (ok (search "revalidated" body) "the hook's own calls are still there")
               (let ((clear (search ">Clear<" body)))
                 (ok (and clear (< (search "id=\"model\"" body) clear (search "id=\"deliveries\"" body)))
                     "a Clear button follows the model filter")))
             (multiple-value-bind (status body) (request :get "/s/website/webhooks" :query "model=blog")
               (ok (= status 200))
               (ok (search "connection refused" body) "blog's calls are all there"))
             (multiple-value-bind (status body) (request :get "/s/website/webhooks" :query "model=about")
               (ok (= status 200))
               (ok (search "Nothing matches these filters" body)
                   "a model that has never fired is selectable and simply empty"))
             (multiple-value-bind (status body) (request :get "/s/website/webhooks" :query "label=nothing")
               (ok (= status 200))
               (ok (search "Nothing matches these filters" body))
               (ok (search "<option value=\"nothing\" selected" body)
                   "a value neither the schema nor the log knows still shows as the filter, so the other select cannot drop it"))
             (testing "both together, and the selects show what is filtered"
               (multiple-value-bind (status body)
                   (request :get "/s/website/webhooks" :query "label=revalidate&model=blog")
                 (ok (= status 200))
                 (ok (search "<option value=\"revalidate\" selected" body))
                 (ok (search "<option value=\"blog\" selected" body)))))
           (multiple-value-bind (status) (request :get "/s/nope/webhooks")
             (ok (= status 404))))
      (exec "DELETE FROM webhook_deliveries")))
  (testing "with the webhooks gone, no model's page offers a log of its own, which can only be empty"
    (multiple-value-bind (status body) (request :get "/s/website/m/blog")
      (ok (= status 200))
      (ng (search "/s/website/webhooks?model=" body)))
    (multiple-value-bind (status body) (request :get "/s/website/m/about")
      (ok (= status 200))
      (ng (search "/s/website/webhooks?model=" body))))
  (ok (search "This space has no webhooks." (nth-value 1 (request :get "/s/website/webhooks")))
      "and the page of the log says there are none"))

(deftest the-log-is-filtered-in-place
  (exec "DELETE FROM webhook_deliveries")
  (dolist (model '("blog" "blog" "about"))
    (record-delivery "website" :label "revalidate" :url "https://site.test/api/revalidate"
                               :model model :event "publish" :content-id "01ARZ3NDEKTSV4RRFFQ69G5FAV"
                               :ok t :status 200 :response "" :error "" :duration-ms 1))
  (testing "the selects call the action as they are picked"
    (let ((body (nth-value 1 (request :get "/s/website/webhooks"))))
      (ok (search (searching (browse-deliveries :space "website") :changes-only t)
                  body)
          "either select, as its change bubbles")
      (ng (search ">Filter<" body) "so there is no button to press")))
  (testing "a filter draws #deliveries and the count, and puts itself in the URL"
    (multiple-value-bind (status body headers)
        (call-action :get (browse-deliveries :space "website" :label "" :model "about"))
      (ok (= status 200))
      (ok (search "id=\"deliveries\"" body))
      (ok (search "1 call matches." body) "the count, out of band")
      (ok (search "id=\"filters-clear\"" body) "and the Clear button")
      (ok (search ">Clear<" body))
      (ok (cl-ppcre:scan "<button type=\"button\" class=\"btn\" data-action=\"[^\"]+\" n-on-click=\"\\$get\\(action\\)\">Clear<" body)
          "which gets the log in place")
      (ng (search "id=\"filters\"" body) "the selects stay as they are")
      (ok (string= (replaced-url headers) "/s/website/webhooks?model=about"))))
  (testing "nothing filtered takes the Clear button away"
    (let ((body (nth-value 1 (call-action :get (browse-deliveries :space "website" :label "" :model "")))))
      (ok (search "id=\"filters-clear\"" body))
      (ng (search ">Clear<" body))))
  (testing "clearing puts the selects back"
    (multiple-value-bind (status body headers) (call-action :get (browse-deliveries :space "website" :clear "1"))
      (ok (= status 200))
      (ok (search "id=\"filters\"" body))
      (ng (search ">Clear<" body))
      (ok (search "3 calls." body))
      (ok (string= (replaced-url headers) "/s/website/webhooks"))))
  (ok (= 404 (call-action :get (browse-deliveries :space "nope")))))

(deftest every-call-kept-is-on-one-page
  (exec "DELETE FROM webhook_deliveries")
  (dotimes (i 25)
    (declare (ignorable i))
    (record-delivery "website" :label "revalidate" :url "https://site.test/api/revalidate"
                               :model "blog" :event "publish" :content-id "01ARZ3NDEKTSV4RRFFQ69G5FAV"
                               :ok t :status 200 :response "" :error "" :duration-ms 1))
  (multiple-value-bind (status body) (request :get "/s/website/webhooks")
    (ok (= status 200))
    (ok (= 20 (length (cl-ppcre:all-matches-as-strings "<details" body))) "the 20 calls kept, all of them")
    (ok (search "20 calls. The newest 20 of the space are kept." body))
    (ng (search "Page 1 of" body) "with no pager")
    (ng (search "Next" body)))
  (multiple-value-bind (status body headers) (call-action :get (browse-deliveries :space "website" :label "" :model "blog"))
    (ok (= status 200))
    (ok (= 20 (length (cl-ppcre:all-matches-as-strings "<details" body))) "a filter draws them all as well")
    (ok (string= (replaced-url headers) "/s/website/webhooks?model=blog") "and puts no page in the URL"))
  (exec "DELETE FROM webhook_deliveries"))

(deftest a-delivery-links-to-where-its-content-is-edited
  (exec "DELETE FROM webhook_deliveries")
  (dolist (model '("blog" "about"))
    (record-delivery "website" :label "revalidate" :url "https://site.test/api/revalidate"
                               :model model :event "publish" :content-id "01ARZ3NDEKTSV4RRFFQ69G5FAV"
                               :ok t :status 200 :response "" :error "" :duration-ms 1))
  (let ((body (nth-value 1 (request :get "/s/website/webhooks"))))
    (ok (search "href=\"/s/website/m/blog/01ARZ3NDEKTSV4RRFFQ69G5FAV\"" body) "a list content by its id")
    (ok (search "href=\"/s/website/m/about\"" body) "an object content at its model")
    (ng (search "href=\"/s/website/m/about/" body)))
  (exec "DELETE FROM webhook_deliveries"))
