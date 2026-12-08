(defpackage #:koya-server/web/ui/content/field-input
  (:use #:cl #:hsx)
  (:import-from #:koya-core/schema
                #:field-name #:field-type #:field-option #:field-required-p #:field-many-p
                #:field-row-kinds #:custom-field-name)
  (:import-from #:koya-core/data #:array-p #:blank-p)
  (:import-from #:koya-server/web/lib/forms #:field-param-name #:value->string)
  (:import-from #:koya-server/domain/media #:media-filename #:media-alt)
  (:import-from #:koya-server/web/lib/presenters #:media-url)
  (:import-from #:koya-server/usecases/settings #:display-timezone-name)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:export #:~field-input #:~custom-input #:~repeater-input #:~reference-card))
(in-package #:koya-server/web/ui/content/field-input)

(defun present-p (value) (and value (not (eq value :null))))

(defun selected-p (value option)
  (if (present-p value)
      (if (array-p value)
          (and (find option value :test #'equal) t)
          (equal option value))
      nil))

(defcomp ~reference-card (&key name id label href many)
  (hsx
   (li :class "flex w-fit max-w-full items-center gap-2 rounded-md border border-line bg-panel px-3 py-2"
     (when many
       (hsx (span :class "cursor-move select-none text-muted" :aria-hidden "true" :n-on-pointerdown "koya.grab($refs.list, $el)" "⠿")))
     (if href
         (hsx (a :href href :class "min-w-0 flex-1 truncate text-sm font-medium hover:underline" label))
         (hsx (span :class "min-w-0 flex-1 truncate text-sm text-muted" label)))
     (when many
       (hsx (<> (button :type "button" :class "btn btn-icon py-1" :aria-label (format nil "Move ~a up" label) :n-on-click "koya.moveRow($refs.list, $el, -1)"
                  (~icon :name :up))
                (button :type "button" :class "btn btn-icon py-1" :aria-label (format nil "Move ~a down" label) :n-on-click "koya.moveRow($refs.list, $el, 1)"
                  (~icon :name :down)))))
     (button :type "button" :class "btn btn-icon py-1" :aria-label (format nil "Remove ~a" label) :n-on-click "koya.removeRow($refs.list, $el)"
       (~icon :name :close))
     (input :type "hidden" :name name :value id))))

(defcomp ~reference-control (&key field name references)
  (let ((many (field-many-p field)))
    (hsx
     (div :class "space-y-2"
          :n-scope (if many "koya.references({ model }, true)" "koya.references({ model }, false)")
          :data-model (field-option field :model)
       (ul :id name :class "space-y-2 empty:hidden" :n-ref "list"
           :n-on-init (and many "koya.sortable($el)")
         (loop :for reference :in references :collect
           (hsx (~reference-card :name name :many many
                                 :id (getf reference :id) :label (getf reference :label)
                                 :href (getf reference :href)))))
       (button :type "button" :class "btn" :n-on-click "choose()"
         (~icon :name :plus) (if many "Add" "Select"))))))

(defcomp ~media-control (&key name value media)
  (let ((url (if media (media-url media :absolute nil) ""))
        (alt (if media (media-alt media) ""))
        (label (cond (media (media-filename media))
                     ((not (blank-p value)) (format nil "~a (missing)" value))
                     (t "No image"))))
    (hsx
     (div :class "flex items-start gap-4"
          :n-scope "koya.mediaField({ id, url, alt, name })"
          :data-id (or value "") :data-url url :data-alt alt :data-name label
       (input :type "hidden" :id name :name name :value (or value "") :n-ref "input"
              :n-bind-value "media.id")
       (img :src url :alt alt
            :class (clsx "h-24 w-24 rounded-md border border-line bg-panel object-contain" (unless media "hidden"))
            :n-bind-src "media.url" :n-bind-alt "media.alt" :n-bind-class.hidden "!media.url")
       (div :class "space-y-2 text-sm"
         (div :class "text-muted" :n-bind-textcontent "media.name" label)
         (div :class "flex gap-2"
           (button :type "button" :class "btn" :n-on-click "choose()"
             (~icon :name :media) "Select")
           (button :type "button" :class "btn" :hidden (blank-p value)
                   :n-on-click "clear()" :n-bind-hidden "!media.id"
             (~icon :name :close) "Clear")))))))

(defcomp ~media-entry (&key name id media)
  (let ((url (if media (media-url media :absolute nil) ""))
        (alt (if media (media-alt media) ""))
        (label (cond (media (media-filename media)) (id (format nil "~a (missing)" id)) (t ""))))
    (hsx
     (li :class "w-28 space-y-1"
         :n-scope "{ media: { id, url, alt, name } }"
         :data-id (or id "") :data-url url :data-alt alt :data-name label
       (img :src url :alt alt :n-bind-src "media.url" :n-bind-alt "media.alt"
            :draggable "false" :n-on-pointerdown "koya.grab($refs.list, $el)"
            :class "h-28 w-28 cursor-move rounded-md border border-line bg-panel object-contain")
       (div :class "truncate text-xs text-muted" :title label :n-bind-title "media.name" :n-bind-textcontent "media.name"
         label)
       (div :class "flex gap-1"
         (button :type "button" :class "btn btn-icon py-1" :aria-label "Move image left" :n-on-click "koya.moveRow($refs.list, $el, -1)"
           (~icon :name :prev))
         (button :type "button" :class "btn btn-icon py-1" :aria-label "Move image right" :n-on-click "koya.moveRow($refs.list, $el, 1)"
           (~icon :name :next))
         (button :type "button" :class "btn btn-icon py-1" :aria-label "Remove image" :n-on-click "koya.removeRow($refs.list, $el)"
           (~icon :name :close)))
       (input :type "hidden" :name name :value (or id "") :n-bind-value "media.id")))))

(defcomp ~media-list-control (&key name entries)
  (hsx
   (div :class "space-y-2" :n-scope "koya.mediaList()"
     (ul :id name :class "flex flex-wrap gap-3 empty:hidden" :n-ref "list"
         :n-on-init "koya.sortable($el, 'x')"
       (loop :for (id . media) :in entries :collect (hsx (~media-entry :name name :id id :media media))))
     (template :n-ref "template" (~media-entry :name name))
     (button :type "button" :class "btn" :n-on-click "add()"
       (~icon :name :media) "Add"))))

(defcomp ~field-error (&key field parent error)
  (hsx (p :id (format nil "~a-error" (field-param-name field parent)) :class "text-xs text-danger" :hidden (null error) error)))

(defcomp ~custom-input (&key field present error children)
  (let* ((name (field-param-name field))
         (required (field-required-p field))
         (on (or required present)))
    (hsx
     (div :class "space-y-1.5" :n-scope (if on "koya.customField(true)" "koya.customField(false)")
       (div :class "flex items-center justify-between gap-3"
         (div :id (format nil "~a-label" name) :class "label"
           (field-name field)
           (span :class "ml-2 text-xs font-normal text-muted" "custom")
           (when required (hsx (span :class "ml-1 text-danger" "*")))
           (when (field-option field :help)
             (hsx (span :id (format nil "~a-help" name) :class "ml-3 text-xs font-normal text-muted"
                    (field-option field :help)))))
         (unless required
           (hsx (button :type "button" :class "btn" :hidden (not on)
                        :n-bind-hidden "!on" :n-on-click "remove()"
                  (~icon :name :close) (format nil "Remove ~a" (field-name field))))))
       (input :type "hidden" :name name :value "on" :disabled (not on) :n-ref "marker"
              :n-bind-disabled "!on")
       (unless required
         (hsx (div :class "rounded-md border border-dashed border-line p-4" :hidden on
                   :n-bind-hidden "on"
                (button :type "button" :class "btn" :n-on-click "add()"
                  (~icon :name :plus) (format nil "Add ~a" (field-name field))))))
       (fieldset :id name :aria-labelledby (format nil "~a-label" name)
                 :class "space-y-4 rounded-md border border-line p-4"
                 :hidden (not on) :disabled (not on)
                 :n-bind-hidden "!on" :n-bind-disabled "!on"
         children)
       (~field-error :field field :error error)))))

(defcomp ~repeater-input (&key field add-url error children)
  (let ((name (field-param-name field)))
    (hsx
     (div :class "space-y-1.5" :n-scope "koya.repeater({ action })" :data-action add-url
       (div :id (format nil "~a-label" name) :class "label"
         (field-name field)
         (span :class "ml-2 text-xs font-normal text-muted" "repeater")
         (when (field-required-p field) (hsx (span :class "ml-1 text-danger" "*")))
         (when (field-option field :help)
           (hsx (span :id (format nil "~a-help" name) :class "ml-3 text-xs font-normal text-muted"
                  (field-option field :help)))))
       (div :class "space-y-3 rounded-md border border-line p-4"
         (div :id (format nil "~a-rows" name) :class "space-y-3 empty:hidden" :role "list" :aria-labelledby (format nil "~a-label" name)
              :n-ref "rows" :n-on-init "koya.sortable($el)"
           children)
         (div :class "flex items-center gap-2"
           (select :aria-label (format nil "Custom field of a new ~a row" (field-name field)) :n-ref "kind" :class "w-auto"
             (loop :for kind :in (field-row-kinds field) :collect
               (hsx (option :value (custom-field-name kind) (custom-field-name kind)))))
           (button :type "button" :class "btn" :n-on-click "add($refs.kind)"
             (~icon :name :plus) "Add row")))
       (~field-error :field field :error error)))))

(defcomp ~field-heading (&key field)
  (hsx
   (<> (field-name field)
       (span :class "ml-2 text-xs font-normal text-muted" (string-downcase (symbol-name (field-type field))))
       (when (field-required-p field) (hsx (span :class "ml-1 text-danger" "*"))))))

(defun group-p (type) (member type '(:select :reference :media)))

(defun one-control-p (type) (not (or (group-p type) (eq type :richtext))))

(defcomp ~group (&key label children)
  (if label
      (hsx (div :role "group" :aria-labelledby label children))
      (hsx (<> children))))

(defcomp ~field-input (&key field parent value error references media)
  (let* ((name (field-param-name field parent))
         (id name)
         (label-id (format nil "~a-label" name))
         (type (field-type field))
         (string (value->string field value)))
    (hsx
     (div :class "space-y-1.5"
       (if (one-control-p type)
           (hsx (label :for id :class "label" (~field-heading :field field)))
           (hsx (div :id label-id :class "label" (~field-heading :field field))))
       (when (field-option field :help)
         (hsx (p :id (format nil "~a-help" name) :class "text-xs text-muted" (field-option field :help))))
       (~group :label (and (group-p type) label-id)
         (case type
           ((:text :slug)
            (hsx (input :type "text" :id id :name name :value string :class "input")))
           (:textarea
            (hsx (textarea :id id :name name :rows 5 :class "input" string)))
           (:richtext
            (hsx
             (div :class "richtext"
               (input :type "hidden" :id id :name name :value string)
               (div :class "quill-editor" :data-input id :data-label label-id
                    :n-on-init "koya.quill($el, { input, label })"))))
           (:number
            (hsx (input :type "number" :id id :name name :value string :step "any" :class "input")))
           (:boolean
            (hsx (label :class "inline-flex items-center gap-2 text-sm"
                   (input :type "checkbox" :id id :name name :checked (eq value t))
                   "true")))
           (:date
            (hsx (input :type "date" :id id :name name :value string :class "input")))
           (:datetime
            (hsx (<> (input :type "datetime-local" :id id :name name :value string :class "input")
                     (p :class "text-xs text-muted" (display-timezone-name)))))
           (:select
            (let ((many (field-many-p field)))
              (hsx (div :class "flex flex-wrap gap-3"
                     (unless (or many (field-required-p field))
                       (hsx (label :class "inline-flex items-center gap-1.5 text-sm"
                              (input :type "radio" :name name :value "" :checked (not (present-p value)))
                              "None")))
                     (loop :for option :in (field-option field :options) :collect
                       (hsx (label :class "inline-flex items-center gap-1.5 text-sm"
                              (input :type (if many "checkbox" "radio") :name name :value option
                                     :checked (selected-p value option))
                              option)))))))
           (:reference
            (hsx (~reference-control :field field :name name :references references)))
           (:media
            (if (field-many-p field)
                (hsx (~media-list-control :name name
                                          :entries (and (present-p value) (array-p value)
                                                        (map 'list (lambda (id) (cons id (cdr (assoc id media :test #'equal)))) value))))
                (hsx (~media-control :name name :value (and (present-p value) (stringp value) value) :media media))))
           (t (hsx (input :type "text" :id id :name name :value string :class "input")))))
       (~field-error :field field :parent parent :error error)))))
