(defpackage #:koya-server/web/ui/layout
  (:use #:cl #:hsx)
  (:import-from #:koya-server/web/lib/http #:set-response-status #:send-to)
  (:import-from #:ningle-actions
                #:defaction)
  (:import-from #:koya-server/web/lib/auth
                #:session-logout)
  (:import-from #:koya-server/web/lib/assets
                #:asset-url)
  (:import-from #:koya-server/web/lib/urls
                #:space-url)
  (:import-from #:koya-server/usecases/spaces
                #:find-space)
  (:import-from #:koya-server/web/ui/icon
                #:~icon)
  (:import-from #:koya-server/version #:+version+)
  (:import-from #:koya-server/web/ui/toast
                #:~toast #:~toast-message #:take-toast)
  (:export #:~layout
           #:~missing
           #:~missing-model
           #:~footer
           #:logout))
(in-package #:koya-server/web/ui/layout)

(defparameter *repository* (asdf:system-homepage (asdf:find-system "koya-server")))

(defcomp ~footer ()
  (hsx
   (footer :class "mx-auto w-full max-w-5xl border-t border-line px-4 py-6 text-xs text-muted"
     (p :class "flex flex-wrap items-center gap-x-3 gap-y-1"
       (span (format nil "koya ~a" +version+))
       (a :href *repository* :class "hover:text-fg hover:underline" "Source code")
       (span "Licensed under the "
             (a :href "https://www.gnu.org/licenses/agpl-3.0.html" :class "hover:text-fg hover:underline"
                "GNU AGPL v3.0")
             " or later")))))

(defcomp ~crumb (&key href label)
  (hsx (span :class "flex min-w-0 max-w-full items-center gap-2 whitespace-nowrap"
         (span :class "text-muted" "/")
         (if href
             (hsx (a :href href :class "max-w-48 truncate text-fg hover:underline sm:max-w-xs" :title label label))
             (hsx (span :class "max-w-48 truncate text-muted sm:max-w-xs" :title label label))))))

(defaction logout :post (params)
  (declare (ignore params))
  (session-logout)
  (send-to "/login"))

(defcomp ~layout (&key space crumbs children)
  (hsx
   (<>
     (header :class "border-b border-line bg-panel"
       (div :class "mx-auto flex max-w-5xl items-center justify-between gap-4 px-4 py-3"
         (nav :class "flex min-w-0 flex-wrap items-center gap-x-2 gap-y-1 text-sm"
           (a :href "/" :class "inline-flex shrink-0 items-center gap-2 font-bold tracking-tight text-fg"
              (img :src (asset-url "icon.svg") :alt "" :width "20" :height "20" :class "h-5 w-5 rounded")
              "koya")
           (when space
             (hsx (~crumb :href (space-url space) :label space)))
           (loop :for (label . href) :in crumbs :collect
             (hsx (~crumb :href href :label label))))
         (div :class "flex shrink-0 items-center gap-2"
           (a :href "/settings" :class "btn" :aria-label "Settings"
              (~icon :name :settings) (span :class "hidden sm:inline" "Settings"))
           (form :method "post" :action (logout) :n-scope t :n-on-submit.prevent "koya.mayLeave() && $submit(e)" :n-on-fetchredirect "koya.leave()"
             (button :type "submit" :class "btn" :aria-label "Log out" :n-bind-disabled "$fetching"
                     (~icon :name :logout) (span :class "hidden sm:inline" "Log out"))))))
     (main :class "mx-auto w-full max-w-5xl flex-1 px-4 py-8"
       (multiple-value-bind (message kind) (take-toast)
         (hsx (~toast :message message :kind kind)))
       (template :id "toast-failed"
         (~toast-message :message "The server could not be reached." :kind :error))
       (template :id "toast-done"
         (~toast-message :message "" :kind :ok))
       children)
     (~footer))))

(defcomp ~missing (&key what space)
  (set-response-status 404)
  (hsx (~layout :space space (h1 :class "text-xl font-bold" (format nil "~a not found" what)))))

(defcomp ~missing-model (&key space)
  (if (find-space space)
      (hsx (~missing :what "Model" :space space))
      (hsx (~missing :what "Space"))))
