(defpackage #:koya-server/web/lib/document
  (:use #:cl #:hsx)
  (:import-from #:ningle #:context)
  (:import-from #:koya-server/web/lib/assets #:asset-url)
  (:import-from #:koya-server/web/lib/i18n #:say #:language)
  (:export #:~document
           #:set-title
           #:page-title))
(in-package #:koya-server/web/lib/document)

(defun set-title (title) (setf (context :title) title))
(defun page-title () (context :title))

(defcomp ~document (&key title children)
  (hsx
   (html :lang (language) :class "[scrollbar-gutter:stable]"
     (head
       (meta :charset "utf-8")
       (meta :name "viewport" :content "width=device-width, initial-scale=1")
       (title (or title "koya"))
       (link :rel "icon" :type "image/svg+xml" :href (asset-url "icon.svg"))
       (link :rel "stylesheet" :href (asset-url "style/quill.snow.css"))
       (link :rel "stylesheet" :href (asset-url "style/dist.css"))
       (script :src (asset-url "js/nagi.min.js") :defer t)
       (script :src (asset-url "js/quill.min.js") :defer t)
       (script :src (asset-url "js/qrcode.min.js") :defer t)
       (script :src (asset-url "js/koya.js") :defer t))
     (body :class "flex min-h-dvh flex-col bg-base text-fg antialiased"
       (noscript
         (p :class "border-b border-danger bg-panel px-4 py-3 text-center text-sm text-danger"
           (say "koya needs JavaScript. Turn it on in your browser, then reload this page.")))
       children))))
