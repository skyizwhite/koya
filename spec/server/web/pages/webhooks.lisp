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
           (testing "the space page sends each webhook to its own log"
             (multiple-value-bind (status body) (request :get "/s/website")
               (ok (= status 200))
               (ok (search ">Models</h2>" body) "the models are under their heading")
               (ok (search ">Webhooks</h2>" body) "and the webhooks under theirs")
               (ok (< (search "<ul class=\"tiles tiles-3\">" body) (search ">Webhooks</h2>" body))
                   "the models in tiles, three to a row on a wide screen")
               (ok (< (search ">Webhooks</h2>" body) (search "<ul class=\"tiles\">" body))
                   "the webhooks two to a row, as their rows are wider")
               (ok (search "/s/website/webhooks?label=revalidate" body) "the row is a link to that hook's log")
               (ok (search "\"/s/website/webhooks\"" body) "and View log links to the unfiltered log")
               (ok (search "View log" body))
               (ok (cl-ppcre:scan "revalidate</span><span[^>]*>all models</span>" body)
                   "a webhook's label, then all models when it has no :only")
               (ok (cl-ppcre:scan "blog-build</span><span[^>]*>blog</span>" body)
                   "one with :only names the model it covers")
               (ok (cl-ppcre:scan "search-index</span><span[^>]*>blog, about · publish, delete</span>" body)
                   "and several, joined by commas, then the events its :on names")))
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
      (ng (search "/s/website/webhooks?model=" body)))))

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
