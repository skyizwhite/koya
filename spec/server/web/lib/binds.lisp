(defpackage #:koya-spec/server/web/lib/binds
  (:use #:cl #:rove)
  (:import-from #:koya-server/web/lib/binds
                #:post #:submit #:follow #:ask))
(in-package #:koya-spec/server/web/lib/binds)

(deftest submit
  (ok (string= (submit)
               "$post($el.dataset.postUrl, e)")
      "a form posts its fields to the URL in its data-post-url, sent as the event that submits it")
  (ok (string= (submit :data "{ id: chosen }")
               "$post($el.dataset.postUrl, { id: chosen })")
      "or what it is given")
  (ok (string= (submit :confirm t)
               "confirm($el.dataset.confirmText) && $post($el.dataset.postUrl, e)")
      "a question in its data-confirm-text, asked first, stops it unless it is answered yes")
  (ok (string= (submit :guard "koya.mayLeave()")
               "koya.mayLeave() && $post($el.dataset.postUrl, e)")
      "and so does a guard, asked before the question"))

(deftest post
  (ok (string= (post)
               "$post($el.dataset.postUrl)")
      "a button posts to the URL in its data-post-url, sending nothing of its own")
  (ok (string= (post :data "{ id: chosen }")
               "$post($el.dataset.postUrl, { id: chosen })")
      "or what it is given")
  (ok (string= (post :confirm t)
               "confirm($el.dataset.confirmText) && $post($el.dataset.postUrl)")
      "a question asked first stops it unless it is answered yes"))

(deftest follow
  (ok (string= (follow)
               "koya.follow(e) && $get($el.dataset.getUrl)")
      "a link gets the URL in its data-get-url in place as it is followed, unless koya.follow leaves it to the browser"))

(deftest ask
  (ok (string= (ask)
               "$get($el.dataset.getUrl)")
      "a placeholder gets the URL in its data-get-url"))
