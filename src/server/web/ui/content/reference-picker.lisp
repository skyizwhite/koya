(defpackage #:koya-server/web/ui/content/reference-picker
  (:use #:cl #:hsx)
  (:import-from #:ningle-actions #:defaction)
  (:import-from #:koya-server/web/lib/http #:param #:set-response-status)
  (:import-from #:koya-server/web/lib/paging #:page-number)
  (:import-from #:koya-core/schema #:model-name)
  (:import-from #:koya-server/usecases/schema #:find-model)
  (:import-from #:koya-server/usecases/listing #:content-page)
  (:import-from #:koya-server/domain/content #:content-id #:content-label)
  (:import-from #:koya-server/web/ui/elements #:~empty-state #:~search-form)
  (:import-from #:koya-server/web/ui/picker #:~picker-dialog)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:reference-picker
           #:reference-picker-search
           #:reference-picker-more
           #:~reference-picker-dialog))
(in-package #:koya-server/web/ui/content/reference-picker)

(defparameter +picker-size+ 20)

(defun picker-items (space model search page)
  (multiple-value-bind (contents total pages)
      (content-page space model :page page :page-size +picker-size+ :search-text search :published-only t)
    (declare (ignore total))
    (values contents
            (and (< page pages)
                 (reference-picker-more :space space :model (model-name model)
                                        :q (or search "") :page (1+ page))))))

(defcomp ~pick-item (&key model content)
  (let ((id (content-id content))
        (label (content-label content model)))
    (hsx
     (li
       (button :type "button" :data-id id
               :class "flex w-full items-center gap-2 rounded-md px-3 py-2 text-left text-sm ring-accent hover:bg-accent/5 disabled:opacity-50"
               :n-on-click "pick({ id })" :n-bind-class.ring-2 "has(id)" :n-bind-disabled "taken(id)" :n-bind-ariapressed "many ? String(has(id)) : null"
         (span :class "min-w-0 flex-1 truncate" label))))))

(defcomp ~pick-items (&key model items more)
  (hsx
   (<> (loop :for content :in items :collect
         (hsx (~pick-item :model model :content content)))
       (when more
         (hsx (li :id more :class "py-2 text-center text-xs text-muted" :data-action more :n-on-init "koya.reveal(e)" :n-on-revealed "$get(action)"
                (say "Loading…")))))))

(defcomp ~pick-list (&key space model search)
  (multiple-value-bind (items more) (picker-items space model search 1)
    (hsx
     (div :id "reference-picker-list"
       (if items
           (hsx (ul :class "space-y-1"
                  (~pick-items :model model :items items :more more)))
           (hsx (~empty-state (say "No contents."))))))))

(defcomp ~picker-body (&key space model search)
  (let ((model-name (model-name model)))
    (hsx
     (div :id "reference-picker-body" :class "space-y-4"
       (~search-form :class "flex gap-2"
             :url (reference-picker-search :space space :model model-name)
         (input :type "search" :name "q" :value (or search "") :placeholder (say "Search ~a" model-name)
                :class "input" :aria-label (say "Search")))
       (~pick-list :space space :model model :search search)))))

(defun picker-target (params)
  (let ((space (param params "space"))
        (name (param params "model")))
    (and space name (find-model space name))))

(defun unknown ()
  (set-response-status 404)
  (hsx (div :id "reference-picker-body" :class "text-sm text-danger" (say "Unknown model."))))

(defaction reference-picker :get (params)
  (let ((model (picker-target params)))
    (if model
        (hsx (~picker-body :space (param params "space") :model model :search (param params "q")))
        (unknown))))

(defaction reference-picker-search :get (params)
  (let ((model (picker-target params)))
    (if model
        (hsx (~pick-list :space (param params "space") :model model :search (param params "q")))
        (unknown))))

(defaction reference-picker-more :get (params)
  (let ((model (picker-target params))
        (space (param params "space")))
    (if model
        (multiple-value-bind (items more) (picker-items space model (param params "q") (page-number params))
          (let ((asked (reference-picker-more :space space :model (param params "model")
                                              :q (or (param params "q") "") :page (page-number params))))
            (hsx (<> (ul :id asked :n-swap "before"
                       (~pick-items :model model :items items :more more))
                     (li :id asked :hidden t)))))
        (unknown))))

(defcomp ~reference-picker-dialog (&key space)
  (hsx (~picker-dialog :id "reference-picker" :class "max-w-xl" :title (say "Contents")
                       :url (reference-picker :space space) :add-label (say "Add"))))
