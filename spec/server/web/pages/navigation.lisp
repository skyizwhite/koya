(defpackage #:koya-spec/server/web/pages/navigation
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/web/pages/support
                #:request #:setup-pages #:teardown-pages #:log-in #:blog-model)
  (:import-from #:koya-spec/server/schema #:with-two-factor)
  (:import-from #:koya-server/usecases/schema #:replace-schema)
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
  (let ((start (search "<nav id=\"space-nav\"" body)))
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
             '("/s/website"
               "/s/website/m/blog" "/s/website/m/about" "/s/website/m/contact"
               "/s/website/media" "/s/website/webhooks" "/s/website/keys" "/s/website/deploys"))
      "the space first, then its models in the schema's order, then what else it has")
  (testing "from a button that names the space, where there is no room for it beside the page"
    (ok (cl-ppcre:scan "<button type=\"button\"[^>]* commandfor=\"space-nav\" command=\"toggle-popover\".*?>website</span></button>"
                       (page "/s/website/m/blog")))
    (ok (search "n-on-pagehide.window=\"$el.hidePopover()\"" (navigation (page "/s/website/m/blog")))
        "and closed as the page is left, so that the browser's Back does not come back to it open"))
  (testing "but not from a page that is of no space, or that lists the same itself"
    (dolist (path '("/" "/settings" "/s/website"))
      (ng (search "space-nav" (page path)) path))))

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
