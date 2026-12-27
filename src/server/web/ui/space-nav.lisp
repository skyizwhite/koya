(defpackage #:koya-server/web/ui/space-nav
  (:use #:cl #:hsx)
  (:import-from #:koya-core/schema #:model-name #:model-kind)
  (:import-from #:koya-server/usecases/schema #:ordered-models)
  (:import-from #:koya-server/web/lib/urls
                #:model-url #:media-page-url #:keys-url #:deploys-url #:webhook-log-url)
  (:import-from #:koya-server/web/ui/icon #:~icon #:~model-icon)
  (:import-from #:koya-server/web/ui/model-list #:~model-list #:~model-row)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:~space-nav
           #:~space-nav-button))
(in-package #:koya-server/web/ui/space-nav)

(defcomp ~item (&key href label current children)
  (hsx (a :href href :aria-current (and current "true") :class "space-nav-item" :title label :draggable "false"
         children
         (span :class "truncate" label))))

(defcomp ~group-label (&key id children)
  (hsx (p :id id :class "mt-6 mb-1.5 px-3 text-base font-semibold text-fg" children)))

(defcomp ~space-nav (&key space here)
  (flet ((current (place) (equal place here)))
    (let ((models (ordered-models space)))
      (hsx
       (nav :id "space-nav" :popover t :aria-label (say "Space ~a" space) :class "space-nav"
            :n-scope t :n-on-pagehide.window "$el.hidePopover()"
         (div :class "flex min-h-[2.125rem] items-center justify-between gap-2"
           (p :class "min-w-0 truncate text-2xl font-bold text-fg" :title space space)
           (button :type "button" :class "btn btn-icon space-nav-close" :aria-label (say "Close")
                   :commandfor "space-nav" :command "hide-popover"
             (~icon :name :close)))
         (when models
           (hsx (<> (~group-label :id "space-nav-models" (say "Models"))
                    (~model-list :space space :label "space-nav-models"
                      (loop :for model :in models
                            :for name := (model-name model)
                            :collect (hsx (~model-row :name name
                                            (~item :href (model-url space name) :label name :current (current name)
                                              (~model-icon :kind (model-kind model))))))))))
         (~group-label :id "space-nav-space" (say "Space"))
         (ul :class "space-y-0.5" :aria-labelledby "space-nav-space"
           (li (~item :href (media-page-url space) :label (say "Media") :current (current :media) (~icon :name :media)))
           (li (~item :href (webhook-log-url space) :label (say "Webhooks") :current (current :webhooks)
                 (~icon :name :webhook)))
           (li (~item :href (keys-url space) :label (say "Auth Keys") :current (current :keys) (~icon :name :key)))
           (li (~item :href (deploys-url space) :label (say "Schema Deploys") :current (current :deploys)
                 (~icon :name :history)))))))))

(defcomp ~space-nav-button (&key space)
  (hsx
   (button :type "button" :class "btn space-nav-open" :title space
           :commandfor "space-nav" :command "toggle-popover"
     (~icon :name :menu) (span :class "truncate" space))))
