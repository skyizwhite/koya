(defpackage #:koya-spec/server/web/pages/navigation
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/web/pages/support
                #:request #:call-action #:location #:setup-pages #:teardown-pages #:log-in #:blog-model)
  (:import-from #:koya-spec/server/schema #:with-two-factor)
  (:import-from #:koya-server/usecases/schema #:replace-schema #:arrange-models)
  (:import-from #:koya-server/usecases/spaces #:create-space #:remove-space)
  (:import-from #:koya-server/web/ui/model-list #:save-order)
  (:import-from #:koya-server/usecases/contents #:create)
  (:import-from #:koya-server/usecases/ports/spaces #:find-model)
  (:import-from #:koya-server/domain/content #:content-id)
  (:import-from #:koya-core/schema #:make-schema #:make-model #:make-field))
(in-package #:koya-spec/server/web/pages/navigation)

(setup
  (setup-pages)
  (log-in)
  (with-two-factor
    (replace-schema "website"
                    (make-schema :models (list (blog-model)
                                               (make-model "about" :object (list (make-field :body :richtext)))
                                               (make-model "contact" :inquiry (list (make-field :name :text)) :statuses '("New")))))))

(teardown (teardown-pages))

(defun page (path)
  (nth-value 1 (request :get path)))

(defun navigation (body)
  (let ((start (search "<nav id=\"side-nav\"" body)))
    (and start (subseq body start (search "</nav>" body :start2 start)))))

(defun links (html)
  (let ((links '()))
    (cl-ppcre:do-register-groups (href) ("<a href=\"([^\"]*)\"" html (nreverse links))
      (push href links))))

(defun current (body)
  (let ((links '()))
    (cl-ppcre:do-register-groups (href) ("<a href=\"([^\"]*)\" aria-current=\"true\"" (navigation body) (nreverse links))
      (push href links))))

(defun new-post ()
  (content-id (create "website" (find-model "website" "blog") '(:title "First post"))))

(deftest a-page-of-a-space-leads-to-its-other-pages
  (ok (equal (links (navigation (page "/s/website/m/blog")))
             '("/s/website/m/blog" "/s/website/m/about" "/s/website/m/contact"
               "/s/website/media" "/s/website/webhooks" "/s/website/keys" "/s/website/deploys" "/"))
      "its models in the schema's order, then what else it has, and last out of it, to the spaces")
  (testing "from a button that names the space, where there is no room for it beside the page"
    (ok (cl-ppcre:scan "<button type=\"button\"[^>]* commandfor=\"side-nav\" command=\"toggle-popover\".*?>website</span></button>"
                       (page "/s/website/m/blog")))
    (ok (search "n-on-pagehide.window=\"$el.hidePopover()\"" (navigation (page "/s/website/m/blog")))
        "and closed as the page is left, so that the browser's Back does not come back to it open"))
  (ng (search "side-nav" (page "/")) "but not from the page that lists the spaces"))

(deftest the-navigation-marks-where-the-page-is
  (testing "as the page itself"
    (loop :for path :in '("/s/website/m/blog" "/s/website/m/about" "/s/website/m/contact"
                          "/s/website/media" "/s/website/webhooks" "/s/website/keys" "/s/website/deploys")
          :do (ok (equal (current (page path)) (list path)) path)))
  (testing "as the model a content is of"
    (let ((url (format nil "/s/website/m/blog/~a" (new-post))))
      (dolist (path (list "/s/website/m/blog/new" url))
        (ok (equal (current (page path)) '("/s/website/m/blog")) path))))
  (testing "and nowhere on a page that was not found"
    (dolist (path '("/s/website/m/ghost" "/s/website/m/blog/ghost"))
      (multiple-value-bind (status body) (request :get path)
        (ok (= status 404))
        (ok (navigation body))
        (ng (current body)))))
  (ng (navigation (page "/s/ghost/m/blog")) "a space that does not exist has no navigation"))

(deftest the-settings-have-a-navigation-of-their-own
  (let ((paths '("/settings" "/settings/security" "/settings/info")))
    (dolist (path paths)
      (testing path
        (let ((body (page path)))
          (ok (equal (links (navigation body)) (append paths '("/")))
              "each page of them leads to the others, and last out of them, to the spaces")
          (ok (cl-ppcre:scan "<li class=\"invisible [^>]*n-on-init=\"koya.back\\(\\$el.firstElementChild, '/settings', '/login', { previous }\\); \\$el.classList.remove\\('invisible'\\)\""
                             (cl-ppcre:regex-replace-all "&#x27;|&#39;" (navigation body) "'"))
              "or in the browser to the page they were opened from, and is not seen until it is known which")
          (ok (equal (current body) (list path)) "and marks itself")
          (ok (cl-ppcre:scan "<button type=\"button\"[^>]* commandfor=\"side-nav\" command=\"toggle-popover\".*?>Settings</span></button>"
                             body)
              "from a button where there is no room for it"))))))

(defun drawn-models (html)
  (let ((names '()))
    (cl-ppcre:do-register-groups (name) ("<input type=\"hidden\" name=\"model\" value=\"([^\"]*)\"" html (nreverse names))
      (push name names))))

(defun order (space &rest names)
  (call-action :post (save-order :space space) :form (mapcar (lambda (name) (cons "model" name)) names)))

(deftest the-models-are-put-in-order-where-they-are-listed
  (let ((body (navigation (page "/s/website/m/blog"))))
    (ok (search "<form method=\"post\" action=\"" body))
    (ok (search "n-scope=\"koya.savedOrder()\" n-on-change=\"save($el)\"" body) "a move is saved as it is made")
    (ok (and (search "n-on-pageshow.window=\"e.persisted &amp;&amp; catchUp()\"" body) (search "id=\"model-list\"" body))
        "and a page gone back to asks for the order there is by now")
    (ok (equal (drawn-models body) '("blog" "about" "contact")))
    (ok (search "role=\"button\" tabindex=\"0\" aria-label=\"Move about\"" body) "each by a grip of its own")
    (ok (search "draggable=\"false\"" body) "and not by its link, which a browser would drag as one"))
  (testing "which every page then lists them in"
    (multiple-value-bind (status body) (order "website" "contact" "blog" "about")
      (ok (= status 200))
      (ok (search "Order saved." body)))
    (ok (equal (drawn-models (page "/s/website/m/blog")) '("contact" "blog" "about"))))
  (testing "a form with no model changes nothing"
    (ok (= 400 (order "website")))
    (ok (equal (drawn-models (page "/s/website/m/blog")) '("contact" "blog" "about"))))
  (ok (= 404 (order "ghost" "blog")) "nor does one for a space that does not exist")
  (arrange-models "website" '()))

(deftest a-space-opens-at-its-first-model
  (flet ((sent-to (path)
           (multiple-value-bind (status body headers) (request :get path)
             (declare (ignore body))
             (list status (location headers)))))
    (ok (equal (sent-to "/s/website") '(303 "/s/website/m/blog")))
    (order "website" "about" "contact" "blog")
    (ok (equal (sent-to "/s/website") '(303 "/s/website/m/about")) "by the order the owner gave them, whatever its kind")
    (arrange-models "website" '())
    (create-space "bare")
    (ok (equal (sent-to "/s/bare") '(303 "/s/bare/keys")) "or where the key to deploy its models with is made, when it has none")
    (remove-space "bare")))
