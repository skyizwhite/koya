(defpackage #:koya-spec/core/schema
  (:use #:cl #:rove)
  (:import-from #:koya-core/schema
                #:make-field #:make-model #:make-schema #:field-name #:field-type #:field-option
                #:field-was #:model-field #:model-kind #:model-was #:model-forget-renames
                #:schema-model #:model-public-url
                #:model-label #:model-history-p #:make-webhook #:webhook-only #:webhook-covers-p #:webhook-on #:webhook-takes-p #:webhook-fields-of #:schema-error
                #:schema-errors #:check-schema
                #:check-deployable
                #:make-custom-field #:custom-field-name #:custom-field-fields #:field-fields
                #:field-row-kinds #:field-row-kind #:model-fields #:model-options #:map-data-fields #:field-key
                #:field-value #:without-field #:row-kind #:row-field-id #:row-fields #:key-name
                #:model-statuses)
  (:import-from #:access
                #:access #:accesses)
  (:export #:sample-schema #:with-seo #:blocks-schema))
(in-package #:koya-spec/core/schema)

(defun sample-schema ()
  (make-schema
   :webhooks (list (make-webhook "hook" "https://example.com/hook")
                   (make-webhook "blog-only" "https://example.com/blog-hook" :only '(blog)))
   :models (list (make-model "blog" :list
                             (list (make-field :title :text :required t :max-length 100)
                                   (make-field :slug :slug)
                                   (make-field :content :richtext)
                                   (make-field :tags :reference :model "tag" :many t)
                                   (make-field :event-at :datetime)))
                 (make-model "tag" :list (list (make-field :name :text :required t)))
                 (make-model "about" :object (list (make-field :body :richtext))
                             :preview-url "https://x/about?draft-key={DRAFT_KEY}"
                             :public-url "https://x/about"))))

(deftest the-symbols-t-nil-and-null-name-what-a-lisp-schema-names
  (ok (equal (field-option (make-field :a :reference :model 'null) :model) "null"))
  (ok (equal (field-option (make-field :a :reference :model t) :model) "t"))
  (ok (equal (field-option (make-field :a :select :options '(draft t nil null)) :options) '("draft" "t" "nil" "null")))
  (ok (equal (field-was (make-field :a :text :was 'null)) "null"))
  (ok (equal (model-was (make-model "x" :list nil :was 'null)) "null"))
  (ok (equal (webhook-only (make-webhook "h" "https://e.x/" :only 'null)) '("null")))
  (ok (equal (webhook-only (make-webhook "h" "https://e.x/" :only '(t null))) '("t" "null"))))

(deftest url-templates-are-web-addresses
  (dolist (url '("javascript:alert(1)" " https://x" "data:text/html,x" "//x/about" "/about" "http://" "https:x"))
    (ok (signals (make-model "about" :object '() :preview-url url) 'schema-error) (format nil "preview ~s" url))
    (ok (signals (make-model "about" :object '() :public-url url) 'schema-error) (format nil "public ~s" url)))
  (ok (make-model "about" :object '() :preview-url "http://localhost:3000/about?draft-key={DRAFT_KEY}"))
  (ok (make-model "about" :object '() :public-url "HTTPS://x/about") "the scheme is not case sensitive"))

(deftest webhook-urls-are-web-addresses
  (dolist (url '("javascript:alert(1)" "ftp://x/hook" "file:///etc/passwd" "gopher://x" "//x/hook" "/hook" "http://"))
    (ok (signals (make-webhook "hook" url) 'schema-error) url))
  (ok (make-webhook "hook" "http://site:3000/api/revalidate"))
  (ok (make-webhook "hook" "HTTPS://example.com/hook")))

(deftest constructors
  (testing "field names are camelCased"
    (ok (string= (field-name (make-field :event-at :datetime)) "eventAt")))
  (testing "rejects unknown types and options"
    (ok (signals (make-field :x :nope) 'schema-error))
    (ok (signals (make-field :x :select) 'schema-error) "select needs options")
    (ok (signals (make-field :x :reference) 'schema-error) "reference needs model")
    (ok (make-field :x :slug) "a slug takes nothing to make it from")
    (ok (signals (make-field :x :slug :from :title) 'schema-error) "a slug is typed, not made from another field")
    (ok (signals (make-field :x :slug :unique t) 'schema-error) "a slug is unique without saying so")
    (ok (signals (make-field "Bad Name" :text) 'schema-error))
    (ok (signals (make-field (format nil "title~%") :text) 'schema-error) "no trailing newline")
    (ok (signals (make-field :x :text :pattern 5) 'schema-error) "pattern must be a string")
    (ok (signals (make-field :x :text :required "yes") 'schema-error))
    (flet ((refusal (&rest args)
             (handler-case (progn (apply #'make-field args) nil)
               (schema-error (e) (princ-to-string e)))))
      (dolist (args '((:x :text :unique "yes") (:x :select :options ("a") :many "yes")
                      (:x :boolean :default "yes") (:x :number :integer "yes")))
        (let ((option (car (last args 2))))
          (ok (search (format nil "option ~(~a~) must be true or false" option) (or (apply #'refusal args) ""))
              (format nil "~(~a~) is true or false" option))))
      (ok (search "maxLength must be a positive integer" (refusal :x :text :max-length 0)) "a max length is positive")
      (ok (search "maxLength must be a positive integer" (refusal :x :text :max-length 2.5)) "and whole")
      (ok (search "min must be a number" (refusal :x :number :min "1")) "a min is a number"))
    (ok (signals (make-field :x :select :options "abc") 'schema-error) "options must be a list")
    (ok (make-field :x :select :options '("a, b" "c"))
        "an option with a comma is a field still, so a schema stored with one is read")
    (ok (signals (check-deployable (make-schema :models (list (make-model "m" :list (list (make-field :x :select :options '("a, b" "c")))))))
                 'schema-error)
        "but it is not deployed: a list joined with commas is read split at them")
    (ok (check-deployable (make-schema :models (list (make-model "m" :list (list (make-field :x :select :options '("a" "b")))))))
        "options without commas are")
    (ok (equal (field-option (make-field :x :select :options '(news tech)) :options) '("news" "tech"))
        "symbol options are downcased like model names")
    (ok (signals (make-schema :webhooks "https://x") 'schema-error) "webhooks must be a list")
    (ok (signals (make-webhook "" "https://x") 'schema-error) "label needed")
    (ok (signals (make-webhook "x" "") 'schema-error) "url needed")
    (ok (signals (make-schema :webhooks '("https://x")) 'schema-error) "a bare URL is not a webhook")
    (ok (signals (make-schema :webhooks (list (make-webhook "a" "https://x") (make-webhook "a" "https://y"))) 'schema-error)
        "labels are unique within a space")
    (testing ":only"
      (ok (null (webhook-only (make-webhook "a" "https://a"))) "absent means every model")
      (ok (equal (webhook-only (make-webhook "a" "https://a" :only 'blog)) '("blog")) "one name is a list of one")
      (ok (equal (webhook-only (make-webhook "a" "https://a" :only '(blog about))) '("blog" "about")))
      (ok (webhook-covers-p (make-webhook "a" "https://a") "anything"))
      (ok (webhook-covers-p (make-webhook "a" "https://a" :only '(blog about)) "about"))
      (ng (webhook-covers-p (make-webhook "a" "https://a" :only '(blog)) "about"))
      (ok (signals (make-webhook "a" "https://a" :only "Not A Slug") 'schema-error))
      (ok (signals (make-webhook "a" "https://a" :only 5) 'schema-error))
      (ok (signals (make-webhook "a" "https://a" :only '(blog blog)) 'schema-error) "no duplicates"))
    (testing ":on"
      (let ((every (make-webhook "a" "https://a")))
        (ok (webhook-takes-p every "draft") "absent means every event")
        (ng (webhook-takes-p every "submit") "but submit, which carries what a visitor wrote and is asked for by name"))
      (ok (equal (webhook-on (make-webhook "a" "https://a" :on :publish)) '("publish")) "one event is a list of one")
      (let ((hook (make-webhook "a" "https://a" :on '(:submit "publish"))))
        (ok (equal (webhook-on hook) '("submit" "publish")) "a keyword is downcased like a model name")
        (ok (webhook-takes-p hook "submit"))
        (ng (webhook-takes-p hook "draft") "and an event it does not name is not sent"))
      (ok (signals (make-webhook "a" "https://a" :on '(:saved)) 'schema-error) "only events koya sends")
      (ok (signals (make-webhook "a" "https://a" :on 5) 'schema-error))
      (ok (signals (make-webhook "a" "https://a" :on '(:draft :draft)) 'schema-error) "no duplicates"))
    (testing ":fields"
      (let ((hook (make-webhook "a" "https://a" :fields '((blog title event-at "body") ("contact")))))
        (ok (equal (webhook-fields-of hook "blog") '("title" "eventAt" "body")) "a symbol is camelCased like a field's name")
        (ok (null (webhook-fields-of hook "contact")) "a model with none sends none")
        (ok (eq (webhook-fields-of hook "tag") :all) "and one it does not name sends every one"))
      (dolist (fields '(5 (blog) (("Not A Slug" title)) ((blog . title)) ((blog 5)) ((blog "Not a field"))
                        ((blog title) (blog body)) ((blog title title))))
        (ok (signals (make-webhook "a" "https://a" :fields fields) 'schema-error) (format nil "~s is refused" fields))))
    (ok (signals (make-model (format nil "blog~%") :list nil) 'schema-error) "no trailing newline"))
  (testing "model names must be slugs"
    (ok (signals (make-model "Blog Post" :list nil) 'schema-error))
    (ok (signals (make-model "blog" :weird nil) 'schema-error)))
  (testing "duplicates"
    (ok (signals (make-model "m" :list (list (make-field :a :text) (make-field :a :text))) 'schema-error))
    (ok (signals (make-schema :models (list (make-model "m" :list nil) (make-model "m" :list nil))) 'schema-error))))

(deftest renames
  (testing ":was names what something used to be called"
    (ok (string= (field-was (make-field :subtitle :text :was :lede)) "lede") "camelCased like a field name")
    (ok (string= (model-was (make-model "article" :list nil :was 'post)) "post"))
    (ok (null (field-was (make-field :subtitle :text))))
    (ok (field-was (make-field :subtitle :media :was :picture)) ":was is allowed on every type"))
  (testing "a rename must name something other than itself"
    (ok (signals (make-field :title :text :was :title) 'schema-error))
    (ok (signals (make-model "blog" :list nil :was 'blog) 'schema-error))
    (ok (signals (make-field :title :text :was "Not A Field") 'schema-error))
    (ok (signals (make-field :title :text :was :created-at) 'schema-error) "system fields are not renamed")
    (ok (signals (make-model "blog" :list nil :was "Not A Model") 'schema-error)))
  (testing "within a model a rename is unambiguous"
    (ok (signals (make-model "m" :list (list (make-field :a :text :was :old)
                                             (make-field :b :text :was :old)))
                 'schema-error)
        "two fields cannot come from the same one")
    (ok (signals (make-model "m" :list (list (make-field :old :text)
                                             (make-field :new :text :was :old)))
                 'schema-error)
        "a field cannot be renamed from one the model still declares"))
  (testing "the server stores the shape, not the instruction"
    (let ((stored (model-forget-renames
                   (make-model "article" :list (list (make-field :subtitle :text :required t :was :lede))
                               :was 'post :public-url "https://x"))))
      (ok (null (model-was stored)))
      (ok (null (field-was (model-field stored :subtitle))))
      (ok (field-option (model-field stored :subtitle) :required) "the rest of the field is untouched")
      (ok (string= (model-public-url stored) "https://x"))))
  (testing "an option given as nothing is not a rename"
    (ok (null (field-was (make-field :subtitle :text :was nil))))
    (ok (null (model-was (make-model "article" :list nil :was nil))))))

(deftest lookups
  (let* ((schema (sample-schema))
         (blog (schema-model schema :blog)))
    (ok (eq (model-kind blog) :list))
    (ok (eq (model-kind (schema-model schema "about")) :object))
    (ok (model-field blog :event-at))
    (ok (eq (field-type (model-field blog "eventAt")) :datetime))
    (ok (signals (make-field :published-at :datetime) 'schema-error) "system field names are reserved")
    (ng (model-field blog :nope))))

(deftest cross-references
  (ok (null (schema-errors (sample-schema))))
  (let ((broken (make-schema :models (list (make-model "m" :list (list (make-field :r :reference :model "ghost")))))))
    (ok (= (length (schema-errors broken)) 1))
    (ok (signals (check-schema broken) 'schema-error)))
  (testing "a list model has one slug at most, and an object model none"
    (let ((broken (make-schema :models (list (make-model "m" :list (list (make-field :a :slug) (make-field :b :slug)))))))
      (ok (signals (check-deployable broken) 'schema-error) "a slug is a key, so there is one to find a content by")
      (ok (null (schema-errors broken)) "but a schema stored or exported before the rule is still read"))
    (let ((broken (make-schema :models (list (make-model "m" :object (list (make-field :s :slug)))))))
      (ok (signals (check-deployable broken) 'schema-error) "the one object of a model is found by its model")
      (ok (null (schema-errors broken))))
    (ok (check-deployable (make-schema :models (list (make-model "m" :list (list (make-field :s :slug))))))
        "one slug in a list model is deployed"))
  (testing "a URL template fills in the slug only where there is one"
    (dolist (key '(:preview-url :public-url))
      (let ((template "https://x/{CONTENT_SLUG}"))
        (ok (= (length (schema-errors (make-schema :models (list (make-model "m" :list (list (make-field :title :text))
                                                                             key template)))))
               1)
            (format nil "~(~a~) on a model without a slug field" key))
        (ok (null (schema-errors (make-schema :models (list (make-model "m" :list (list (make-field :s :slug))
                                                                        key template)))))
            (format nil "~(~a~) on a model with one" key)))))
  (testing "two models cannot be renamed from the same one"
    (let ((broken (make-schema :models (list (make-model "article" :list nil :was 'post)
                                             (make-model "news" :list nil :was 'post)))))
      (ok (= (length (schema-errors broken)) 1)
          "only one of them could have the contents, so neither is applied")
      (ok (signals (check-schema broken) 'schema-error))))
  (testing "a model cannot be renamed from one the schema still declares"
    (let ((broken (make-schema :models (list (make-model "post" :list nil)
                                             (make-model "article" :list nil :was 'post)))))
      (ok (= (length (schema-errors broken)) 1))
      (ok (signals (check-schema broken) 'schema-error)))
    (ok (null (schema-errors (make-schema :models (list (make-model "article" :list nil :was 'post)))))
        "naming a model that is gone is the whole point"))
  (testing ":only must name models of this schema"
    (let ((broken (make-schema :webhooks (list (make-webhook "h" "https://h" :only '(ghost)))
                               :models (list (make-model "m" :list nil)))))
      (ok (= (length (schema-errors broken)) 1))
      (ok (signals (check-schema broken) 'schema-error)))
    (ok (null (schema-errors (make-schema :webhooks (list (make-webhook "h" "https://h" :only '(m)))
                                          :models (list (make-model "m" :list nil)))))))
  (testing ":fields must name fields a webhook of this schema can send"
    (flet ((errors (&rest fields)
             (schema-errors
              (make-schema :webhooks (list (make-webhook "h" "https://h" :fields fields))
                           :models (list (make-model "contact" :inquiry
                                                     (list (make-field :email :text) (make-field :note :text :internal t))
                                                     :statuses '("New")))))))
      (ok (null (errors '(contact email))))
      (ok (equal (errors '(ghost title)) '("webhook \"h\": fields names unknown model \"ghost\"")))
      (ok (equal (errors '(contact email phone)) '("webhook \"h\": fields names unknown field contact.phone"))
          "as one that was renamed or removed is")
      (ok (equal (errors '(contact note))
                 '("webhook \"h\": fields names contact.note, an internal field, which is never sent"))))))

(defun inquiry (&rest args &key (statuses '("New" "Closed")) (fields (list (make-field :email :text))) &allow-other-keys)
  (apply #'make-model "contact" :inquiry fields :statuses statuses
         (loop :for (key value) :on args :by #'cddr
               :unless (member key '(:statuses :fields)) :append (list key value))))

(deftest an-inquiry-model
  (testing "it lists the statuses its inquiries move through"
    (ok (equal (model-statuses (inquiry :statuses '("New" ("Done" :archived t) ("Spam" :was "Junk"))))
               '((:name "New") (:name "Done" :archived t) (:name "Spam" :was "Junk"))))
    (ok (signals (inquiry :statuses '()) 'schema-error) "at least one, where an inquiry starts")
    (ok (signals (inquiry :statuses '(("Done" :archived t) "New")) 'schema-error)
        "and the first cannot be archived, or a new inquiry would be hidden")
    (ok (signals (inquiry :statuses '("New" "New")) 'schema-error) "no status twice")
    (dolist (bad '(("") (5) (:new) (("Done" :archived "yes")) (("Done" :hidden t)) (("Done" :archived))
                   (("Done" :was "Done")) (("Done" :was ""))))
      (ok (signals (inquiry :statuses bad) 'schema-error) (format nil "~s" bad)))
    (ok (signals (inquiry :statuses '("New" ("Done" :was "Old") ("Closed" :was "Old"))) 'schema-error)
        "two statuses cannot come from the same one")
    (ok (signals (inquiry :statuses '("New" ("Done" :was "New"))) 'schema-error)
        "a status cannot be renamed from one the model still declares")
    (ok (signals (make-model "blog" :list nil :statuses '("New")) 'schema-error) "only an inquiry model has statuses")
    (ok (signals (make-model "blog" :list nil :statuses '()) 'schema-error) "not even none")
    (ok (equal (model-statuses (model-forget-renames (inquiry :statuses '("New" ("Done" :was "Old" :archived t)))))
               '((:name "New") (:name "Done" :archived t)))
        "the server stores the statuses, not their renames"))
  (testing "its fields are what a form sends"
    (dolist (type '(:richtext :media :slug))
      (ok (signals (inquiry :fields (list (make-field :x type))) 'schema-error) (format nil "no ~(~a~)" type)))
    (ok (signals (inquiry :fields (list (make-field :x :reference :model "blog"))) 'schema-error) "no reference")
    (ok (signals (inquiry :fields (list (make-field :x :custom :custom-field "seo"))) 'schema-error) "no custom field")
    (ok (inquiry :fields (list (make-field :a :text :required t :max-length 50 :pattern "@") (make-field :b :textarea)
                               (make-field :c :number) (make-field :d :boolean) (make-field :e :date)
                               (make-field :f :datetime) (make-field :g :select :options '("x"))))
        "and the types a form has")
    (ok (signals (inquiry :fields (list (make-field :email :text :unique t))) 'schema-error)
        "the same person may write again, so no field is unique")
    (ok (signals (inquiry :fields (list (make-field :reply :boolean :default t))) 'schema-error)
        "an inquiry is what was sent, so no field has a default to fill in")
    (ok (inquiry :fields (list (make-field :email :text) (make-field :assignee :select :options '("Sato") :internal t)))
        "a field may be internal, the owner's to fill in")
    (ok (signals (inquiry :fields (list (make-field :note :textarea :internal t :required t))) 'schema-error)
        "and such a field arrives empty, so it cannot be required")
    (ok (signals (inquiry :fields (list (make-field :note :textarea :internal "yes"))) 'schema-error) "internal is true or false")
    (ok (signals (make-model "blog" :list (list (make-field :note :text :internal t))) 'schema-error)
        "only an inquiry model has internal fields")
    (ok (signals (make-custom-field "seo" (list (make-field :note :text :internal t))) 'schema-error)
        "not even inside a custom field")
    (ok (signals (inquiry :fields (list (make-field :status :text))) 'schema-error)
        "an inquiry's status is its own, not a field's"))
  (testing "it is not published"
    (ok (signals (inquiry :public-url "https://x") 'schema-error) "so it has no public URL")
    (ok (signals (inquiry :preview-url "https://x") 'schema-error) "nor a preview")
    (ok (signals (inquiry :history t) 'schema-error) "and no history, since it is not edited")
    (ok (inquiry :label :email) "but a label names its inquiries")
    (ok (= (length (schema-errors (make-schema :models (list (inquiry)
                                                             (make-model "blog" :list (list (make-field :from :reference :model "contact")))))))
           1)
        "and nothing references it")))

(deftest labels
  (testing "a model names the field that labels its contents"
    (let ((model (make-model "blog" :list (list (make-field :event-title :text)) :label 'event-title)))
      (ok (string= (model-label model) "eventTitle") "a symbol names the field as the field is named")
      (ok (null (model-label (make-model "tag" :list nil))) "and nothing is assumed without one")))
  (ok (signals (make-model "blog" :list nil :label 3) 'schema-error))
  (flet ((errors (fields label)
           (schema-errors (make-schema :models (list (make-model "m" :list fields :label label))))))
    (ok (null (errors (list (make-field :title :text)) :title)))
    (ok (null (errors (list (make-field :slug :slug) (make-field :title :text)) :slug)))
    (ok (= (length (errors (list (make-field :title :text)) :headline)) 1)
        "a field that is not there, removed or renamed without the label following")
    (ok (= (length (errors (list (make-field :body :richtext)) :body)) 1)
        "a field whose value is not a line of text")
    (ok (= (length (errors (list (make-field :tags :select :options '("a")) ) :tags)) 1))))

(deftest a-history-is-asked-for
  (ok (model-history-p (make-model "blog" :list nil :history t)) "a model keeps a history when it says so")
  (ng (model-history-p (make-model "blog" :list nil)) "and none without")
  (ok (eq (getf (model-options (make-model "blog" :list nil :history nil)) :history '%none) '%none)
      "a model without one has no option for it, so it is the same model as one that leaves it out")
  (ok (signals (make-model "blog" :list nil :history "yes") 'schema-error) "it is true or false")
  (ok (model-history-p (model-forget-renames (make-model "post" :list nil :history t :was "blog")))
      "and it stays when a rename is forgotten"))

(deftest help
  (testing "every type takes a help text for the editor"
    (dolist (field (list (make-field :title :text :help "Shown on the page")
                         (make-field :cover :media :help "1200x630")
                         (make-field :tags :reference :model "tag" :help "Up to five")))
      (ok (stringp (field-option field :help)))))
  (testing "a help text is a line of text"
    (ok (signals (make-field :title :text :help 3) 'schema-error))
    (ok (signals (make-field :title :text :help "") 'schema-error) "an empty one says nothing")))

(defun seo ()
  (make-custom-field "seo" (list (make-field :title :text :max-length 60)
                                 (make-field :image :media)
                                 (make-field :kind :select :options '("article" "page")))))

(defun with-seo (&rest field-options)
  (make-schema :custom-fields (list (seo))
               :models (list (make-model "blog" :list
                                         (list (make-field :title :text)
                                               (apply #'make-field :meta :custom :custom-field "seo" field-options))))))

(deftest custom-fields
  (testing "a custom field is a named set of built-in fields"
    (let ((seo (seo)))
      (ok (equal (mapcar #'field-name (custom-field-fields seo)) '("title" "image" "kind")))))
  (testing "its name is a field name, and its fields are unique"
    (ok (string= (custom-field-name (make-custom-field :link-card (list (make-field :url :text)))) "linkCard"))
    (ok (signals (make-custom-field "Seo" (list (make-field :title :text))) 'schema-error))
    (ok (signals (make-custom-field "seo" nil) 'schema-error) "it has fields")
    (ok (signals (make-custom-field "seo" (list (make-field :title :text) (make-field :title :textarea))) 'schema-error)))
  (testing "what cannot be inside one"
    (ok (signals (make-custom-field "seo" (list (make-field :slug :slug))) 'schema-error) "a slug")
    (ok (signals (make-custom-field "seo" (list (make-field :title :text :unique t))) 'schema-error) "a unique field")
    (ok (signals (make-custom-field "seo" (list (make-field :inner :custom :custom-field "other"))) 'schema-error)
        "another custom field")
    (ok (signals (make-custom-field "seo" (list (make-field :title :text :was :headline))) 'schema-error)
        "a rename, which does not reach inside"))
  (testing "a model uses one by name"
    (ok (signals (make-field :meta :custom) 'schema-error) "and must name it")
    (ok (signals (make-field :meta :custom :custom-field "seo" :unique t) 'schema-error))
    (let ((field (model-field (schema-model (with-seo :required t :help "For search engines") "blog") :meta)))
      (ok (string= (field-option field :custom-field) "seo"))
      (ok (equal (mapcar #'field-name (field-fields field)) '("title" "image" "kind"))
          "and the schema gives the field the custom field's fields")))
  (testing "the schema checks the names"
    (ok (null (schema-errors (with-seo))))
    (ok (= (length (schema-errors (make-schema :models (list (make-model "blog" :list
                                                                         (list (make-field :meta :custom :custom-field "seo"))))))) 1)
        "a custom field that is not declared")
    (ok (signals (make-schema :custom-fields (list (seo) (seo))) 'schema-error) "two with one name")
    (ok (= (length (schema-errors (make-schema :custom-fields (list (make-custom-field "byline" (list (make-field :by :reference :model "ghost"))))))) 1)
        "a reference inside to a model the schema does not have")
    (ok (= (length (schema-errors (make-schema :custom-fields (list (seo))
                                               :models (list (make-model "blog" :list (list (make-field :meta :custom :custom-field "seo"))
                                                                         :label :meta)))))
           1)
        "a custom field labels nothing")
    (ok (signals (check-deployable (make-schema :custom-fields (list (make-custom-field "seo" (list (make-field :kind :select :options '("a,b"))))))) 'schema-error)
        "a comma in an option inside is caught at deploy")))

(defun blocks-schema (&rest repeater-options)
  (make-schema :custom-fields (list (make-custom-field "heading" (list (make-field :text :text)))
                                    (make-custom-field "body" (list (make-field :text :richtext))))
               :models (list (make-model "page" :list
                                         (list (apply #'make-field :blocks :repeater :custom-fields '(heading body)
                                                      repeater-options))))))

(deftest repeaters
  (testing "a repeater names the custom fields its rows can be"
    (let ((field (model-field (schema-model (blocks-schema :required t :help "The page") "page") :blocks)))
      (ok (equal (field-option field :custom-fields) '("heading" "body")) "taken as names, as a field's")
      (ok (equal (mapcar #'custom-field-name (field-row-kinds field)) '("heading" "body"))
          "and the schema gives it those custom fields")))
  (testing "a row's custom field is found by its name"
    (let ((field (model-field (schema-model (blocks-schema) "page") :blocks)))
      (ok (string= (custom-field-name (field-row-kind field "body")) "body"))
      (ok (null (field-row-kind field "ghost")) "and none by a name the repeater does not list")
      (ok (null (field-row-kind field nil)) "or by no name")))
  (testing "the list"
    (ok (signals (make-field :blocks :repeater) 'schema-error) "is given")
    (ok (signals (make-field :blocks :repeater :custom-fields '()) 'schema-error) "is not empty")
    (ok (signals (make-field :blocks :repeater :custom-fields '("a" "a")) 'schema-error) "names each once")
    (ok (signals (make-field :blocks :repeater :custom-fields '("a") :unique t) 'schema-error)))
  (testing "a repeater sits in a model, not in a custom field"
    (ok (signals (make-custom-field "outer" (list (make-field :rows :repeater :custom-fields '("a")))) 'schema-error)))
  (testing "a row names its custom field with fieldId, so no field inside one takes that name"
    (ok (signals (make-custom-field "card" (list (make-field :field-id :text))) 'schema-error)))
  (testing "the schema checks the names"
    (ok (null (schema-errors (blocks-schema))))
    (ok (= (length (schema-errors (make-schema :custom-fields (list (make-custom-field "heading" (list (make-field :text :text))))
                                               :models (list (make-model "page" :list
                                                                         (list (make-field :blocks :repeater :custom-fields '(heading ghost))))))))
           1)
        "a custom field that is not declared")))

(defun walked-schema ()
  (make-schema :custom-fields (list (seo)
                                    (make-custom-field "heading" (list (make-field :text :text)))
                                    (make-custom-field "body" (list (make-field :text :richtext))))
               :models (list (make-model "page" :list
                                         (list (make-field :title :text)
                                               (make-field :meta :custom :custom-field "seo")
                                               (make-field :blocks :repeater :custom-fields '(heading body)))))))

(defun upcase-texts (field value found object outer)
  (declare (ignore found outer))
  (when (stringp value)
    (setf (field-value object field) (string-upcase value)))
  object)

(deftest walking-a-content-s-data
  (let ((fields (model-fields (schema-model (walked-schema) "page"))))
    (testing "every field gets the call, with its value, whether it is there, the object it sits in and the field around it"
      (let ((seen '()))
        (map-data-fields fields
                         (list :meta (list :title "t" :kind nil)
                               :blocks (vector (list :field-id "heading" :text "h")
                                               (list :field-id "body" :text "b")))
                         (lambda (field value found object outer)
                           (push (list (and outer (field-name outer)) (field-name field) value found
                                       (eq value (field-value object field)))
                                 seen)
                           object))
        (ok (equal (reverse seen)
                   '((nil "title" nil nil t)
                     ("meta" "title" "t" t t) ("meta" "image" nil nil t) ("meta" "kind" nil t t)
                     ("blocks" "text" "h" t t) ("blocks" "text" "b" t t)))
            "a field with no value too, and none for a custom or a repeater itself")))
    (testing "what the call returns lands in a copy"
      (let* ((data (list :title "a"
                         :meta (list :title "b")
                         :blocks (vector (list :field-id "heading" :text "c"))))
             (out (map-data-fields fields data #'upcase-texts)))
        (ok (string= (access out :title) "A"))
        (ok (string= (accesses out :meta :title) "B") "inside a custom value")
        (ok (string= (accesses out :blocks 0 :text) "C") "inside a repeater row")
        (ok (string= (access data :title) "a") "and the data given is left as it was")
        (ok (string= (accesses data :meta :title) "b"))
        (ok (string= (accesses data :blocks 0 :text) "c"))))
    (testing "an empty custom value is walked, and an absent one is not made"
      (ok (equal (map-data-fields fields (list :meta nil)
                                  (lambda (field value found object outer)
                                    (declare (ignore value found))
                                    (if (and outer (string= (field-name field) "kind"))
                                        (list* (field-key field) "page" object)
                                        object)))
                 '(:meta (:kind "page"))))
      (ok (null (map-data-fields fields nil #'upcase-texts))))
    (testing "what is not shaped as its field says is passed over"
      (let* ((stray (list :field-id "ghost" :text "x"))
             (out (map-data-fields fields
                                   (list :meta "flat" :blocks (vector stray "loose"))
                                   #'upcase-texts)))
        (ok (string= (access out :meta) "flat") "a custom value that is not an object")
        (ok (eq (accesses out :blocks 0) stray) "a row whose fieldId names no custom field of the repeater")
        (ok (string= (accesses out :blocks 1) "loose") "a row that is not an object")))
    (testing "a repeater that is not an array is passed over"
      (ok (string= (access (map-data-fields fields (list :blocks "flat") #'upcase-texts) :blocks) "flat")))))

(deftest a-field-s-value-is-found-by-its-keyword-alone
  (let ((field (make-field :blog-post :text)))
    (ok (equal (multiple-value-list (field-value (list :blog-post "a") field)) '("a" t)))
    (ok (equal (multiple-value-list (field-value (list :blog-post nil) field)) '(nil t)) "a value of nil is there")
    (ok (null (nth-value 1 (field-value nil field))) "and no key is no value")
    (ok (null (nth-value 1 (field-value (list "blog-post" "a" "BLOG-POST" "b") field)))
        "a string key spelled as the keyword is not the field")
    (let ((data (list "blog-post" "a")))
      (setf (field-value data field) "b")
      (ok (equal data '(:blog-post "b" "blog-post" "a")) "nor is it set in its place"))
    (let ((data (list :blog-post "a" :other 1)))
      (setf (field-value data field) "b")
      (ok (equal data '(:blog-post "b" :other 1)) "a key that is there is set where it is"))
    (ok (equal (without-field (list "blog-post" "a" :blog-post "b") field) '("blog-post" "a"))
        "and only the field's own key is taken away"))
  (testing "a row's custom field is found by its fieldId"
    (let ((field (model-field (schema-model (blocks-schema) "page") :blocks)))
      (ok (string= (custom-field-name (row-kind field (list :field-id "body"))) "body"))
      (ok (string= (nth-value 1 (row-kind field (list :field-id "body"))) "body") "and the name the row gives too")
      (ok (equal (multiple-value-list (row-kind field (list :field-id "ghost"))) '(nil "ghost"))
          "which a row naming no custom field of the repeater still gives")
      (ok (equal (multiple-value-list (row-kind field "body")) '(nil nil)) "and what is not a row gives none")
      (ok (null (row-kind field (list "field-id" "body"))) "by its keyword alone")
      (ok (null (row-kind field nil)) "and an empty row has none")))
  (testing "a row is its fieldId and its fields"
    (ok (string= (row-field-id (list :text "t" :field-id "body")) "body"))
    (ok (null (row-field-id (list "field-id" "body"))) "found by its keyword alone")
    (ok (equal (row-fields (list :text "t" :field-id "body" :note "n")) '(:text "t" :note "n"))
        "and its fields are what is left without it"))
  (testing "a key is named as its field is"
    (ok (string= (key-name :event-at) "eventAt"))
    (ok (string= (key-name "event-at") "event-at") "and a key that stayed a string, as it came")))

(deftest a-field-has-its-name-as-a-keyword
  (ok (eq (field-key (make-field :event-at :text)) :event-at))
  (ok (eq (field-key (make-field "pageURL" :text)) :page-u-r-l) "as a name with capitals in a row comes back"))

(deftest a-field-declared-as-a-symbol-comes-back-as-that-symbol
  (ok (eq (field-key (make-field 'image-alt-text :text)) :image-alt-text))
  (ok (signals (make-field :a--b :text) 'schema-error))
  (ok (signals (make-field :ab :text :was 'item-2) 'schema-error) "nor as the name it was")
  (ok (signals (make-field :blocks :repeater :custom-fields '(item-2)) 'schema-error) "or a custom field it lists")
  (ok (signals (make-custom-field 'item-2 (list (make-field :ab :text))) 'schema-error) "nor is a custom field")
  (ok (signals (make-model "post" :list (list (make-field :ab :text)) :label 'item-2) 'schema-error) "nor a label")
  (ok (signals (make-field :hero :custom :custom-field 'item-2) 'schema-error) "nor the custom field a field uses")
  (ok (signals (model-field (make-model "post" :list (list (make-field :ab :text))) 'item-2) 'schema-error)
      "nor a field looked up by name")
  (ok (equal (let ((*package* (find-package :koya-spec/core/schema)))
               (handler-case (make-field 'item-2 :number) (schema-error (c) (princ-to-string c))))
             "Invalid schema: item-2 does not come back as itself: it becomes \"item2\", which comes back as :item2")
      "and the error says the name it would become")
  (ok (field-key (make-field "item2" :number)) "the name itself, given as a string, is fine"))
