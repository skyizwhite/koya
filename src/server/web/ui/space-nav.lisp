(defpackage #:koya-server/web/ui/space-nav
  (:use #:cl #:hsx)
  (:import-from #:koya-core/schema #:model-name #:model-kind)
  (:import-from #:koya-server/usecases/schema #:ordered-models)
  (:import-from #:koya-server/web/lib/urls
                #:model-url #:media-page-url #:keys-url #:deploys-url #:webhook-log-url)
  (:import-from #:koya-server/web/ui/icon #:~icon #:~model-icon)
  (:import-from #:koya-server/web/ui/side-nav #:~side-nav #:~side-nav-item #:~side-nav-back)
  (:import-from #:koya-server/web/ui/model-list #:~model-list #:~model-row)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:~space-nav))
(in-package #:koya-server/web/ui/space-nav)

(defcomp ~group-label (&key id children)
  (hsx (p :id id :class "mt-6 mb-1.5 px-3 text-base font-semibold text-fg" children)))

(defcomp ~space-nav (&key space here)
  (flet ((current (place) (equal place here)))
    (let ((models (ordered-models space)))
      (hsx
       (~side-nav :label (say "Space ~a" space) :title space
         (when models
           (hsx (<> (~group-label :id "space-nav-models" (say "Models"))
                    (~model-list :space space :label "space-nav-models"
                      (loop :for model :in models
                            :for name := (model-name model)
                            :collect (hsx (~model-row :name name
                                            (~side-nav-item :href (model-url space name) :label name :current (current name)
                                              (~model-icon :kind (model-kind model))))))))))
         (~group-label :id "space-nav-space" (say "Space"))
         (ul :class "space-y-0.5" :aria-labelledby "space-nav-space"
           (li (~side-nav-item :href (media-page-url space) :label (say "Media") :current (current :media)
                 (~icon :name :media)))
           (li (~side-nav-item :href (webhook-log-url space) :label (say "Webhooks") :current (current :webhooks)
                 (~icon :name :webhook)))
           (li (~side-nav-item :href (keys-url space) :label (say "Auth Keys") :current (current :keys)
                 (~icon :name :key)))
           (li (~side-nav-item :href (deploys-url space) :label (say "Schema Deploys") :current (current :deploys)
                 (~icon :name :history)))
           (~side-nav-back)))))))
