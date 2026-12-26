(defpackage #:koya-spec/core/schema-json
  (:use #:cl #:rove)
  (:import-from #:koya-core/schema
                #:make-field #:make-model #:make-schema #:field-name #:field-type #:field-option
                #:field-was #:model-field #:model-was #:schema-model #:schema-webhooks
                #:model-preview-url #:model-public-url #:model-label #:model-history-p #:model-options #:schema-error
                #:custom-field-name #:field-fields #:field-row-kinds #:field-key
                #:schema-error-message #:make-webhook #:check-schema #:model-kind #:model-statuses)
  (:import-from #:koya-core/schema-json
                #:schema->jobject #:jobject->schema #:change->jobject)
  (:import-from #:koya-core/diff
                #:diff-schemas)
  (:import-from #:koya-core/json
                #:to-json #:parse-json #:jget)
  (:import-from #:koya-spec/core/schema
                #:sample-schema #:with-seo #:blocks-schema))
(in-package #:koya-spec/core/schema-json)

(deftest wire-format
  (let* ((schema (sample-schema))
         (obj (schema->jobject schema))
         (json (to-json obj))
         (back (jobject->schema (parse-json json))))
    (ok (= (jget obj "koyaSchema") 1))
    (ok (search "\"maxLength\":100" json))
    (ok (search "\"eventAt\"" json))
    (ok (search "\"kind\":\"object\"" json))
    (ok (equal (schema-webhooks back)
               '((:label "hook" :url "https://example.com/hook")
                 (:label "blog-only" :url "https://example.com/blog-hook" :only ("blog")))))
    (ok (search "\"webhooks\":[{\"label\":\"hook\"" json) "webhooks are objects on the wire")
    (ok (search "\"only\":[\"blog\"]" json))
    (let ((blog (schema-model back :blog)))
      (ok (= (field-option (model-field blog :title) :max-length) 100))
      (ok (field-option (model-field blog :tags) :many))
      (ok (string= (field-option (model-field blog :tags) :model) "tag"))
      (ok (eq (field-type (model-field blog :slug)) :slug)))
    (let ((about (schema-model back :about)))
      (ok (string= (model-preview-url about) "https://x/about?draft-key={DRAFT_KEY}"))
      (ok (string= (model-public-url about) "https://x/about"))
      (ok (search "\"previewUrl\"" json)))
    (ok (null (model-public-url (schema-model back :blog))) "absent when not set")
    (testing "round trip is stable"
      (ok (string= json (to-json (schema->jobject back))))))
  (testing "rejects bad input"
    (ok (signals (jobject->schema (parse-json "{\"koyaSchema\": 2}")) 'schema-error))
    (ok (signals (jobject->schema (parse-json "{\"koyaSchema\": 1, \"models\": [{\"name\": \"m\", \"kind\": \"list\", \"fields\": [{\"name\": \"f\", \"type\": \"nope\"}]}]}")) 'schema-error))
    (ok (signals (jobject->schema (parse-json "[]")) 'schema-error))
    (dolist (json '("{\"koyaSchema\": 1, \"models\": 5}"
                    "{\"koyaSchema\": 1, \"webhooks\": \"https://x\"}"
                    "{\"koyaSchema\": 1, \"models\": [{\"name\": \"m\", \"kind\": \"list\", \"fields\": 5}]}"
                    "{\"koyaSchema\": 1, \"models\": [{\"name\": \"m\", \"kind\": \"LIST\"}]}"
                    "{\"koyaSchema\": 1, \"models\": [{\"name\": \"m\", \"kind\": \"list\", \"fields\": [{\"name\": \"f\", \"type\": \"select\", \"options\": \"abc\"}]}]}"
                    "{\"koyaSchema\": 1, \"models\": [{\"name\": \"m\", \"kind\": \"list\", \"fields\": [{\"name\": \"t\", \"type\": \"text\"}, {\"name\": \"s\", \"type\": \"slug\", \"from\": \"t\"}]}]}"
                    "{\"koyaSchema\": 1, \"models\": [{\"name\": \"m\", \"kind\": \"list\", \"fields\": [{\"name\": \"s\", \"type\": \"slug\", \"unique\": true}]}]}"))
      (ok (signals (jobject->schema (parse-json json) :strict t) 'schema-error) json))
    (ok (signals (jobject->schema (parse-json "{\"koyaSchema\": 1, \"models\": [{\"name\": \"about\", \"kind\": \"object\", \"previewUrl\": \"javascript:alert(1)\"}]}"))
                 'schema-error)
        "a URL template that is not a web address")
    (ok (signals (jobject->schema (parse-json "{\"koyaSchema\": 1, \"webhooks\": [\"https://old\"]}"))
                 'schema-error)
        "a bare URL is not a webhook on the wire either")))

(deftest an-only-of-one-name-is-a-list-of-one
  (ok (equal (schema-webhooks (jobject->schema (parse-json "{\"koyaSchema\": 1, \"webhooks\": [{\"url\": \"https://m\", \"only\": \"m\"}], \"models\": [{\"name\": \"m\", \"kind\": \"list\"}]}") :strict t))
             '((:label "https://m" :url "https://m" :only ("m"))))
      "a webhook's only, given one name outside an array, covers that model alone"))

(deftest a-webhook-s-events-on-the-wire
  (let* ((text "{\"koyaSchema\": 1, \"webhooks\": [{\"url\": \"https://m\", \"on\": [\"publish\", \"submit\"]}, {\"url\": \"https://n\", \"on\": \"draft\"}]}")
         (schema (jobject->schema (parse-json text) :strict t)))
    (ok (equal (schema-webhooks schema) '((:label "https://m" :url "https://m" :on ("publish" "submit"))
                                          (:label "https://n" :url "https://n" :on ("draft"))))
        "on is read as an array of events, one event being an array of one")
    (ok (search "\"on\":[\"publish\",\"submit\"]" (to-json (schema->jobject schema))) "and written back as one"))
  (dolist (on '("[\"saved\"]" "true" "[null]"))
    (ok (signals (jobject->schema (parse-json (format nil "{\"koyaSchema\": 1, \"webhooks\": [{\"url\": \"https://m\", \"on\": ~a}]}" on)) :strict t)
                 'schema-error)
        (format nil "on ~a is refused" on))))

(deftest a-webhook-s-fields-on-the-wire
  (flet ((document (fields)
           (format nil "{\"koyaSchema\":1,\"webhooks\":[{\"label\":\"h\",\"url\":\"https://e.x/\",\"fields\":~a}],\"models\":[{\"name\":\"blog\",\"kind\":\"list\",\"fields\":[{\"name\":\"title\",\"type\":\"text\"},{\"name\":\"eventAt\",\"type\":\"datetime\"}]},{\"name\":\"tag\",\"kind\":\"list\",\"fields\":[{\"name\":\"name\",\"type\":\"text\"}]}]}"
                   fields)))
    (let ((schema (jobject->schema (parse-json (document "{\"tag\":[],\"blog\":\"eventAt\"}")) :strict t)))
      (ok (equal (schema-webhooks schema)
                 '((:label "h" :url "https://e.x/" :fields (("blog" "eventAt") ("tag")))))
          "it is read as an object of models and their fields, one field being an array of one")
      (ok (search "\"fields\":{\"blog\":[\"eventAt\"],\"tag\":[]}" (to-json (schema->jobject schema)))
          "and written back as one, a model with no field included"))
    (ok (equal (schema-webhooks (jobject->schema (parse-json (document "{}")) :strict t))
               '((:label "h" :url "https://e.x/")))
        "one that names no model is as one left out")
    (dolist (case '(("null" "webhook \"h\": fields is null")
                    ("true" "webhook \"h\": fields is true")
                    ("[\"title\"]" "webhook \"h\": fields must list models, each with its fields, got [\"title\"]")
                    ("{\"blog\":null}" "webhook \"h\": fields of blog is null")
                    ("{\"blog\":[\"title\",true]}" "webhook \"h\": fields of blog holds true")
                    ("{\"blog\":5}" "webhook \"h\": fields of blog must name fields, got 5")))
      (destructuring-bind (fields message) case
        (ok (equal (read-refusal (document fields)) message) message)))))

(deftest webhooks-written-by-older-schemas
  (let ((wire (jobject->schema (parse-json "{\"koyaSchema\": 1, \"webhooks\": [{\"label\": \"new\", \"url\": \"https://new\", \"events\": [\"draft\"]}, {\"url\": \"https://m\", \"only\": [\"m\"]}], \"models\": [{\"name\": \"m\", \"kind\": \"list\", \"webhooks\": [{\"url\": \"https://old\"}]}]}"))))
    (ok (equal (first (schema-webhooks wire)) '(:label "new" :url "https://new"))
        "the events older schemas carried are dropped on load")
    (ok (equal (second (schema-webhooks wire)) '(:label "https://m" :url "https://m" :only ("m")))
        "a label defaults to the URL on the wire, and :only survives it")
    (ok (null (model-options (schema-model wire "m")))
        "a webhooks key left on a model by an older schema is ignored")))

(deftest renames-on-the-wire
  (ok (signals (jobject->schema (parse-json "{\"koyaSchema\": 1, \"models\": [{\"name\": \"m\", \"kind\": \"list\", \"was\": 5}]}"))
               'schema-error)
      "a was that is not a name at all is refused, not left to signal elsewhere")
  (testing "a JSON null is not the name \"null\""
    (dolist (json '("{\"koyaSchema\": 1, \"models\": [{\"name\": \"m\", \"kind\": \"list\", \"was\": null}]}"
                    "{\"koyaSchema\": 1, \"models\": [{\"name\": \"m\", \"kind\": \"list\", \"fields\": [{\"name\": \"a\", \"type\": \"text\", \"was\": null}]}]}"))
      (ok (signals (jobject->schema (parse-json json)) 'schema-error) json)))
  (testing "a rename travels over the wire"
    (let* ((schema (make-schema :models (list (make-model "article" :list
                                                          (list (make-field :subtitle :text :was :lede))
                                                          :was 'post))))
           (json (to-json (schema->jobject schema)))
           (back (schema-model (jobject->schema (parse-json json)) "article")))
      (ok (search "\"was\":\"post\"" json))
      (ok (search "\"was\":\"lede\"" json))
      (ok (string= (model-was back) "post"))
      (ok (string= (field-was (model-field back :subtitle)) "lede")))))

(deftest an-inquiry-model-on-the-wire
  (let* ((obj (parse-json "{\"koyaSchema\":1,\"models\":[{\"name\":\"contact\",\"kind\":\"inquiry\",
                           \"fields\":[{\"name\":\"email\",\"type\":\"text\"}],
                           \"statuses\":[{\"name\":\"New\"},{\"name\":\"Done\",\"archived\":true,\"was\":\"Closed\"}]}]}"))
         (model (schema-model (jobject->schema obj :strict t) "contact")))
    (ok (eq (model-kind model) :inquiry))
    (ok (equal (model-statuses model) '((:name "New") (:name "Done" :archived t :was "Closed"))))
    (ok (search "\"statuses\":[{\"name\":\"New\"},{\"name\":\"Done\",\"archived\":true,\"was\":\"Closed\"}]"
                (to-json (schema->jobject (make-schema :models (list model)))))
        "and they are written back as they were read"))
  (flet ((refusal (statuses)
           (handler-case
               (progn (jobject->schema (parse-json (format nil "{\"koyaSchema\":1,\"models\":[{\"name\":\"contact\",\"kind\":\"inquiry\",\"statuses\":~a}]}" statuses))
                                       :strict t)
                      nil)
             (schema-error (e) (schema-error-message e)))))
    (ok (search "statuses must be an array" (refusal "\"New\"")))
    (ok (search "each status must be an object" (refusal "[\"New\"]")))
    (ok (search "status \"New\" has unknown key \"hidden\"" (refusal "[{\"name\":\"New\",\"hidden\":true}]")))
    (ok (search "archived is null" (refusal "[{\"name\":\"New\",\"archived\":null}]")))
    (ok (search "a status must be a non-empty string, got true" (refusal "[{\"name\":true}]"))))
  (let ((misfit (aref (jget (change->jobject (list :op :change-statuses :model "contact" :from '() :to '()
                                                   :misfits (list (list :id "a" :label "a@example.com" :field "status"
                                                                        :message "is \"Done\", which the model no longer has"))))
                            "misfits")
                      0)))
    (ok (equal (jget misfit "field") "status") "an inquiry at a status taken away is a misfit")
    (ng (nth-value 1 (jget misfit "version")) "with no version, since an inquiry has none")))

(deftest a-label-on-the-wire
  (let* ((schema (make-schema :models (list (make-model "m" :list (list (make-field :title :text)) :label :title))))
         (obj (schema->jobject schema)))
    (ok (string= (jget (aref (jget obj "models") 0) "label") "title"))
    (ok (string= (model-label (schema-model (jobject->schema (parse-json (to-json obj))) "m")) "title"))
    (ng (nth-value 1 (jget (aref (jget (schema->jobject (make-schema :models (list (make-model "m" :list nil))))
                                       "models") 0)
                           "label"))
        "absent when there is none")))

(deftest a-history-on-the-wire
  (flet ((model-json (&rest options)
           (aref (jget (schema->jobject (make-schema :models (list (apply #'make-model "m" :list nil options)))) "models") 0))
         (read-model (json)
           (schema-model (jobject->schema (parse-json (format nil "{\"koyaSchema\": 1, \"models\": [~a]}" json))) "m")))
    (ok (eq (jget (model-json :history t) "history") t))
    (ng (nth-value 1 (jget (model-json) "history")) "absent when the model keeps none")
    (ok (model-history-p (read-model "{\"name\": \"m\", \"kind\": \"list\", \"history\": true}")))
    (ng (model-history-p (read-model "{\"name\": \"m\", \"kind\": \"list\", \"history\": false}")))
    (ng (model-history-p (read-model "{\"name\": \"m\", \"kind\": \"list\"}")))
    (ok (signals (read-model "{\"name\": \"m\", \"kind\": \"list\", \"history\": null}") 'schema-error))))

(deftest options-are-written-in-one-order
  (flet ((json (field)
           (to-json (schema->jobject (make-schema :models (list (make-model "m" :list (list field))))))))
    (ok (string= (json (make-field :title :text :required t :max-length 10 :unique t))
                 (json (make-field :title :text :unique t :max-length 10 :required t)))
        "however the field was given its options")))

(deftest a-help-text-on-the-wire
  (let* ((schema (make-schema :models (list (make-model "m" :list (list (make-field :cover :media :help "1200x630"))))))
         (obj (schema->jobject schema))
         (field (aref (jget (aref (jget obj "models") 0) "fields") 0)))
    (ok (string= (jget field "help") "1200x630"))
    (ok (string= (field-option (model-field (schema-model (jobject->schema (parse-json (to-json obj))) "m") :cover) :help)
                 "1200x630"))))

(deftest custom-fields-on-the-wire
  (let* ((obj (schema->jobject (with-seo)))
         (json (to-json obj))
         (back (jobject->schema (parse-json json))))
    (ok (search "\"customFields\":[{\"name\":\"seo\",\"fields\":[" json))
    (ok (search "{\"name\":\"meta\",\"type\":\"custom\",\"customField\":\"seo\"}" json)
        "a model names it and does not repeat its fields")
    (ok (equal (mapcar #'field-name (field-fields (model-field (schema-model back "blog") :meta)))
               '("title" "image" "kind")))
    (ok (string= json (to-json (schema->jobject back))) "and the round trip is stable"))
  (ng (search "customFields" (to-json (schema->jobject (make-schema)))) "absent when there are none"))

(deftest repeaters-on-the-wire
  (let* ((json (to-json (schema->jobject (blocks-schema))))
         (back (jobject->schema (parse-json json))))
    (ok (search "{\"name\":\"blocks\",\"type\":\"repeater\",\"customFields\":[\"heading\",\"body\"]}" json))
    (ok (equal (mapcar #'custom-field-name (field-row-kinds (model-field (schema-model back "page") :blocks)))
               '("heading" "body")))))

(deftest a-schema-read-from-json-interns-its-fields-keywords
  (let* ((schema (jobject->schema (parse-json "{\"koyaSchema\": 1,
                                                \"customFields\": [{\"name\": \"card\", \"fields\": [{\"name\": \"cardCaptionQq\", \"type\": \"text\"}]}],
                                                \"models\": [{\"name\": \"page\", \"kind\": \"list\", \"fields\": [
                                                  {\"name\": \"pageWidthQq\", \"type\": \"number\"},
                                                  {\"name\": \"card\", \"type\": \"custom\", \"customField\": \"card\"}]}]}")))
         (model (schema-model schema "page")))
    (ok (eq (field-key (model-field model "pageWidthQq")) (find-symbol "PAGE-WIDTH-QQ" :keyword))
        "a model's fields")
    (ok (eq (field-key (first (field-fields (model-field model "card")))) :card-caption-qq)
        "and those of the fields inside a custom field")))

(deftest a-deploy-s-changes-on-the-wire
  (flet ((blog (&rest options)
           (make-schema :models (list (make-model "blog" :list (list (apply #'make-field :title :text options)
                                                                      (make-field :body :richtext)))))))
    (let ((change (first (diff-schemas (blog) (make-schema :models (list (make-model "blog" :list (list (make-field :title :text)
                                                                                                     (make-field :body :textarea)))))))))
      (ok (string= (jget (change->jobject change) "op") "change_field_type") "an op is written in snake case")
      (ok (string= (jget (change->jobject change) "path") "blog.body"))
      (ok (eq (jget (change->jobject change) "destructive") t))
      (ok (search "richtext -> textarea" (jget (change->jobject change) "description"))))
    (let ((change (append (first (diff-schemas (blog) (blog :required t)))
                          (list :misfits (list (list :id "a" :label "First" :field "title" :version "draft" :message "is required")
                                               (list :id "b" :label "b" :field "title" :version "published" :message "is required"))))))
      (let ((misfits (jget (change->jobject change) "misfits")))
        (ok (= (length misfits) 2) "the contents that do not fit are listed")
        (ok (equal (jget (aref misfits 0) "id") "a"))
        (ok (equal (jget (aref misfits 0) "label") "First"))
        (ok (equal (jget (aref misfits 0) "field") "title"))
        (ok (equal (jget (aref misfits 0) "version") "draft"))
        (ok (equal (jget (aref misfits 0) "message") "is required"))))
    (ng (nth-value 1 (jget (change->jobject (first (diff-schemas (blog) (blog :required t)))) "misfits"))
        "and a change with none has no list")))

(defun refusal (thunk)
  (handler-case (progn (funcall thunk) nil)
    (schema-error (e) (schema-error-message e))))

(defun read-refusal (json)
  (refusal (lambda () (jobject->schema (parse-json json) :strict t))))

(defun model-with (field)
  (format nil "{\"koyaSchema\":1,\"models\":[{\"name\":\"x\",\"kind\":\"list\",\"fields\":[~a]}]}" field))

(deftest a-schema-error-says-what-a-schema-document-says
  (dolist (case `((,(model-with "{\"name\":\"a\",\"type\":\"text\",\"maxLength\":\"z\"}")
                   ,(lambda () (make-field :a :text :max-length "z"))
                   "field \"a\": option maxLength must be a positive integer, got \"z\"")
                  (,(model-with "{\"name\":\"a\",\"type\":\"text\",\"maxLength\":[1,\"b\"]}")
                   ,(lambda () (make-field :a :text :max-length '(1 "b")))
                   "field \"a\": option maxLength must be a positive integer, got [1,\"b\"]")
                  (,(model-with "{\"name\":\"a\",\"type\":\"text\",\"maxLength\":true}")
                   ,(lambda () (make-field :a :text :max-length t))
                   "field \"a\": option maxLength must be a positive integer, got true")
                  (,(model-with "{\"name\":\"a\",\"type\":\"select\",\"options\":[]}")
                   ,(lambda () (make-field :a :select :options '()))
                   "field \"a\": option options must be a non-empty list of strings, got []")
                  (,(model-with "{\"name\":\"a\",\"type\":\"select\",\"options\":[\"r\",\"r\"]}")
                   ,(lambda () (make-field :a :select :options '("r" "r")))
                   "field \"a\": option options must be a list without duplicates, got [\"r\",\"r\"]")
                  (,(model-with "{\"name\":\"a\",\"type\":\"number\",\"maxLength\":3}")
                   ,(lambda () (make-field :a :number :max-length 3))
                   "option maxLength is not allowed on number field \"a\"")
                  (,(model-with "{\"name\":\"a\",\"type\":\"text\",\"pattern\":\"(\"}")
                   ,(lambda () (make-field :a :text :pattern "("))
                   "field \"a\": pattern \"(\" is not a valid regular expression")
                  (,(model-with "{\"name\":\"a\",\"type\":\"reference\",\"model\":\"Bad Name\"}")
                   ,(lambda () (make-field :a :reference :model "Bad Name"))
                   "field \"a\": option model must be a model name, got \"Bad Name\"")
                  ("{\"koyaSchema\":1,\"models\":[{\"name\":\"x\",\"kind\":\"list\",\"history\":\"yes\",\"fields\":[]}]}"
                   ,(lambda () (make-model "x" :list '() :history "yes"))
                   "model \"x\": history must be true or false, got \"yes\"")
                  ("{\"koyaSchema\":1,\"models\":[{\"name\":\"x\",\"kind\":\"list\",\"label\":\"nope\",\"fields\":[]}]}"
                   ,(lambda () (check-schema (make-schema :models (list (make-model "x" :list '() :label :nope)))))
                   "model x: label refers to unknown field \"nope\"")
                  ("{\"koyaSchema\":1,\"webhooks\":[{\"label\":\"h\",\"url\":\"https://e.x/\",\"only\":[\"nope\"]}],\"models\":[]}"
                   ,(lambda () (check-schema (make-schema :webhooks (list (make-webhook "h" "https://e.x/" :only '(nope))))))
                   "webhook \"h\": only names unknown model \"nope\"")))
    (destructuring-bind (json thunk message) case
      (testing message
        (ok (equal (read-refusal json) message) "read from a schema document")
        (ok (equal (refusal thunk) message) "and declared in Lisp alike"))))
  (testing "a value that only a schema document can hold is written as JSON"
    (ok (equal (read-refusal (model-with "{\"name\":\"a\",\"type\":\"text\",\"maxLength\":{\"q\":1}}"))
               "field \"a\": option maxLength must be a positive integer, got {\"q\":1}"))
    (ok (equal (read-refusal "{\"koyaSchema\":{\"v\":1},\"models\":[]}")
               "unsupported koyaSchema version {\"v\":1} (expected 1)"))
    (ok (equal (read-refusal "{\"koyaSchema\":1,\"webhooks\":[{\"label\":{\"a\":1},\"url\":\"https://e.x/\"}],\"models\":[]}")
               "webhook label must be a non-empty string, got {\"a\":1}"))
    (ok (equal (read-refusal "{\"koyaSchema\":null,\"models\":[]}")
               "unsupported koyaSchema version null (expected 1)")
        "null is null")
    (ok (equal (read-refusal (model-with "{\"name\":\"a\",\"type\":\"text\",\"maxLength\":[null]}"))
               "field \"a\": option maxLength must be a positive integer, got [null]"))
    (ok (equal (read-refusal (model-with "{\"name\":\"a\",\"type\":\"select\",\"options\":false}"))
               "field \"a\": option options must be an array, got false")
        "and false where a list goes is false, though an empty list and false read alike")
    (ok (equal (read-refusal (model-with "{\"name\":\"a\",\"type\":\"text\",\"options\":false}"))
               "option options is not allowed on text field \"a\"")
        "on a field that does not take the option, what is said first is that it does not"))
  (testing "a key a schema document leaves out is said to be missing, not false"
    (ok (equal (read-refusal "{\"models\":[]}") "koyaSchema is missing (expected 1)"))
    (ok (equal (read-refusal "{\"koyaSchema\":1,\"webhooks\":[{\"label\":\"h\"}],\"models\":[]}")
               "webhook \"h\": url is missing"))
    (ok (equal (read-refusal "{\"koyaSchema\":1,\"webhooks\":[{}],\"models\":[]}")
               "a webhook's url is missing")))
  (testing "a webhook without a label, which goes by its url, is refused for a bad url, not a bad label"
    (ok (equal (read-refusal "{\"koyaSchema\":1,\"webhooks\":[{\"url\":5}],\"models\":[]}")
               "a webhook's url must be a non-empty string, got 5"))
    (ok (equal (read-refusal "{\"koyaSchema\":1,\"webhooks\":[{\"url\":\"\"}],\"models\":[]}")
               "a webhook's url must be a non-empty string, got \"\"")))
  (testing "a label that is false is a bad label, not one left out"
    (ok (equal (read-refusal "{\"koyaSchema\":1,\"webhooks\":[{\"label\":false,\"url\":\"https://e.x/\"}],\"models\":[]}")
               "webhook label must be a non-empty string, got false"))
    (ok (equal (read-refusal "{\"koyaSchema\":1,\"webhooks\":[{\"label\":false,\"url\":5}],\"models\":[]}")
               "webhook label must be a non-empty string, got false")))
  (flet ((field (json) (format nil "{\"koyaSchema\":1,\"customFields\":[{\"name\":\"t\",\"fields\":[{\"name\":\"t\",\"type\":\"text\"}]}],\"models\":[{\"name\":\"t\",\"kind\":\"list\"},{\"name\":\"x\",\"kind\":\"list\",\"fields\":[~a]}]}" json))
         (model (json) (format nil "{\"koyaSchema\":1,\"models\":[{\"name\":\"x\",\"kind\":\"list\",\"fields\":[{\"name\":\"t\",\"type\":\"text\"}],~a}]}" json))
         (webhook (json) (format nil "{\"koyaSchema\":1,\"webhooks\":[{\"label\":\"h\",\"url\":\"https://e.x/\",~a}],\"models\":[{\"name\":\"t\",\"kind\":\"list\"},{\"name\":\"null\",\"kind\":\"list\"}]}" json)))
    (testing "true, false and null where a name goes are refused as what they are, not read as the names t, nil and null"
      (dolist (case `((,(field "{\"name\":\"a\",\"type\":\"reference\",\"model\":true}") "field \"a\": option model is true")
                      (,(field "{\"name\":\"a\",\"type\":\"reference\",\"model\":false}") "field \"a\": option model is false")
                      (,(field "{\"name\":\"a\",\"type\":\"custom\",\"customField\":true}") "field \"a\": option customField is true")
                      (,(field "{\"name\":\"a\",\"type\":\"repeater\",\"customFields\":[true]}") "field \"a\": option customFields holds true")
                      (,(field "{\"name\":\"a\",\"type\":\"repeater\",\"customFields\":[\"t\",null]}") "field \"a\": option customFields holds null")
                      (,(field "{\"name\":\"a\",\"type\":\"select\",\"options\":[true]}") "field \"a\": option options holds true")
                      (,(field "{\"name\":\"a\",\"type\":\"select\",\"options\":[\"r\",false]}") "field \"a\": option options holds false")
                      (,(field "{\"name\":\"a\",\"type\":\"select\",\"options\":[1,null]}") "field \"a\": option options holds null")
                      (,(field "{\"name\":\"a\",\"type\":\"text\",\"was\":true}") "field \"a\": option was is true")
                      (,(field "{\"name\":\"a\",\"type\":\"text\",\"was\":false}") "field \"a\": option was is false")
                      (,(model "\"was\":true") "model \"x\": was is true")
                      (,(model "\"was\":false") "model \"x\": was is false")
                      (,(model "\"label\":true") "model \"x\": label is true")
                      (,(model "\"label\":false") "model \"x\": label is false")
                      (,(webhook "\"only\":true") "webhook \"h\": only is true")
                      (,(webhook "\"only\":false") "webhook \"h\": only is false")
                      (,(webhook "\"only\":null") "webhook \"h\": only is null")
                      (,(webhook "\"only\":[true]") "webhook \"h\": only holds true")
                      (,(webhook "\"only\":[\"t\",false]") "webhook \"h\": only holds false")
                      (,(webhook "\"only\":[null]") "webhook \"h\": only holds null")))
        (destructuring-bind (json message) case
          (ok (equal (read-refusal json) message) message))))
    (testing "and the strings \"t\", \"nil\" and \"null\" there are still names"
      (dolist (json (list (field "{\"name\":\"a\",\"type\":\"reference\",\"model\":\"t\"}")
                          (field "{\"name\":\"a\",\"type\":\"custom\",\"customField\":\"t\"}")
                          (field "{\"name\":\"a\",\"type\":\"repeater\",\"customFields\":[\"t\"]}")
                          (field "{\"name\":\"a\",\"type\":\"select\",\"options\":[\"t\",\"nil\",\"null\"]}")
                          (field "{\"name\":\"a\",\"type\":\"text\",\"was\":\"t\"}")
                          (model "\"label\":\"t\",\"was\":\"nil\"")
                          (webhook "\"only\":[\"t\",\"null\"]")
                          (webhook "\"only\":\"null\"")))
        (ok (null (read-refusal json)) json))))
  (testing "a Lisp option koya does not know is refused as one"
    (ok (equal (refusal (lambda () (make-field :a :text :max-length-2 3)))
               "option max-length-2 is not allowed on text field \"a\""))))

(deftest a-key-koya-does-not-know-is-refused-wherever-it-is
  (dolist (case '(("{\"koyaSchema\":1,\"extraTop\":1,\"models\":[]}"
                   "schema has unknown key \"extraTop\"")
                  ("{\"koyaSchema\":1,\"webhooks\":[{\"label\":\"h\",\"url\":\"https://e.x/\",\"bogus\":1}]}"
                   "webhook \"h\" has unknown key \"bogus\"")
                  ("{\"koyaSchema\":1,\"models\":[{\"name\":\"x\",\"kind\":\"list\",\"histroy\":true}]}"
                   "model \"x\" has unknown key \"histroy\"")
                  ("{\"koyaSchema\":1,\"customFields\":[{\"name\":\"c\",\"fields\":[],\"bogus\":1}]}"
                   "custom field \"c\" has unknown key \"bogus\"")
                  ("{\"koyaSchema\":1,\"models\":[{\"name\":\"x\",\"kind\":\"list\",\"fields\":[{\"name\":\"a\",\"type\":\"text\",\"bogus\":1}]}]}"
                   "field \"a\" has unknown option \"bogus\"")
                  ("{\"koyaSchema\":1,\"customFields\":[{\"name\":\"c\",\"fields\":[{\"name\":\"b\",\"type\":\"text\",\"bogus\":1}]}]}"
                   "field \"b\" has unknown option \"bogus\"")))
    (destructuring-bind (json message) case
      (testing message
        (ok (equal (read-refusal json) message))))))

(deftest every-key-koya-writes-is-read-strictly
  (let ((schema (jobject->schema
                 (parse-json "{\"koyaSchema\":1,
                               \"webhooks\":[{\"label\":\"h\",\"url\":\"https://e.x/\",\"only\":[\"post\"]}],
                               \"customFields\":[{\"name\":\"meta\",\"fields\":[{\"name\":\"title\",\"type\":\"text\"}]}],
                               \"models\":[{\"name\":\"post\",\"kind\":\"list\",\"was\":\"article\",\"label\":\"title\",\"history\":true,
                                            \"previewUrl\":\"https://e.x/preview/{CONTENT_ID}\",\"publicUrl\":\"https://e.x/{CONTENT_ID}\",
                                            \"fields\":[{\"name\":\"title\",\"type\":\"text\"}]}]}")
                 :strict t)))
    (ok (string= (to-json (schema->jobject schema))
                 (to-json (schema->jobject (jobject->schema (schema->jobject schema) :strict t))))
        "what koya writes it reads back, refusing nothing")
    (let ((post (schema-model schema "post")))
      (ok (equal (list (model-preview-url post) (model-public-url post) (model-label post) (model-history-p post) (model-was post))
                 '("https://e.x/preview/{CONTENT_ID}" "https://e.x/{CONTENT_ID}" "title" t "article"))
          "and every model key is kept"))))

(deftest an-option-koya-does-not-know-is-dropped-when-read-leniently
  (let ((schema (jobject->schema
                 (parse-json "{\"koyaSchema\":1,
                               \"customFields\":[{\"name\":\"meta\",\"fields\":[{\"name\":\"title\",\"type\":\"text\",\"newOption\":1}]}],
                               \"models\":[{\"name\":\"post\",\"kind\":\"list\",\"fields\":[{\"name\":\"title\",\"type\":\"text\",\"required\":true,\"newOption\":1}]}]}"))))
    (ok (equal (to-json (schema->jobject schema))
               "{\"koyaSchema\":1,\"webhooks\":[],\"models\":[{\"name\":\"post\",\"kind\":\"list\",\"fields\":[{\"name\":\"title\",\"type\":\"text\",\"required\":true}]}],\"customFields\":[{\"name\":\"meta\",\"fields\":[{\"name\":\"title\",\"type\":\"text\"}]}]}")
        "a model's field and a custom field's alike keep the options koya knows")))
