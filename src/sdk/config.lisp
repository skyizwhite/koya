(defpackage #:koya-sdk/config
  (:use #:cl)
  (:import-from #:koya-core/schema
                #:make-field
                #:make-model
                #:make-custom-field
                #:custom-field-name
                #:make-webhook
                #:make-schema
                #:check-schema
                #:model-name
                #:model-was)
  (:export #:defwebhooks
           #:defmodel
           #:defcustomfield
           #:webhook
           #:current-schema
           #:clear-schema
           #:find-model))
(in-package #:koya-sdk/config)

(defvar *webhooks* '())

(defvar *models* '())

(defvar *custom-fields* '())

(defun clear-schema ()
  "Forget every model, custom field and webhook defined so far."
  (setf *webhooks* '()
        *models* '()
        *custom-fields* '()))

(defun model-key (name) (string-downcase (string name)))

(defun find-model (name)
  "The model defined as NAME, or NIL."
  (cdr (assoc (model-key name) *models* :test #'string=)))

(defun register-webhooks (webhooks)
  (make-schema :webhooks webhooks)
  (setf *webhooks* webhooks))

(defun register-model (model)
  (let* ((key (model-name model))
         (was (model-was model))
         (entry (assoc key *models* :test #'string=)))
    (when was
      (setf *models* (remove was *models* :key #'car :test #'string=)))
    (if entry
        (setf (cdr entry) model)
        (setf *models* (append *models* (list (cons key model)))))
    model))

(defun register-custom-field (custom)
  (let* ((key (custom-field-name custom))
         (entry (assoc key *custom-fields* :test #'string=)))
    (if entry
        (setf (cdr entry) custom)
        (setf *custom-fields* (append *custom-fields* (list (cons key custom)))))
    custom))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun field-forms (fields)
    `(list ,@(loop :for (fname ftype . options) :in fields
                   :collect `(make-field ',fname ,ftype
                                         ,@(loop :for (k v) :on options :by #'cddr
                                                 :append (list k `',v)))))))

(defmacro defcustomfield (name &body fields)
  "Define (or redefine) custom field NAME: a set of fields a model uses as one
field, e.g. (defcustomfield seo (title :text) (image :media)). Each field is
(NAME TYPE . OPTIONS) as in DEFMODEL, but cannot be a :slug, :custom or :repeater
field, be :unique or :internal, take :was or be named fieldId. A model uses it as (meta :custom :custom-field seo), and its value
is an object of these fields."
  `(register-custom-field (make-custom-field ',name ,(field-forms fields))))

(defun webhook (label url &key only on fields)
  "A webhook for DEFWEBHOOKS, e.g. (webhook \"revalidate\" url :on '(:publish :unpublish :delete)).
ONLY narrows it to one model or a list of them; without it the webhook fires for every model of
the space. ON narrows it to one event or a list of them (:publish :unpublish :delete :draft
:discard :deploy :submit); without it the webhook is sent every event but :submit, an inquiry
received, which reaches only a webhook whose ON names it. The payload's \"event\" says which.
FIELDS lists models, each with the fields the payload carries of it, e.g. '((contact subject topic));
a model it does not list is sent with every field. The id, an inquiry's status and the times are
sent always, and alone for a model listed with no field."
  (make-webhook label url :only only :on on :fields fields))

(defmacro defwebhooks (&rest webhooks)
  "Set the space's webhooks. Each form is evaluated and must produce a
(webhook label url &key only on fields); a webhook fires for every model unless :only
narrows it, and every event but :submit unless :on names the events, and sends every field of a
model unless :fields lists it. Re-evaluating replaces the whole list."
  `(register-webhooks (list ,@webhooks)))

(defmacro defmodel (name (&key kind preview-url public-url label was history (statuses nil statuses-given)) &body fields)
  "Define (or redefine) model NAME. KIND is :list, :object or :inquiry and must
be given.
Each field is (NAME TYPE . OPTIONS) and is taken literally, e.g.
(tags :reference :model tag :many t).
WAS names the model this one was called before, and :WAS on a field names the
field it was called before; a deploy renames them and moves the stored content
with them. Both are taken literally and are dropped once the deploy has applied
them, so PULL never brings them back.
:HELP on a field is a string the editor shows under the field's name, to say
what it expects, e.g. (cover :media :help \"1200x630\").
:CUSTOM-FIELD names a custom field made with DEFCUSTOMFIELD, for a :custom
field, e.g. (meta :custom :custom-field seo).
PREVIEW-URL and PUBLIC-URL are evaluated; they are URL templates for the admin UI,
starting with http:// or https://, where {CONTENT_ID}, {CONTENT_SLUG} and
{DRAFT_KEY} are substituted, e.g.
\"https://example.com/blog/{CONTENT_SLUG}?draft-key={DRAFT_KEY}\".
{CONTENT_SLUG} is the model's :slug field, published in PUBLIC-URL and the
draft's in PREVIEW-URL; a template using it needs one, and no link is shown
while it is blank.
LABEL names the :text or :slug field whose value the admin UI shows for a
content -- in lists, reference pickers and the history. Without one a content
is shown by its id.
HISTORY, when true, keeps every write to the model's contents for the admin
UI's history and its restore. Without it no history is kept, and deploying a
model that had one deletes its history, which is destructive.
An :inquiry model keeps what a site's form sends; its fields are :text,
:textarea, :number, :boolean, :date, :datetime or :select, none of them unique.
A field of it with :INTERNAL true is the owner's notes, filled in on the admin
UI and never sent by the form, e.g. (assignee :select :options (\"Sato\") :internal t);
it cannot be :required, and turning it internal or back removes its values.
STATUSES, taken literally, lists the statuses its inquiries move through, at
least one; a new inquiry starts at the first. Each is a string, or a list of
the string and :ARCHIVED or :WAS, e.g.
(\"New\" \"Replied\" (\"Closed\" :archived t :was \"Done\")): an inquiry at an
archived status is left out of the admin UI's list until it is filtered by
that status, and :WAS renames a status and moves its inquiries with it."
  (unless (member kind '(:list :object :inquiry))
    (error "defmodel ~(~a~): :kind must be given as :list, :object or :inquiry, got ~s" name kind))
  `(register-model
    (make-model ',name ,kind
                ,(field-forms fields)
                :preview-url ,preview-url
                :public-url ,public-url
                :label ',label
                :history ,history
                :was ',was
                ,@(and statuses-given `(:statuses ',statuses)))))

(defun current-schema ()
  "Return the validated schema built from all definitions so far."
  (check-schema (make-schema :webhooks *webhooks*
                             :custom-fields (mapcar #'cdr *custom-fields*)
                             :models (mapcar #'cdr *models*))))
