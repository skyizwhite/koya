(defpackage #:koya-server/web/ui/model-list
  (:use #:cl #:hsx)
  (:import-from #:koya-server/domain/errors #:koya-error)
  (:import-from #:koya-server/usecases/schema #:arrange-models)
  (:import-from #:koya-server/web/lib/http #:param #:form-list)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:import-from #:koya-server/web/ui/toast #:~toast #:action-refused #:form-missing)
  (:import-from #:ningle-actions #:defaction)
  (:export #:~model-list
           #:~model-row
           #:save-order))
(in-package #:koya-server/web/ui/model-list)

(defaction save-order :post (params)
  (let ((names (form-list params "model")))
    (if (null names)
        (form-missing)
        (handler-case
            (progn (arrange-models (or (param params "space") "") names)
                   (hsx (~toast :message (say "Order saved."))))
          (koya-error (e) (action-refused e))))))

(defcomp ~model-list (&key space label children)
  (hsx
   (form :method "post" :action (save-order :space space) :n-scope "koya.savedOrder()" :n-on-change "save($el)"
         :n-on-pageshow.window "e.persisted && catchUp()"
     (ul :class "space-y-0.5" :id "model-list" :aria-labelledby label
         :n-ref "models" :n-on-init "koya.sortable($el); keep($el)"
       children))))

(defcomp ~model-row (&key name children)
  (hsx
   (li :class "model-row"
     (input :type "hidden" :name "model" :value name)
     children
     (span :class "model-grip" :role "button" :tabindex "0" :aria-label (say "Move ~a" name)
           :title (say "Drag, or press the arrow keys")
           :n-on-pointerdown "koya.grabOrTouch($refs.models, $el, e)" :n-on-keydown "koya.moveByKey($refs.models, $el, e)"
       "⠿"))))
