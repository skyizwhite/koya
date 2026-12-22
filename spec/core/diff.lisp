(defpackage #:koya-spec/core/diff
  (:use #:cl #:rove)
  (:import-from #:koya-core/schema
                #:make-field #:make-model #:make-schema #:make-webhook #:make-custom-field)
  (:import-from #:koya-core/diff
                #:diff-schemas
                #:destructive-changes-p #:dropped-custom-fields #:dropped-history-p
                #:tightened-change-p
                #:format-change
                #:change-path
                #:destructive-change-p
                #:content-changes))
(in-package #:koya-spec/core/diff)

(defun schema-a ()
  (make-schema :models (list (make-model "blog" :list
                                         (list (make-field :title :text :required t)
                                               (make-field :body :richtext)))
                             (make-model "about" :object (list (make-field :body :richtext))))))

(defun schema-b ()
  (make-schema :webhooks (list (make-webhook "x" "https://x"))
               :models (list (make-model "blog" :list
                                         (list (make-field :title :text :required t :max-length 50)
                                               (make-field :body :textarea)
                                               (make-field :event-at :datetime)))
                             (make-model "tag" :list (list (make-field :name :text))))))

(defun ops (changes) (mapcar (lambda (c) (getf c :op)) changes))

(deftest no-changes
  (ok (null (diff-schemas (schema-a) (schema-a)))))

(deftest model-options
  (let* ((with-url (make-schema :models (list (make-model "blog" :list (list (make-field :title :text :required t)
                                                                             (make-field :body :richtext))
                                                          :public-url "https://x/blog/{CONTENT_ID}")
                                              (make-model "about" :object (list (make-field :body :richtext))))))
         (changes (diff-schemas (schema-a) with-url)))
    (ok (equal (ops changes) '(:change-model-options)))
    (ng (destructive-changes-p changes))
    (ok (search "options changed" (format-change (first changes))))))

(deftest dropping-a-history-is-destructive
  (flet ((blog (&rest options)
           (make-schema :models (list (apply #'make-model "blog" :list (list (make-field :title :text)) options)))))
    (let ((changes (diff-schemas (blog :history t) (blog))))
      (ok (equal (ops changes) '(:change-model-options)))
      (ok (destructive-changes-p changes) "the model's history is deleted")
      (ok (dropped-history-p (first changes)))
      (ok (search "its history is deleted" (format-change (first changes)))))
    (let ((changes (diff-schemas (blog) (blog :history t))))
      (ok (equal (ops changes) '(:change-model-options)))
      (ng (destructive-changes-p changes) "asking for one loses nothing")
      (ng (dropped-history-p (first changes)))
      (ok (search "history none -> true" (format-change (first changes)))))
    (let ((changes (diff-schemas (blog :history t) (blog :history t :label :title))))
      (ng (destructive-changes-p changes) "another option changed beside a kept history"))
    (let ((changes (diff-schemas (blog :history t)
                                 (make-schema :models (list (make-model "post" :list (list (make-field :title :text))
                                                                        :was "blog"))))))
      (ok (equal (ops changes) '(:rename-model :change-model-options)))
      (ok (destructive-changes-p changes) "a renamed model drops its history too"))))

(deftest a-reference-pointed-at-another-model-is-retyped
  (flet ((blog (target &rest options)
           (make-schema :models (list (make-model "tag" :list (list (make-field :name :text)))
                                      (make-model "cat" :list (list (make-field :name :text)))
                                      (make-model "blog" :list
                                                  (list (apply #'make-field :tag :reference :model target options)))))))
    (let ((changes (diff-schemas (blog "tag") (blog "cat"))))
      (ok (equal (ops changes) '(:change-field-type))
          "the stored ids name contents of the old model, so they are values of another type")
      (ok (destructive-changes-p changes))
      (ok (search "reference to tag -> reference to cat" (format-change (first changes)))))
    (let ((changes (diff-schemas (blog "tag") (blog "cat" :many t :required t))))
      (ok (equal (ops changes) '(:change-field-type)) "options changed with it go with the values"))
    (ng (diff-schemas (blog "tag") (blog "tag")) "the same model is no change")
    (let* ((renamed (make-schema :models (list (make-model "label" :list (list (make-field :name :text)) :was 'tag)
                                               (make-model "cat" :list (list (make-field :name :text)))
                                               (make-model "blog" :list
                                                           (list (make-field :tag :reference :model "label"))))))
           (changes (diff-schemas (blog "tag") renamed)))
      (ng (find :change-field-type (ops changes))
          "following the model it points at through a rename keeps the ids, which the rename carries")
      (ng (destructive-changes-p changes)))))

(deftest field-options
  (flet ((blog (&rest title-options)
           (make-schema :models (list (make-model "blog" :list
                                                  (list (apply #'make-field :title :text title-options))))))
         (only (changes) (progn (ok (= (length changes) 1)) (first changes))))
    (testing "case-only changes are seen"
      (let ((change (only (diff-schemas (blog :pattern "^[A-Z]") (blog :pattern "^[a-z]")))))
        (ok (eq (getf change :op) :change-field-options))
        (ok (tightened-change-p change) "a different pattern can reject existing content")))
    (testing "loosening is not tightening"
      (ng (tightened-change-p (only (diff-schemas (blog :max-length 50) (blog :max-length 100)))))
      (ng (tightened-change-p (only (diff-schemas (blog :required t) (blog))))))
    (testing "tightening is seen, and is not destructive: the server checks what is stored instead of asking for force"
      (ok (tightened-change-p (only (diff-schemas (blog) (blog :required t)))))
      (ok (tightened-change-p (only (diff-schemas (blog :max-length 100) (blog :max-length 50)))))
      (ok (tightened-change-p (only (diff-schemas (blog) (blog :unique t)))))
      (flet ((num (&rest options)
               (make-schema :models (list (make-model "blog" :list (list (apply #'make-field :count :number options)))))))
        (ok (tightened-change-p (only (diff-schemas (num) (num :integer t)))) "asking for an integer")
        (ok (tightened-change-p (only (diff-schemas (num :min 1) (num :min 2)))) "raising a min")
        (ok (tightened-change-p (only (diff-schemas (num) (num :min 0)))) "or setting one")
        (ok (tightened-change-p (only (diff-schemas (num :max 10) (num :max 9)))) "lowering a max")
        (ok (tightened-change-p (only (diff-schemas (num) (num :max 10)))) "or setting one")
        (ng (tightened-change-p (only (diff-schemas (num :min 2 :max 9) (num :min 1 :max 10))))
            "while widening a range is not"))
      (ng (destructive-changes-p (diff-schemas (blog) (blog :required t))))
      (ok (search "options tightened" (format-change (only (diff-schemas (blog) (blog :required t)))))))
    (testing "changing single/many and dropping select options is tightening"
      (flet ((sel (&rest options)
               (make-schema :models (list (make-model "blog" :list
                                                      (list (apply #'make-field :cat :select options)))))))
        (ok (tightened-change-p (only (diff-schemas (sel :options '("a" "b") :many t) (sel :options '("a" "b"))))))
        (ok (tightened-change-p (only (diff-schemas (sel :options '("a" "b")) (sel :options '("a"))))))
        (ng (tightened-change-p (only (diff-schemas (sel :options '("a")) (sel :options '("a" "b"))))))))
    (testing "contents that do not fit are counted in the description"
      (let ((change (append (only (diff-schemas (blog) (blog :required t)))
                            (list :misfits (list (list :id "a" :field "title" :version "draft" :message "is required")
                                                 (list :id "a" :field "title" :version "published" :message "is required")
                                                 (list :id "b" :field "title" :version "draft" :message "is required"))))))
        (ok (search "2 contents do not fit" (format-change change)))))
    (testing "and inquiries, which have no versions, as inquiries"
      (let ((change (append (only (diff-schemas (blog) (blog :required t)))
                            (list :misfits (list (list :id "a" :field "title" :message "is required"))))))
        (ok (search "1 inquiry does not fit" (format-change change)))))))

(deftest renames
  (flet ((posts (&rest fields)
           (make-schema :models (list (make-model "post" :list fields))))
         (articles (&rest fields)
           (make-schema :models (list (make-model "article" :list fields :was 'post)))))
    (testing "a field named by :was is renamed, not removed and added"
      (let ((changes (diff-schemas (posts (make-field :lede :text))
                                   (posts (make-field :subtitle :text :was :lede)))))
        (ok (equal (ops changes) '(:rename-field)))
        (ng (destructive-changes-p changes) "nothing is lost, so no force is needed")
        (ok (string= (getf (first changes) :from) "lede"))
        (ok (string= (getf (first changes) :field) "subtitle"))
        (ok (search "post.subtitle renamed from lede" (format-change (first changes))))
        (ok (string= (change-path (first changes)) "post.subtitle"))))
    (testing "without :was the same edit throws the content away"
      (ok (equal (ops (diff-schemas (posts (make-field :lede :text))
                                    (posts (make-field :subtitle :text))))
                 '(:remove-field :add-field))))
    (testing "a renamed field is still compared"
      (let ((changes (diff-schemas (posts (make-field :lede :text))
                                   (posts (make-field :subtitle :text :required t :was :lede)))))
        (ok (equal (ops changes) '(:rename-field :change-field-options)))
        (ok (tightened-change-p (second changes)) "the rename is free, the new constraint is checked")))
    (testing "a leftover :was is not a change"
      (ok (null (diff-schemas (posts (make-field :subtitle :text))
                              (posts (make-field :subtitle :text :was :lede))))
          "the annotation stays in the source after the deploy that consumed it"))
    (testing "an ambiguous :was renames nothing"
      (ok (equal (ops (diff-schemas (posts (make-field :lede :text) (make-field :subtitle :text))
                                    (posts (make-field :subtitle :text :was :lede))))
                 '(:remove-field))
          "the new name is already taken in the deployed schema, so this drops a field"))
    (testing "a model is renamed the same way"
      (let ((changes (diff-schemas (posts (make-field :title :text))
                                   (articles (make-field :title :text)))))
        (ok (equal (ops changes) '(:rename-model)))
        (ng (destructive-changes-p changes))
        (ok (search "article renamed from post" (format-change (first changes)))))
      (let ((changes (diff-schemas (posts (make-field :lede :text))
                                   (articles (make-field :subtitle :text :was :lede)))))
        (ok (equal (ops changes) '(:rename-model :rename-field))
            "the model moves first, so the field rename names it by its new name")
        (ok (string= (getf (second changes) :model) "article"))))))

(deftest webhooks
  (flet ((with-hooks (&rest hooks)
           (make-schema :webhooks hooks :models (list (make-model "blog" :list (list (make-field :title :text)))))))
    (let ((changes (diff-schemas (with-hooks) (with-hooks (make-webhook "preview" "https://p")))))
      (ok (equal (ops changes) '(:change-webhooks)))
      (ng (destructive-changes-p changes))
      (ok (search "webhooks changed" (format-change (first changes)))))
    (ok (null (diff-schemas (with-hooks (make-webhook "a" "https://a"))
                            (with-hooks (make-webhook "a" "https://a"))))
        "same hook: no change")
    (ok (equal (ops (diff-schemas (with-hooks (make-webhook "a" "https://a"))
                                  (with-hooks (make-webhook "a" "https://a" :only '(blog)))))
               '(:change-webhooks))
        "narrowing an existing hook with :only is a change")))

(deftest from-nothing
  (let ((changes (diff-schemas nil (schema-a))))
    (ok (equal (ops changes) '(:add-model :add-field :add-field :add-model :add-field))
        "an empty space is the same as no space at all")
    (ng (destructive-changes-p changes))))

(deftest full-diff
  (let ((changes (diff-schemas (schema-a) (schema-b))))
    (ok (equal (ops changes)
               '(:change-webhooks
                 :remove-model
                 :change-field-options :change-field-type :add-field
                 :add-model :add-field)))
    (ok (destructive-changes-p changes))
    (let ((type-change (find :change-field-type changes :key (lambda (c) (getf c :op)))))
      (ok (string= (getf type-change :field) "body"))
      (ok (eq (getf type-change :from) :richtext))
      (ok (eq (getf type-change :to) :textarea))
      (ok (search "richtext -> textarea" (format-change type-change)))
      (ok (destructive-change-p type-change))
      (ok (string= (change-path type-change) "blog.body")))
    (ok (search "- about" (format-change (second changes))))
    (ok (string= (string-trim " " (format-change (first changes))) "~ webhooks changed")
        "the space's own webhooks are named by the path, not by a space")))

(deftest a-change-of-kind-says-the-contents-go
  (flet ((about (kind) (make-schema :models (list (make-model "about" kind (list (make-field :body :richtext)))))))
    (let ((changes (diff-schemas (about :list) (about :object))))
      (ok (equal (ops changes) '(:change-kind)))
      (ok (destructive-changes-p changes))
      (ok (search "list -> object, its contents are deleted" (format-change (first changes)))))
    (ok (search "object -> list, its contents are deleted"
                (format-change (first (diff-schemas (about :object) (about :list)))))
        "either way")))

(deftest statuses
  (flet ((contact (&rest statuses)
           (make-schema :models (list (make-model "contact" :inquiry (list (make-field :email :text)) :statuses statuses)))))
    (let ((changes (diff-schemas (contact "New" "Done") (contact "New" "Replied" '("Done" :archived t)))))
      (ok (equal (ops changes) '(:change-statuses)) "a status added or archived changes the statuses")
      (ng (destructive-changes-p changes) "and deletes nothing")
      (ok (string= (change-path (first changes)) "contact.statuses"))
      (ok (search "\"New\", \"Done\" -> \"New\", \"Replied\", \"Done\" (archived)" (format-change (first changes)))))
    (let ((changes (diff-schemas (contact "New" "Done") (contact "New" '("Closed" :was "Done")))))
      (ok (equal (ops changes) '(:rename-status :change-statuses)))
      (ok (equal (getf (first changes) :from) "Done") "a rename says where the inquiries are")
      (ok (search "\"Closed\" renamed from \"Done\"" (format-change (first changes))))
      (ng (destructive-changes-p changes)))
    (ok (null (diff-schemas (contact "New" "Done") (contact "New" "Done"))))
    (ok (equal (ops (diff-schemas (make-schema :models (list (make-model "contact" :list (list (make-field :email :text)))))
                                  (contact "New")))
               '(:change-kind))
        "a model made anew has its contents deleted, and no statuses to change")))

(deftest internal-fields
  (flet ((contact (&rest note-options)
           (make-schema :models (list (make-model "contact" :inquiry
                                                  (list (apply #'make-field :note :textarea note-options))
                                                  :statuses '("New"))))))
    (let ((changes (diff-schemas (contact) (contact :internal t))))
      (ok (equal (ops changes) '(:remove-field :add-field))
          "a field turned internal is another field under the same name")
      (ok (destructive-changes-p changes) "whose values go"))
    (ok (equal (ops (diff-schemas (contact :internal t) (contact))) '(:remove-field :add-field)) "either way")))

(deftest field-help
  (flet ((blog (&rest cover-options)
           (make-schema :models (list (make-model "blog" :list
                                                  (list (apply #'make-field :cover :media cover-options)))))))
    (let ((changes (diff-schemas (blog) (blog :help "1200x630"))))
      (ok (equal (ops changes) '(:change-field-options)) "a help text is an option of its field")
      (ng (destructive-changes-p changes))
      (ng (tightened-change-p (first changes)) "and no content stops fitting for it"))))

(defun with-custom (seo-fields &key (used t) (name "seo"))
  (make-schema :custom-fields (list (make-custom-field name seo-fields))
               :models (list (make-model "blog" :list
                                         (append (list (make-field :title :text))
                                                 (and used (list (make-field :meta :custom :custom-field name)))))
                             (make-model "page" :list
                                         (and used (list (make-field :meta :custom :custom-field name)))))))

(defun seo-fields (&rest more)
  (append (list (make-field :title :text)) more))

(deftest custom-fields
  (testing "a definition changes on its own, so a deploy keeps it even where nothing uses it"
    (let ((changes (diff-schemas (with-custom (seo-fields) :used nil)
                                 (with-custom (seo-fields (make-field :image :media)) :used nil))))
      (ok (equal (ops changes) '(:change-custom-fields)))
      (ng (destructive-changes-p changes))
      (ok (search "customFields changed" (format-change (first changes))))))
  (testing "a field added inside is added in every model that uses it"
    (let ((changes (remove :change-custom-fields
                           (diff-schemas (with-custom (seo-fields)) (with-custom (seo-fields (make-field :image :media))))
                           :key (lambda (c) (getf c :op)))))
      (ok (equal (mapcar (lambda (c) (list (getf c :op) (getf c :model) (getf c :field))) changes)
                 '((:add-field "blog" "meta.image") (:add-field "page" "meta.image"))))
      (ng (destructive-changes-p changes))
      (ok (search "blog.meta.image (media)" (format-change (first changes))))))
  (testing "removing or retyping one inside is destructive, there"
    (let ((removed (diff-schemas (with-custom (seo-fields (make-field :image :media))) (with-custom (seo-fields)))))
      (ok (member :remove-field (ops removed)))
      (ok (destructive-changes-p removed)))
    (let ((retyped (diff-schemas (with-custom (seo-fields)) (with-custom (list (make-field :title :textarea))))))
      (ok (equal (remove :change-custom-fields (ops retyped)) '(:change-field-type :change-field-type)))
      (ok (destructive-changes-p retyped))))
  (testing "tightening one inside is tightening"
    (let ((change (find :change-field-options
                        (diff-schemas (with-custom (seo-fields)) (with-custom (list (make-field :title :text :required t))))
                        :key (lambda (c) (getf c :op)))))
      (ok (string= (getf change :field) "meta.title"))
      (ok (tightened-change-p change))))
  (testing "a field pointed at another custom field holds values of another type"
    (let* ((two (lambda (target)
                  (make-schema :custom-fields (list (make-custom-field "seo" (seo-fields))
                                                    (make-custom-field "card" (seo-fields)))
                               :models (list (make-model "blog" :list
                                                         (list (make-field :meta :custom :custom-field target)))))))
           (changes (diff-schemas (funcall two "seo") (funcall two "card"))))
      (ok (equal (ops changes) '(:change-field-type)))
      (ok (destructive-changes-p changes))))
  (testing "a reference inside follows a renamed model, as one at the top does"
    (let* ((before (make-schema :custom-fields (list (make-custom-field "byline" (list (make-field :by :reference :model "author"))))
                                :models (list (make-model "author" :list (list (make-field :name :text)))
                                              (make-model "post" :list (list (make-field :byline :custom :custom-field "byline"))))))
           (after (make-schema :custom-fields (list (make-custom-field "byline" (list (make-field :by :reference :model "writer"))))
                               :models (list (make-model "writer" :list (list (make-field :name :text)) :was 'author)
                                             (make-model "post" :list (list (make-field :byline :custom :custom-field "byline"))))))
           (changes (diff-schemas before after)))
      (ng (member :change-field-type (ops changes)) "its values are kept")
      (ng (destructive-changes-p changes))))
  (testing "nothing changed is no change"
    (ng (diff-schemas (with-custom (seo-fields)) (with-custom (seo-fields))))))

(defun with-blocks (kinds &rest more-heading-fields)
  (make-schema :custom-fields (list (make-custom-field "heading" (append (list (make-field :text :text)) more-heading-fields))
                                    (make-custom-field "body" (list (make-field :text :richtext))))
               :models (list (make-model "page" :list (list (make-field :blocks :repeater :custom-fields kinds))))))

(deftest repeaters
  (testing "a custom field added to the list is no tightening"
    (let ((change (find :change-field-options (diff-schemas (with-blocks '("heading")) (with-blocks '("heading" "body")))
                        :key (lambda (c) (getf c :op)))))
      (ok change)
      (ng (tightened-change-p change))
      (ng (destructive-changes-p (list change)))))
  (testing "one taken from it is, since rows of it no longer fit"
    (let ((change (find :change-field-options (diff-schemas (with-blocks '("heading" "body")) (with-blocks '("heading")))
                        :key (lambda (c) (getf c :op)))))
      (ok (tightened-change-p change))
      (ok (equal (dropped-custom-fields change) '("body")) "and names what was taken")
      (ok (destructive-changes-p (list change)) "and is destructive, since its rows leave the history")))
  (testing "a change inside a custom field reaches the repeaters that list it, named by the kind of row"
    (let ((changes (diff-schemas (with-blocks '("heading" "body")) (with-blocks '("heading" "body") (make-field :level :number)))))
      (ok (equal (mapcar (lambda (c) (list (getf c :op) (getf c :field)))
                         (remove :change-custom-fields changes :key (lambda (c) (getf c :op))))
                 '((:add-field "blocks[heading].level"))))
      (ok (search "page.blocks[heading].level (number)" (format-change (second changes))))))
  (testing "nothing changed is no change"
    (ng (diff-schemas (with-blocks '("heading")) (with-blocks '("heading"))))))

(deftest content-changes-are-what-shapes-contents
  (testing "what a space's site and environment set is left out"
    (flet ((site (url hook label history help)
             (make-schema :webhooks (and hook (list (make-webhook "site" hook)))
                          :custom-fields (list (make-custom-field "seo" (list (make-field :title :text :help help))))
                          :models (list (make-model "blog" :list (list (make-field :title :text :required t :help help)
                                                                       (make-field :body :richtext)
                                                                       (make-field :meta :custom :custom-field "seo"))
                                                    :public-url url :preview-url url :label label :history history)))))
      (ok (diff-schemas (site "https://a.test/{CONTENT_ID}" "https://a.test/hook" :title t "A")
                        (site "https://b.test/{CONTENT_ID}" nil nil nil "B"))
          "which a deploy counts as changes")
      (ok (null (content-changes (site "https://a.test/{CONTENT_ID}" "https://a.test/hook" :title t "A")
                                 (site "https://b.test/{CONTENT_ID}" nil nil nil "B")))
          "webhooks, URLs, labels, history and help texts are not")))
  (testing "what a content holds is counted"
    (ok (equal (ops (content-changes (schema-a) (schema-b)))
               (ops (remove :change-webhooks (diff-schemas (schema-a) (schema-b)) :key (lambda (c) (getf c :op)))))
        "models and fields added, removed or retyped, and options changed")
    (ok (equal (ops (content-changes (with-custom (seo-fields)) (with-custom (list (make-field :title :text :required t)))))
               '(:change-field-options :change-field-options))
        "inside custom fields too, where a model uses them")
    (ok (equal (ops (content-changes (with-blocks '("heading")) (with-blocks '("heading" "body"))))
               '(:change-field-options))
        "and the kinds of row a repeater takes")
    (ok (equal (ops (content-changes (schema-a)
                                     (make-schema :models (list (make-model "post" :list
                                                                            (list (make-field :title :text :required t)
                                                                                  (make-field :body :richtext))
                                                                            :was "blog")
                                                                (make-model "about" :object (list (make-field :body :richtext)))))))
               '(:rename-model))
        "and a model under another name")
    (ok (null (content-changes (with-custom (seo-fields) :used nil)
                               (with-custom (seo-fields (make-field :image :media)) :used nil)))
        "but not a custom field no model uses"))
  (testing "what only a new content or the editor's order takes is left out"
    (flet ((blog (options default)
             (make-schema :models (list (make-model "blog" :list
                                                    (list (make-field :category :select :options options)
                                                          (make-field :flag :boolean :default default)))))))
      (ok (diff-schemas (blog '("news" "tech") nil) (blog '("tech" "news") t)) "which a deploy counts")
      (ok (null (content-changes (blog '("news" "tech") nil) (blog '("tech" "news") t)))
          "a boolean's default and the order of a select's options are not")
      (ok (equal (ops (content-changes (blog '("news" "tech") nil) (blog '("news" "tech" "life") nil)))
                 '(:change-field-options))
          "but the options a select takes are"))
    (ok (null (content-changes (with-blocks '("heading" "body")) (with-blocks '("body" "heading"))))
        "nor is the order of the kinds of row a repeater takes")
    (ok (equal (ops (content-changes (with-blocks '("heading" "body")) (with-blocks '("heading"))))
               '(:change-field-options))
        "but the kinds it takes are")))
