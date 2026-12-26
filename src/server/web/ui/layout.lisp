(defpackage #:koya-server/web/ui/layout
  (:use #:cl #:hsx)
  (:import-from #:koya-server/web/lib/http #:set-response-status #:send-to)
  (:import-from #:ningle-actions
                #:defaction)
  (:import-from #:koya-server/web/lib/auth
                #:session-logout)
  (:import-from #:koya-server/web/lib/assets
                #:asset-url)
  (:import-from #:koya-server/usecases/spaces
                #:find-space)
  (:import-from #:koya-server/web/ui/icon
                #:~icon)
  (:import-from #:koya-server/web/ui/space-nav
                #:~space-nav #:~space-nav-button)
  (:import-from #:koya-server/web/ui/toast
                #:~toast #:~toast-message #:take-toast)
  (:export #:~layout
           #:~missing
           #:~missing-model
           #:logout))
(in-package #:koya-server/web/ui/layout)

(defaction logout :post (params)
  (declare (ignore params))
  (session-logout)
  (send-to "/login"))

(defcomp ~layout (&key space here children)
  (hsx
   (<>
     (header :class "border-b border-line bg-panel"
       (div :class "mx-auto flex max-w-[78rem] items-center justify-between gap-4 px-4 py-3"
         (div :class "flex min-w-0 items-center gap-3 text-sm"
           (a :href "/" :class "inline-flex shrink-0 items-center gap-2 font-bold tracking-tight text-fg"
              (img :src (asset-url "icon.svg") :alt "" :width "20" :height "20" :class "h-5 w-5 rounded")
              "koya")
           (when space (hsx (~space-nav-button :space space))))
         (div :class "flex shrink-0 items-center gap-2"
           (a :href "/settings" :class "btn" :aria-label "Settings"
              (~icon :name :settings) (span :class "hidden sm:inline" "Settings"))
           (form :method "post" :action (logout) :n-scope t :n-on-submit.prevent "koya.mayLeave() && $submit(e)" :n-on-fetchredirect "koya.leave()"
             (button :type "submit" :class "btn" :aria-label "Log out" :n-bind-disabled "$fetching"
                     (~icon :name :logout) (span :class "hidden sm:inline" "Log out"))))))
     (div :class "mx-auto flex w-full max-w-[78rem] flex-1"
       (when space (hsx (~space-nav :space space :here here)))
       (main :class (clsx "min-w-0 flex-1 px-4 py-8" (and space "lg:border-l lg:border-line"))
         (multiple-value-bind (message kind) (take-toast)
           (hsx (~toast :message message :kind kind)))
         (template :id "toast-failed"
           (~toast-message :message "The server could not be reached." :kind :error))
         (template :id "toast-done"
           (~toast-message :message "" :kind :ok))
         children)))))

(defcomp ~missing (&key what space)
  (set-response-status 404)
  (hsx (~layout :space space (h1 :class "text-xl font-bold" (format nil "~a not found" what)))))

(defcomp ~missing-model (&key space)
  (if (find-space space)
      (hsx (~missing :what "Model" :space space))
      (hsx (~missing :what "Space"))))
