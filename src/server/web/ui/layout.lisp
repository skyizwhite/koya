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
  (:import-from #:koya-server/web/ui/side-nav
                #:~side-nav-button)
  (:import-from #:koya-server/web/ui/space-nav
                #:~space-nav)
  (:import-from #:koya-server/web/ui/settings-nav
                #:~settings-nav)
  (:import-from #:koya-server/web/ui/toast
                #:~toast #:~toast-message #:take-toast)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:~layout
           #:~missing
           #:~missing-model
           #:logout))
(in-package #:koya-server/web/ui/layout)

(defaction logout :post (params)
  (declare (ignore params))
  (session-logout)
  (send-to "/login"))

(defcomp ~layout (&key space settings here children)
  (hsx
   (<>
     (header :class "border-b border-line bg-panel lg:sticky lg:top-0 lg:z-30 lg:h-header"
       (div :class "mx-auto flex max-w-[78rem] items-center justify-between gap-4 px-4 py-3"
         (a :href "/" :class "inline-flex shrink-0 items-center gap-2 text-sm font-bold tracking-tight text-fg"
            (img :src (asset-url "icon.svg") :alt "" :width "20" :height "20" :class "h-5 w-5 rounded")
            "koya")
         (div :class "flex min-w-0 items-center gap-2"
           (cond (space (hsx (~side-nav-button :title space)))
                 (settings (hsx (~side-nav-button :title (say "Settings")))))
           (a :href "/settings" :class "btn shrink-0" :aria-label (say "Settings")
              (~icon :name :settings) (span :class "hidden sm:inline" (say "Settings")))
           (form :method "post" :action (logout) :n-scope t
                 :data-question (say "This page has changes that are not saved. Leave it anyway?")
                 :n-on-submit.prevent "koya.mayLeave({ question }) && $submit(e)" :n-on-fetchredirect "koya.leave()"
                 :class "shrink-0"
             (button :type "submit" :class "btn" :aria-label (say "Log out") :n-bind-disabled "$fetching"
                     (~icon :name :logout) (span :class "hidden sm:inline" (say "Log out")))))))
     (div :class "mx-auto flex w-full max-w-[78rem] flex-1"
       (cond (space (hsx (~space-nav :space space :here here)))
             (settings (hsx (~settings-nav :here here))))
       (main :class (clsx "min-w-0 flex-1 px-4 py-8" (and (or space settings) "lg:border-l lg:border-line"))
         (multiple-value-bind (message kind) (take-toast)
           (hsx (~toast :message message :kind kind)))
         (template :id "toast-failed"
           (~toast-message :message (say "The server could not be reached.") :kind :error))
         (template :id "toast-done"
           (~toast-message :message "" :kind :ok))
         children)))))

(defcomp ~missing (&key message space)
  (set-response-status 404)
  (hsx (~layout :space space (h1 :class "text-xl font-bold" message))))

(defcomp ~missing-model (&key space)
  (if (find-space space)
      (hsx (~missing :message (say "Model not found") :space space))
      (hsx (~missing :message (say "Space not found")))))
