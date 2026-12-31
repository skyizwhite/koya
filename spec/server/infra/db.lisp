(defpackage #:koya-spec/server/infra/db
  (:use #:cl #:rove)
  (:import-from #:koya-spec/server/schema #:with-two-factor)
  (:import-from #:koya-server/domain/key #:make-key)
  (:import-from #:koya-server/domain/media #:make-media)
  (:import-from #:koya-spec/server/stored #:stored-content)
  (:import-from #:koya-server/usecases/ports/deploys #:list-deploys #:count-deploys)
  (:import-from #:koya-server/usecases/schema #:replace-schema)
  (:import-from #:koya-server/infra/db/connection
                #:connect-db #:disconnect-db #:exec #:fetch #:fetch-one #:col #:with-db-transaction
                #:in-transaction-p #:fetch-value #:*db* #:with-db)
  (:import-from #:koya-server/infra/main #:open-store)
  (:import-from #:koya-server/infra/db/sql
                #:sql #:sql-text #:sql-params #:bound #:fragment #:all-of #:any-of #:in-list #:like-pattern #:json-at)
  (:import-from #:koya-core/time #:iso-from-now)
  (:import-from #:koya-server/infra/db/migrations #:migrate #:current-version #:newer-database)
  (:import-from #:koya-server/infra/db/schema-dump #:migrated-snapshot #:read-snapshot)
  (:import-from #:koya-server/usecases/ports/spaces
                #:load-schema #:find-model #:list-spaces #:delete-space #:space-webhooks
                #:find-space)
  (:import-from #:koya-server/usecases/spaces #:create-space)
  (:import-from #:koya-server/usecases/ports/media #:insert-media)
  (:import-from #:koya-server/domain/id #:new-id)
  (:import-from #:koya-server/domain/deploy
                #:deploy-changes #:deploy-change-count #:deploy-destructive #:deploy-by #:deploy-via
                #:change-description #:change-op)
  (:import-from #:koya-core/schema
                #:make-field #:make-model #:make-schema #:make-webhook
                #:schema-webhooks #:schema-models #:model-name #:model-field
                #:make-custom-field #:schema-custom-fields #:custom-field-name
                #:field-fields #:field-name #:model-history-p #:model-public-url #:schema-model)
  (:import-from #:koya-core/schema-json #:schema->jobject)
  (:import-from #:koya-core/case #:jvalue->data #:data->jobject)
  (:import-from #:koya-core/data #:data-equal)
  (:import-from #:koya-spec/core/case #:same-json)
  (:import-from #:koya-spec/server/overrides #:with-env)
  (:import-from #:access #:access #:accesses)
  (:import-from #:koya-server/usecases/ports/contents
                #:list-revisions #:count-revisions)
  (:import-from #:koya-server/usecases/contents #:create #:update-draft #:publish #:destroy #:unpublish #:discard
                #:content-by-slug)
  (:import-from #:koya-server/domain/errors #:not-found)
  (:import-from #:koya-server/usecases/delivery #:delivered-list-content-by-slug)
  (:import-from #:koya-server/domain/query #:parse-query)
  (:import-from #:koya-core/validate #:validation-error)
  (:import-from #:koya-core/json #:parse-json)
  (:import-from #:koya-core/diff
                #:destructive-changes-p)
  (:import-from #:koya-server/usecases/ports/sessions #:make-session-store #:delete-sessions)
  (:import-from #:koya-server/infra/db/sessions #:purge-expired-sessions)
  (:import-from #:koya-server/domain/content
                #:content-id #:content-model #:content-published #:content-draft #:content-status #:data-text)
  (:import-from #:koya-server/domain/revision
                #:revision-event #:revision-data #:revision-created-at)
  (:import-from #:lack/middleware/session/store
                #:fetch-session #:store-session #:remove-session)
  (:import-from #:koya-core/json
                #:to-json #:jget)
  (:import-from #:koya-server/usecases/ports/keys #:insert-delivery-key #:insert-management-key)
  (:import-from #:koya-server/usecases/ports/inquiries #:insert-inquiry #:model-inquiries)
  (:import-from #:koya-server/domain/inquiry #:make-inquiry #:inquiry-status #:inquiry-data))
(in-package #:koya-spec/server/infra/db)

(setup
  (connect-db ":memory:")
  (migrate))

(teardown
  (disconnect-db))

(defun schema-a ()
  (make-schema :webhooks (list (make-webhook "hook" "https://x/hook"))
               :models (list (make-model "blog" :list (list (make-field :title :text :required t)
                                                            (make-field :body :richtext)))
                             (make-model "about" :object (list (make-field :body :richtext))))))

(defun schema-b ()
  (make-schema :models (list (make-model "blog" :list (list (make-field :title :text)
                                                            (make-field :event-at :datetime))))))

(defun migrated-to (version)
  (connect-db ":memory:")
  (let ((koya-server/infra/db/migrations::*migrations*
          (remove version koya-server/infra/db/migrations::*migrations* :key #'car :test #'<)))
    (migrate)))

(defun migrated-fully ()
  (connect-db ":memory:")
  (migrate))

(deftest migrations
  (ok (= (current-version) 27))
  (ok (null (migrate)) "second run applies nothing")
  (ok (fetch-one "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'contents'")))

(deftest a-database-is-opened-again-once-no-one-uses-it
  (let* ((before *db*)
         (opening (with-db
                    (let ((thread (sb-thread:make-thread (lambda () (open-store ":memory:")))))
                      (sleep 0.05)
                      (ok (eq *db* before) "who uses it keeps the connection")
                      thread))))
    (sb-thread:join-thread opening)
    (ok (not (eq *db* before)) "and it is opened again after")))

(deftest a-migration-that-fails-leaves-the-database-as-it-was
  (migrated-fully)
  (dolist (failing '((28 "CREATE TABLE probe (x TEXT)" "INSERT INTO nowhere VALUES (1)")
                     (28 :foreign-keys-off "CREATE TABLE probe (x TEXT)"
                      "INSERT INTO delivery_keys (id, space, key_hash, created_at) VALUES ('k', 'nobody', 'h', 'now')")))
    (let ((koya-server/infra/db/migrations::*migrations*
            (append koya-server/infra/db/migrations::*migrations* (list failing))))
      (ok (signals (migrate)) (format nil "a migration ~:[whose statement fails~;that leaves a key pointing nowhere~] fails"
                                      (eq (second failing) :foreign-keys-off)))
      (ok (= (current-version) 27) "its version is not recorded")
      (ok (null (fetch-one "SELECT name FROM sqlite_master WHERE name = 'probe'")) "and what it did is undone")
      (ok (null (fetch-one "SELECT id FROM delivery_keys WHERE id = 'k'")))
      (ok (signals (migrate)) "so it fails again on the next start")
      (ok (= (current-version) 27))))
  (migrated-fully))

(deftest a-database-a-newer-koya-migrated-is-not-opened
  (migrated-fully)
  (exec "INSERT INTO schema_version (version, applied_at) VALUES (?, ?)" 99 "2026-12-04T00:00:00Z")
  (let ((refusal (handler-case (progn (migrate) nil)
                   (newer-database (e) (princ-to-string e)))))
    (ok (search "version 99" (or refusal "")) "the database's version is named")
    (ok (search "knows up to 27" (or refusal "")) "and the newest this koya knows"))
  (ok (= (current-version) 99) "and nothing is written to it")
  (migrated-fully))

(deftest a-session-kept-before-sessions-ended-is-ended
  (migrated-to 22)
  (exec "INSERT INTO sessions (id, data, expires_at) VALUES ('kept', '{}', ?)" (iso-from-now 3600))
  (ok (equal (migrate) '(23 24 25 26 27)))
  (ok (zerop (session-count)) "every session is ended, so the owner logs in again")
  (migrated-fully))

(deftest a-media-id-becomes-its-space-s-own
  (migrated-to 20)
  (create-space "one")
  (create-space "two")
  (exec "INSERT INTO media (id, space, filename, mime, size, width, height, alt, created_at)
         VALUES ('keptkeptkept', 'one', 'a.png', 'image/png', 3, 2, 1, 'An alt', '2024-01-01T00:00:00.000Z')")
  (ok (equal (migrate) '(21 22 23 24 25 26 27)))
  (ok (equal (col (fetch-one "SELECT * FROM media WHERE space = 'one' AND id = 'keptkeptkept'") "alt") "An alt")
      "a media is kept as it was")
  (ok (insert-media (make-media :space "two" :id "keptkeptkept" :filename "b.png" :mime "image/png" :size 1))
      "and another space may hold its id")
  (ng (insert-media (make-media :space "one" :id "keptkeptkept" :filename "c.png" :mime "image/png" :size 1))
      "but not its own space again")
  (migrated-fully))

(deftest a-deploy-from-before-came-from-nowhere-in-particular
  (migrated-to 21)
  (create-space "old")
  (exec "INSERT INTO schema_deploys (id, space, changes, change_count, destructive, deployed_by, created_at)
         VALUES ('d1', 'old', '[]', 1, 0, 'owner', '2024-01-01T00:00:00.000Z')")
  (ok (equal (migrate) '(22 23 24 25 26 27)))
  (let ((deploy (first (list-deploys "old"))))
    (ok (string= (deploy-by deploy) "owner") "a deploy is kept as it was")
    (ok (string= (deploy-via deploy) "") "and says nothing of an import or a copy it cannot know of"))
  (migrated-fully))

(deftest stored-url-templates-that-are-not-web-addresses-are-dropped
  (migrated-to 9)
  (create-space "legacy")
  (exec "INSERT INTO models (space, name, kind, definition, position) VALUES (?, ?, ?, ?, ?)"
        "legacy" "about" "object"
        "{\"name\":\"about\",\"kind\":\"object\",\"fields\":[],\"previewUrl\":\"javascript:alert(1)\",\"publicUrl\":\"https://x/about\"}"
        0)
  (ok (equal (migrate) '(10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27)))
  (let ((definition (col (fetch-one "SELECT definition FROM models WHERE space = 'legacy'") "definition")))
    (ng (search "previewUrl" definition))
    (ok (search "https://x/about" definition) "a web address is kept"))
  (migrated-fully))

(deftest stored-webhooks-that-are-not-web-addresses-are-dropped
  (migrated-to 10)
  (create-space "legacy")
  (exec "UPDATE spaces SET webhooks = ? WHERE name = 'legacy'"
        "[{\"label\":\"bare\",\"url\":\"example.com/hook\"},{\"label\":\"site\",\"url\":\"https://x/hook\"},{\"label\":\"ftp\",\"url\":\"ftp://x/hook\"}]")
  (ok (equal (migrate) '(11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27)))
  (ok (equal (mapcar (lambda (hook) (getf hook :label)) (space-webhooks "legacy")) '("site"))
      "the space still reads, with the one hook that can be sent")
  (migrated-fully))

(deftest models-made-before-a-history-was-asked-for-keep-theirs
  (migrated-to 17)
  (create-space "older")
  (exec "INSERT INTO models (space, name, kind, definition, position) VALUES (?, ?, ?, ?, ?)"
        "older" "post" "list" "{\"name\":\"post\",\"kind\":\"list\",\"fields\":[{\"name\":\"title\",\"type\":\"text\"}]}" 0)
  (exec "INSERT INTO models (space, name, kind, definition, position) VALUES (?, ?, ?, ?, ?)"
        "older" "about" "object" "{\"name\":\"about\",\"kind\":\"object\",\"fields\":[],\"publicUrl\":\"https://x/about\"}" 1)
  (ok (equal (migrate) '(18 19 20 21 22 23 24 25 26 27)))
  (ok (every #'model-history-p (schema-models (load-schema "older")))
      "every model there was keeps the history it was keeping")
  (ok (string= (model-public-url (schema-model (load-schema "older") "about")) "https://x/about")
      "and the rest of its definition is left as it was")
  (migrated-fully))

(deftest keys-an-older-koya-stored-in-a-schema-are-read-past
  (migrated-fully)
  (create-space "early")
  (exec "UPDATE spaces SET webhooks = ? WHERE name = 'early'"
        "[{\"label\":\"site\",\"url\":\"https://x/hook\",\"events\":[\"publish\"]}]")
  (exec "INSERT INTO models (space, name, kind, definition, position) VALUES (?, ?, ?, ?, ?)"
        "early" "post" "list" "{\"name\":\"post\",\"kind\":\"list\",\"fields\":[],\"webhooks\":[{\"url\":\"https://x/old\"}]}" 0)
  (ok (equal (mapcar (lambda (hook) (getf hook :label)) (space-webhooks "early")) '("site"))
      "a stored webhook with the events it once carried still reads")
  (ok (equal (mapcar #'model-name (schema-models (load-schema "early"))) '("post"))
      "and so does a stored model with the webhooks it once carried"))

(deftest a-space-keeps-its-newest-20-webhook-calls-from-before
  (migrated-to 18)
  (create-space "chatty")
  (create-space "quiet")
  (flet ((call (space n)
           (exec "INSERT INTO webhook_deliveries (id, space, url, event, ok, created_at) VALUES (?, ?, '', 'publish', 1, '')"
                 (format nil "~a-~3,'0d" space n) space)))
    (dotimes (n 200) (call "chatty" n))
    (dotimes (n 3) (call "quiet" n)))
  (ok (equal (migrate) '(19 20 21 22 23 24 25 26 27)))
  (flet ((ids (space)
           (mapcar (lambda (row) (col row "id"))
                   (fetch "SELECT id FROM webhook_deliveries WHERE space = ? ORDER BY id" space))))
    (ok (equal (ids "chatty") (loop :for n :from 180 :below 200 :collect (format nil "chatty-~3,'0d" n)))
        "a space with more keeps only its newest 20")
    (ok (= (length (ids "quiet")) 3) "and one with fewer keeps them all"))
  (migrated-fully))

(deftest schema-snapshot-matches-the-migrations

  (ok (equal (migrated-snapshot) (read-snapshot))
      "src/server/infra/db/schema.sql is current; regenerate it with (koya-server:write-schema-snapshot)"))

(deftest spaces-are-made-here-not-by-a-deploy
  (ok (null (load-schema "website")) "no space, no schema")
  (ok (string= (create-space "website") "website"))
  (ok (create-space "shop"))
  (ok (equal (mapcar (lambda (s) (getf s :name)) (list-spaces)) '("website" "shop"))
      "in the order they were made")
  (ok (= (getf (first (list-spaces)) :models) 0))
  (ok (= (getf (first (list-spaces)) :media) 0))
  (testing "each space counts its own media"
    (insert-media (make-media :space "shop" :id (new-id) :filename "a.png" :mime "image/png" :size 1))
    (insert-media (make-media :space "shop" :id (new-id) :filename "b.png" :mime "image/png" :size 1))
    (ok (equal (mapcar (lambda (s) (getf s :media)) (list-spaces)) '(0 2))))
  (testing "bad and taken names are refused"
    (ok (signals (create-space "My Space") 'error))
    (ok (signals (create-space "website") 'error)))
  (testing "deleting takes the space's models with it"
    (replace-schema "shop" (schema-b))
    (delete-space "shop")
    (ng (find-space "shop"))
    (ok (null (load-schema "shop")))
    (ok (null (fetch "SELECT * FROM models WHERE space = 'shop'")))))

(deftest schema-round-trip
  (create-space "site")
  (ok (null (schema-models (load-schema "site"))) "empty at first")
  (let ((changes (replace-schema "site" (schema-a))))
    (ok (= (length changes) 6))
    (ok (string= (to-json (schema->jobject (load-schema "site")))
                 (to-json (schema->jobject (schema-a))))))
  (testing "find-model reads a live copy"
    (ok (model-field (find-model "site" "blog") "title"))
    (ng (find-model "site" "nope"))
    (ng (find-model "nope" "blog")))
  (testing "saving again with no change is a no-op"
    (ok (null (replace-schema "site" (schema-a)))))
  (testing "removed models are applied"
    (replace-schema "site" (schema-b))
    (let ((loaded (load-schema "site")))
      (ok (equal (mapcar #'model-name (schema-models loaded)) '("blog")))
      (ok (null (schema-webhooks loaded)))
      (ok (model-field (find-model "site" "blog") "eventAt"))
      (ng (model-field (find-model "site" "blog") "body"))))
  (testing "an empty schema leaves the space with no models"
    (replace-schema "site" (make-schema))
    (ok (null (schema-models (load-schema "site"))))
    (ok (find-space "site") "the space itself stays")
    (ok (null (fetch "SELECT * FROM models")))))

(defun owner-session ()
  (let ((session (make-hash-table :test 'equal)))
    (setf (gethash "owner" session) t)
    session))

(defun session-count ()
  (col (fetch-one "SELECT COUNT(*) AS n FROM sessions") "n"))

(deftest sessions-outlive-the-store
  (exec "DELETE FROM sessions")
  (with-env (("KOYA_SECRET" "first-secret-long-enough-to-log-in-with"))
    (store-session (make-session-store) "sid-1" (owner-session))
    (let ((loaded (fetch-session (make-session-store) "sid-1")))
      (ok (hash-table-p loaded))
      (ok (gethash "owner" loaded) "the owner flag survives"))
    (testing "the id is not stored, so the database holds no session anyone can use"
      (ok (= (session-count) 1))
      (ng (fetch-one "SELECT id FROM sessions WHERE id = ?" "sid-1")))
    (testing "every use moves the end a full day away"
      (exec "UPDATE sessions SET expires_at = ?" (iso-from-now 3600))
      (store-session (make-session-store) "sid-1" (owner-session))
      (ok (string> (col (fetch-one "SELECT expires_at FROM sessions") "expires_at") (iso-from-now (- (* 24 3600) 60)))
          "although the data did not change"))
    (testing "a session ends thirty days after it began, however often it is used"
      (store-session (make-session-store) "sid-1" (owner-session))
      (let ((ends (col (fetch-one "SELECT ends_at FROM sessions") "ends_at")))
        (ok (string> ends (iso-from-now (- (* 30 24 3600) 60))) "a new session has thirty days")
        (ok (string< ends (iso-from-now (+ (* 30 24 3600) 60)))))
      (let ((ends (iso-from-now 3600)))
        (exec "UPDATE sessions SET ends_at = ?" ends)
        (store-session (make-session-store) "sid-1" (fetch-session (make-session-store) "sid-1"))
        (ok (string= (col (fetch-one "SELECT expires_at FROM sessions") "expires_at") ends)
            "and a use moves its end no further than that")))
    (testing "a session that has run out is refused and purged"
      (exec "UPDATE sessions SET expires_at = ?" "2000-01-01T00:00:00.000Z")
      (ng (fetch-session (make-session-store) "sid-1"))
      (purge-expired-sessions)
      (ok (zerop (session-count))))
    (testing "logging out drops the row"
      (store-session (make-session-store) "sid-2" (owner-session))
      (remove-session (make-session-store) "sid-2")
      (ng (fetch-session (make-session-store) "sid-2"))
      (ok (zerop (session-count))))))

(deftest a-new-secret-ends-every-session
  (exec "DELETE FROM sessions")
  (with-env (("KOYA_SECRET" "first-secret-long-enough-to-log-in-with"))
    (store-session (make-session-store) "sid-1" (owner-session)))
  (with-env (("KOYA_SECRET" "second-secret-long-enough-to-log-in-with"))
    (ng (fetch-session (make-session-store) "sid-1") "a session made under another secret is no session"))
  (with-env (("KOYA_SECRET" "first-secret-long-enough-to-log-in-with"))
    (ok (fetch-session (make-session-store) "sid-1") "and the secret alone decides it")))

(deftest sessions-end-all-but-one
  (exec "DELETE FROM sessions")
  (with-env (("KOYA_SECRET" "first-secret-long-enough-to-log-in-with"))
    (dolist (sid '("sid-1" "sid-2" "sid-3"))
      (store-session (make-session-store) sid (owner-session)))
    (delete-sessions :except "sid-2")
    (ok (fetch-session (make-session-store) "sid-2") "the one kept")
    (ng (fetch-session (make-session-store) "sid-1"))
    (ng (fetch-session (make-session-store) "sid-3"))
    (delete-sessions)
    (ok (zerop (session-count)) "and with none kept, every one")))

(deftest a-session-ended-during-a-request-stays-ended
  (exec "DELETE FROM sessions")
  (with-env (("KOYA_SECRET" "first-secret-long-enough-to-log-in-with"))
    (store-session (make-session-store) "sid-1" (owner-session))
    (let ((session (fetch-session (make-session-store) "sid-1")))
      (delete-sessions)
      (store-session (make-session-store) "sid-1" session)
      (ng (fetch-session (make-session-store) "sid-1")
          "writing back what the request read does not bring it back"))
    (testing "while a login moves what was read to a new id"
      (store-session (make-session-store) "sid-2" (owner-session))
      (let ((session (fetch-session (make-session-store) "sid-2")))
        (remove-session (make-session-store) "sid-2")
        (store-session (make-session-store) "sid-3" session)
        (ok (fetch-session (make-session-store) "sid-3"))))))

(deftest a-change-of-kind-makes-the-model-anew
  (create-space "catalog")
  (flet ((deploy-kind (kind)
           (replace-schema "catalog" (make-schema :models (list (make-model "item" kind (list (make-field :title :text)) :history t)))))
         (contents () (fetch "SELECT id FROM contents WHERE space = ?" "catalog"))
         (revisions () (col (fetch-one "SELECT COUNT(*) AS n FROM content_revisions r JOIN contents c ON c.id = r.content_id WHERE c.space = ?" "catalog") "n")))
    (deploy-kind :list)
    (create "catalog" (find-model "catalog" "item") (list :title "One") :publish t)
    (create "catalog" (find-model "catalog" "item") (list :title "Two"))
    (ok (= (revisions) 2))
    (let ((changes (deploy-kind :object)))
      (ok (equal (mapcar (lambda (c) (getf c :op)) changes) '(:change-kind)))
      (ok (null (contents)) "a list turned into an object keeps none of its contents")
      (ok (zerop (revisions)) "nor their history"))
    (ok (create "catalog" (find-model "catalog" "item") (list :title "Only"))
        "and takes its one content as a model made new")
    (deploy-kind :list)
    (ok (null (contents)) "an object turned into a list starts empty too")
    (delete-space "catalog")))

(deftest a-deploy-carries-the-inquiries-with-it
  (create-space "inbox")
  (with-two-factor
  (flet ((contact (name kind fields &rest options)
           (make-schema :models (list (apply #'make-model name kind fields options))))
         (receive (model status data)
           (insert-inquiry (make-inquiry :id (new-id) :space "inbox" :model model :status status :data data
                                         :created-at "2026-12-23T00:00:00.000Z" :updated-at "2026-12-23T00:00:00.000Z")))
         (inquiries (model) (model-inquiries "inbox" model)))
    (replace-schema "inbox" (contact "contact" :inquiry (list (make-field :email :text) (make-field :note :text))
                                     :statuses '("New" "Done")))
    (receive "contact" "New" (list :email "a@example.com" :note "Hello"))
    (receive "contact" "Done" (list :email "b@example.com"))
    (replace-schema "inbox" (contact "message" :inquiry (list (make-field :address :text :was :email))
                                     :was 'contact :statuses '("New" ("Closed" :was "Done"))))
    (let ((moved (inquiries "message")))
      (ok (= (length moved) 2) "a renamed model keeps its inquiries")
      (ok (equal (sort (mapcar #'inquiry-status moved) #'string<) '("Closed" "New"))
          "a renamed status moves its inquiries to the new name")
      (ok (find "a@example.com" moved :key (lambda (i) (access (inquiry-data i) :address)) :test #'equal)
          "a renamed field moves its values")
      (ok (every (lambda (i) (null (access (inquiry-data i) :note))) moved)
          "and a removed field takes its values with it"))
    (replace-schema "inbox" (contact "message" :list (list (make-field :address :text))))
    (ok (null (inquiries "message")) "a model made anew keeps none of them")
    (replace-schema "inbox" (contact "message" :inquiry (list (make-field :address :text)) :statuses '("New")))
    (receive "message" "New" '())
    (replace-schema "inbox" (make-schema))
    (ok (null (fetch "SELECT id FROM inquiries WHERE space = ?" "inbox")) "and a removed model none")
    (delete-space "inbox"))))

(deftest a-rename-carries-the-content-with-it
  (create-space "magazine")
  (replace-schema "magazine"
               (make-schema :models (list (make-model "post" :list (list (make-field :title :text)
                                                                        (make-field :lede :text))
                                                      :history t))))
  (let ((published (create "magazine" (find-model "magazine" "post") (list :title "One" :lede "First words") :publish t))
        (drafted (create "magazine" (find-model "magazine" "post") (list :title "Two" :lede "Later words"))))
    (let ((changes (replace-schema "magazine"
                                (make-schema :models (list (make-model "article" :list
                                                                       (list (make-field :title :text)
                                                                             (make-field :subtitle :text :was :lede))
                                                                       :was 'post :history t))))))
      (ok (equal (mapcar (lambda (c) (getf c :op)) changes) '(:rename-model :rename-field)))
      (ng (destructive-changes-p changes) "a rename loses nothing, so it needs no force"))
    (ok (equal (mapcar #'model-name (schema-models (load-schema "magazine"))) '("article")))
    (testing "the published data moved with the model and the field"
      (let ((content (stored-content "magazine" (content-id published))))
        (ok (string= (content-model content) "article"))
        (ok (string= (access (content-published content) :subtitle) "First words"))
        (ng (access (content-published content) :lede) "the orphaned key is gone")
        (ok (string= (access (content-published content) :title) "One") "the rest is untouched")
        (ok (string= (jget (parse-json (fetch-text "magazine" (content-id published))) "subtitle") "First words")
            "and its text is found under the new name")))
    (testing "so did the draft"
      (let ((content (stored-content "magazine" (content-id drafted))))
        (ok (string= (content-model content) "article"))
        (ok (string= (access (content-draft content) :subtitle) "Later words"))
        (ok (string= (jget (parse-json (fetch-text "magazine" (content-id drafted) "draft_text")) "subtitle") "Later words")
            "and its text")))
    (testing "and the history, so an old version still restores into the field"
      (let ((data (revision-data (first (list-revisions "magazine" (content-id published))))))
        (ok (string= (access data :subtitle) "First words"))
        (ng (access data :lede))))
    (testing "the stored schema keeps the shape, not the rename"
      (ok (null (search "\"was\"" (to-json (schema->jobject (load-schema "magazine"))))))
      (ok (null (replace-schema "magazine"
                             (make-schema :models (list (make-model "article" :list
                                                                    (list (make-field :title :text)
                                                                          (make-field :subtitle :text :was :lede))
                                                                    :was 'post :history t)))))
          "deploying the same source again changes nothing"))))

(deftest a-removed-field-takes-its-values-with-it
  (create-space "trimmed")
  (replace-schema "trimmed"
               (make-schema :models (list (make-model "post" :list (list (make-field :title :text)
                                                                        (make-field :summary :text)
                                                                        (make-field :rank :text))
                                                      :history t))))
  (let* ((content (create "trimmed" (find-model "trimmed" "post")
                          (list :title "One" :summary "Short" :rank "high") :publish t))
         (id (content-id content)))
    (update-draft "trimmed" (find-model "trimmed" "post") id (list :title "One, again"))
    (let ((changes (replace-schema "trimmed"
                                (make-schema :models (list (make-model "post" :list
                                                                       (list (make-field :title :text)
                                                                             (make-field :rank :number))
                                                                       :history t))))))
      (ok (equal (mapcar (lambda (c) (getf c :op)) changes) '(:remove-field :change-field-type))))
    (testing "the published data loses the removed field and the retyped one"
      (let ((published (content-published (stored-content "trimmed" id))))
        (ng (nth-value 1 (access published :summary)))
        (ng (nth-value 1 (access published :rank)))
        (ok (string= (access published :title) "One") "the rest is untouched")))
    (testing "so does the draft"
      (let ((draft (content-draft (stored-content "trimmed" id))))
        (ng (nth-value 1 (access draft :summary)))
        (ng (nth-value 1 (access draft :rank)))
        (ok (string= (access draft :title) "One, again"))))
    (testing "and the history"
      (ok (= (length (list-revisions "trimmed" id)) 2))
      (dolist (revision (list-revisions "trimmed" id))
        (ng (nth-value 1 (access (revision-data revision) :summary)))
        (ng (nth-value 1 (access (revision-data revision) :rank)))))
    (testing "so a write of one field and a publish of the draft are checked against the model alone"
      (ok (update-draft "trimmed" (find-model "trimmed" "post") id (list :rank 1)))
      (ok (publish "trimmed" (find-model "trimmed" "post") id)))
    (testing "a field added again under the old name starts empty"
      (replace-schema "trimmed"
                   (make-schema :models (list (make-model "post" :list
                                                          (list (make-field :title :text)
                                                                (make-field :rank :number)
                                                                (make-field :summary :text))))))
      (ng (nth-value 1 (access (content-published (stored-content "trimmed" id)) :summary)))))
  (delete-space "trimmed"))

(deftest a-reference-pointed-at-another-model-takes-its-values-with-it
  (create-space "pointed")
  (flet ((deploy (target)
           (replace-schema "pointed"
                           (make-schema :models (list (make-model "tag" :list (list (make-field :name :text)))
                                                      (make-model "cat" :list (list (make-field :name :text)))
                                                      (make-model "post" :list
                                                                  (list (make-field :title :text)
                                                                        (make-field :tag :reference :model target))))))))
    (deploy "tag")
    (let* ((tag (content-id (create "pointed" (find-model "pointed" "tag") (list :name "Lisp") :publish t)))
           (post (content-id (create "pointed" (find-model "pointed" "post")
                                     (list :title "One" :tag tag) :publish t))))
      (ok (equal (mapcar (lambda (c) (getf c :op)) (deploy "cat")) '(:change-field-type)))
      (testing "the post no longer names the tag"
        (let ((published (content-published (stored-content "pointed" post))))
          (ng (nth-value 1 (access published :tag)))
          (ok (string= (access published :title) "One") "the rest is untouched")))
      (testing "so the tag is deleted with nothing left pointing at it"
        (ok (destroy "pointed" (find-model "pointed" "tag") tag))
        (ng (stored-content "pointed" tag)))))
  (delete-space "pointed"))

(deftest stored-values-of-fields-that-are-gone-are-dropped
  (migrated-to 11)
  (create-space "leftover")
  (exec "INSERT INTO models (space, name, kind, definition, position) VALUES (?, ?, ?, ?, ?)"
        "leftover" "post" "list"
        "{\"name\":\"post\",\"kind\":\"list\",\"fields\":[{\"name\":\"title\",\"type\":\"text\"},{\"name\":\"flag\",\"type\":\"boolean\"}]}"
        0)
  (exec "INSERT INTO contents (id, space, model, status, published, draft, created_at, updated_at)
         VALUES ('kept', 'leftover', 'post', 'published+draft',
                 '{\"title\":\"Live\",\"flag\":false,\"gone\":\"x\"}', '{\"title\":\"Next\",\"gone\":[1]}',
                 '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z')")
  (exec "INSERT INTO content_revisions (content_id, event, data, created_at)
         VALUES ('kept', 'publish', '{\"title\":\"Old\",\"gone\":{\"a\":1}}', '2026-01-01T00:00:00.000Z')")
  (ok (equal (migrate) '(12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27)))
  (let ((content (stored-content "leftover" "kept")))
    (ng (nth-value 1 (access (content-published content) :gone)))
    (ng (nth-value 1 (access (content-draft content) :gone)))
    (ok (string= (access (content-published content) :title) "Live") "a declared field is kept")
    (ok (eq (access (content-published content) :flag) nil) "as the value it was")
    (ok (nth-value 1 (access (content-published content) :flag)))
    (ok (string= (access (content-draft content) :title) "Next")))
  (let ((data (revision-data (first (list-revisions "leftover" "kept")))))
    (ng (nth-value 1 (access data :gone)) "the history loses it too")
    (ok (string= (access data :title) "Old")))
  (migrated-fully))

(defun text-fits-p (data text)
  (if (null data)
      (null text)
      (and text (same-json (parse-json text) (data->jobject (data-text (jvalue->data (parse-json data) :intern t)))))))

(defun texts-fit-p (space)
  (every (lambda (row)
           (and (text-fits-p (col row "published") (col row "published_text"))
                (text-fits-p (col row "draft") (col row "draft_text"))))
         (fetch "SELECT published, draft, published_text, draft_text FROM contents WHERE space = ?" space)))

(deftest the-text-of-each-content-is-kept-beside-it
  (create-space "texts")
  (flet ((deploy (&rest fields)
           (replace-schema "texts" (make-schema :models (list (make-model "post" :list fields)))))
         (post () (find-model "texts" "post")))
    (deploy (make-field :title :text) (make-field :body :richtext) (make-field :count :number))
    (let ((draft (content-id (create "texts" (post) (list :title "Draft" :body "<p>a <b>draft</b></p>"))))
          (live (content-id (create "texts" (post) (list :title "Live" :body "<p>live</p>") :publish t)))
          (numbers (content-id (create "texts" (post) (list :count 3)))))
      (ok (texts-fit-p "texts") "a content made, as a draft or published")
      (ok (string= (col (fetch-one "SELECT draft_text FROM contents WHERE id = ?" numbers) "draft_text") "{}")
          "data without strings has an empty text, so a draft is never read through to the published one")
      (ok (null (col (fetch-one "SELECT published_text FROM contents WHERE id = ?" draft) "published_text"))
          "and no data has no text")
      (update-draft "texts" (post) live (list :title "Live, edited"))
      (ok (texts-fit-p "texts") "a draft saved")
      (publish "texts" (post) live :data (list :title "Live, edited" :body "<p>again</p>"))
      (ok (texts-fit-p "texts") "published")
      (update-draft "texts" (post) live (list :title "Next"))
      (discard "texts" (post) live)
      (ok (texts-fit-p "texts") "a draft discarded")
      (unpublish "texts" (post) live)
      (ok (texts-fit-p "texts") "unpublished")
      (deploy (make-field :headline :text :was :title) (make-field :body :richtext) (make-field :count :number))
      (ok (texts-fit-p "texts") "a field renamed by a deploy")
      (deploy (make-field :headline :text) (make-field :count :number))
      (ok (texts-fit-p "texts") "a field dropped")
      (deploy (make-field :headline :richtext) (make-field :count :number))
      (ok (texts-fit-p "texts") "a field whose type changed")
      (ok (null (gethash "headline" (parse-json (col (fetch-one "SELECT draft_text FROM contents WHERE id = ?" live)
                                                         "draft_text"))))
          "takes its old text with it")))
  (delete-space "texts"))

(deftest a-content-stored-before-its-text-gets-one
  (migrated-to 13)
  (create-space "older")
  (exec "INSERT INTO models (space, name, kind, definition, position) VALUES (?, ?, ?, ?, ?)"
        "older" "post" "list"
        "{\"name\":\"post\",\"kind\":\"list\",\"fields\":[{\"name\":\"body\",\"type\":\"richtext\"},{\"name\":\"n\",\"type\":\"number\"}]}"
        0)
  (flet ((row (id status published draft)
           (exec "INSERT INTO contents (id, space, model, status, published, draft, created_at, updated_at)
                  VALUES (?, 'older', 'post', ?, ?, ?, '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z')"
                 id status published draft)))
    (row "drafted" "draft" nil "{\"body\":\"<p>new &amp; <b>bold</b></p>\"}")
    (row "live" "published" "{\"body\":\"<p>live</p>\"}" nil)
    (row "both" "published+draft" "{\"body\":\"<p>old</p>\"}" "{\"body\":\"<p>new</p>\"}")
    (row "bare" "draft" nil "{\"n\":1}"))
  (ok (equal (migrate) '(14 15 16 17 18 19 20 21 22 23 24 25 26 27)))
  (ok (texts-fit-p "older") "every content gets the text of its data")
  (ok (string= (col (fetch-one "SELECT draft_text FROM contents WHERE id = 'drafted'") "draft_text")
               "{\"body\":\"new & bold\"}"))
  (ok (string= (col (fetch-one "SELECT draft_text FROM contents WHERE id = 'bare'") "draft_text") "{}"))
  (migrated-fully))

(deftest a-deploy-leaves-a-record
  (create-space "logged")
  (replace-schema "logged"
               (make-schema :models (list (make-model "post" :list (list (make-field :title :text)
                                                                         (make-field :lede :text)))))
               :by "key:ci")
  (sleep 0.01)
  (replace-schema "logged"
               (make-schema :models (list (make-model "post" :list (list (make-field :title :text :required t))))))
  (let ((deploys (list-deploys "logged")))
    (ok (= (count-deploys "logged") 2))
    (ok (= (length deploys) 2))

    (let ((first-deploy (find 3 deploys :key #'deploy-change-count))
          (second-deploy (find 2 deploys :key #'deploy-change-count)))
      (ok (= (deploy-change-count first-deploy) 3) "a model and the fields in it")
      (ok (string= (deploy-by first-deploy) "key:ci")
          "stored as what the server knew, not as the words a page shows")
      (ng (deploy-destructive first-deploy))
      (ok (equal (mapcar #'change-op (deploy-changes first-deploy)) '("add_model" "add_field" "add_field")))
      (ok (deploy-destructive second-deploy) "removing a field takes its values")
      (ok (string= (deploy-by second-deploy) "") "a deploy with nobody named says so by saying nothing")
      (ok (string= (deploy-via first-deploy) "") "a deploy says nothing of how it came when it was only a deploy")
      (ok (search "options tightened (required none -> true)"
                  (change-description (find "change_field_options" (deploy-changes second-deploy)
                                            :key #'change-op :test #'equal)))
          "the log says which option moved and where to, not only that one did")))
  (testing "a deploy that came from something else says what"
    (create-space "copied")
    (replace-schema "copied" (make-schema :models (list (make-model "post" :list (list (make-field :title :text)))))
                    :by "owner" :via "duplicate:logged")
    (ok (string= (deploy-via (first (list-deploys "copied"))) "duplicate:logged"))
    (delete-space "copied"))
  (testing "a deploy that changed nothing is not an event"
    (replace-schema "logged"
                 (make-schema :models (list (make-model "post" :list (list (make-field :title :text :required t))))))
    (ok (= (count-deploys "logged") 2)))
  (testing "the log keeps the newest 100 deploys of a space"
    (sleep 0.01)
    (dotimes (i 100)
      (replace-schema "logged"
                   (make-schema :models (list (make-model "post" :list (list (make-field :title :text :required (evenp i))))))))
    (ok (= (count-deploys "logged") 100))
    (ok (notany (lambda (deploy) (equal (deploy-by deploy) "key:ci")) (list-deploys "logged" :limit 100))
        "and the oldest goes first"))
  (testing "the log goes with the space"
    (delete-space "logged")
    (ok (= (count-deploys "logged") 0))))

(deftest existing-contents-start-their-history
  (connect-db ":memory:")
  (let ((koya-server/infra/db/migrations::*migrations*
          (remove 9 koya-server/infra/db/migrations::*migrations* :key #'car :test #'<=)))
    (migrate))
  (exec "INSERT INTO spaces (name, webhook_secret, created_at) VALUES ('old', 's', '2026-01-01T00:00:00.000Z')")
  (exec "INSERT INTO models (space, name, kind, definition) VALUES ('old', 'post', 'list', '{\"fields\":[{\"name\":\"title\",\"type\":\"text\"}]}')")
  (exec "INSERT INTO contents (id, space, model, status, published, draft, created_at, updated_at, published_at, revised_at)
         VALUES ('both', 'old', 'post', 'published+draft', '{\"title\":\"Live\"}', '{\"title\":\"Next\"}',
                 '2026-01-01T00:00:00.000Z', '2026-03-01T00:00:00.000Z', '2026-01-02T00:00:00.000Z', '2026-02-01T00:00:00.000Z'),
                ('draft', 'old', 'post', 'draft', NULL, '{\"title\":\"Only\"}',
                 '2026-01-01T00:00:00.000Z', '2026-01-05T00:00:00.000Z', NULL, NULL)")
  (migrate)
  (let ((both (list-revisions "old" "both")))
    (ok (equal (mapcar #'revision-event both) '("draft" "publish")) "the draft sits on top of the published data")
    (ok (string= (access (revision-data (second both)) :title) "Live"))
    (ok (string= (revision-created-at (second both)) "2026-02-01T00:00:00.000Z") "published when it was last revised")
    (ok (string= (revision-created-at (first both)) "2026-03-01T00:00:00.000Z")))
  (ok (equal (mapcar #'revision-event (list-revisions "old" "draft")) '("draft")))
  (migrated-fully))

(deftest content-ids-belong-to-their-space
  (migrated-to 12)
  (exec "INSERT INTO spaces (name, webhook_secret, created_at) VALUES ('one', 's', '2026-01-01T00:00:00.000Z')")
  (exec "INSERT INTO models (space, name, kind, definition) VALUES ('one', 'post', 'list', '{\"name\":\"post\",\"kind\":\"list\",\"fields\":[{\"name\":\"title\",\"type\":\"text\"}]}')")
  (exec "INSERT INTO contents (id, space, model, status, published, created_at, updated_at, published_at, revised_at)
         VALUES ('about', 'one', 'post', 'published', '{\"title\":\"One\"}',
                 '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z')")
  (exec "INSERT INTO content_revisions (content_id, event, data, created_at)
         VALUES ('about', 'publish', '{\"title\":\"One\"}', '2026-01-01T00:00:00.000Z')")
  (ok (equal (migrate) '(13 14 15 16 17 18 19 20 21 22 23 24 25 26 27)))
  (testing "what was stored moves into its space, history and all"
    (ok (string= (access (content-published (stored-content "one" "about")) :title) "One"))
    (ok (equal (mapcar #'revision-event (list-revisions "one" "about")) '("publish"))))
  (testing "another space may hold a content of the same id"
    (create-space "two")
    (replace-schema "two" (make-schema :models (list (make-model "post" :list (list (make-field :title :text))))))
    (exec "INSERT INTO contents (id, space, model, status, published, created_at, updated_at, published_at, revised_at)
           VALUES ('about', 'two', 'post', 'published', '{\"title\":\"Two\"}',
                   '2026-01-02T00:00:00.000Z', '2026-01-02T00:00:00.000Z', '2026-01-02T00:00:00.000Z', '2026-01-02T00:00:00.000Z')")
    (exec "INSERT INTO content_revisions (space, content_id, event, data, created_at)
           VALUES ('two', 'about', 'publish', '{\"title\":\"Two\"}', '2026-01-02T00:00:00.000Z')")
    (ok (string= (access (content-published (stored-content "two" "about")) :title) "Two"))
    (ok (string= (access (content-published (stored-content "one" "about")) :title) "One") "and neither touches the other")
    (ok (= (count-revisions "two" "about") 1))
    (ok (= (count-revisions "one" "about") 1))
    (destroy "two" (find-model "two" "post") "about")
    (ng (stored-content "two" "about"))
    (ok (stored-content "one" "about") "deleting one leaves the other")
    (ok (= (count-revisions "one" "about") 1) "with its history"))
  (testing "within a space an id is still one content"
    (ok (search "UNIQUE constraint failed: contents.space, contents.id"
                (handler-case (progn (exec "INSERT INTO contents (id, space, model, status, draft, created_at, updated_at)
                                            VALUES ('about', 'one', 'post', 'draft', '{\"title\":\"Again\"}',
                                                    '2026-01-03T00:00:00.000Z', '2026-01-03T00:00:00.000Z')")
                                     "")
                  (error (e) (princ-to-string e))))
        "a second content of the same id is refused by the key")
    (ok (string= (access (content-published (stored-content "one" "about")) :title) "One") "and the first is kept"))
  (migrated-fully))

(deftest a-rolled-back-deploy-leaves-nothing
  (create-space "rolled")
  (replace-schema "rolled" (schema-a))
  (ok (= (count-deploys "rolled") 1))
  (handler-case
      (with-db-transaction
        (replace-schema "rolled" (schema-b))
        (ok (model-field (find-model "rolled" "blog") "eventAt") "inside, the new schema is read")
        (error "abandoned"))
    (error () nil))
  (ng (model-field (find-model "rolled" "blog") "eventAt") "the schema read inside is not kept")
  (ok (find-model "rolled" "about"))
  (ok (= (count-deploys "rolled") 1) "and the deploy is not in the log")
  (delete-space "rolled"))

(deftest a-session-row-holds-what-it-was-last-given
  (exec "DELETE FROM sessions")
  (with-env (("KOYA_SECRET" "first-secret-long-enough-to-log-in-with"))
    (let ((session (owner-session)))
      (store-session (make-session-store) "sid-3" session)
      (testing "a changed one is written"
        (setf (gethash "toast" session) "saved")
        (store-session (make-session-store) "sid-3" session)
        (ok (string= (access (fetch-session (make-session-store) "sid-3") :toast) "saved"))
        (ok (= (session-count) 1) "in the same row"))
      (testing "a row that cannot be read is no session"
        (exec "UPDATE sessions SET data = ?" "{not json")
        (ng (fetch-session (make-session-store) "sid-3"))))))

(defun seo-schema (&rest seo-fields)
  (make-schema :custom-fields (list (make-custom-field "seo" seo-fields))
               :models (list (make-model "post" :list (list (make-field :title :text)
                                                          (make-field :meta :custom :custom-field "seo"))
                                         :history t))))

(deftest custom-fields-are-kept-with-the-space
  (create-space "kept")
  (replace-schema "kept" (seo-schema (make-field :title :text) (make-field :image :media)))
  (let ((schema (load-schema "kept")))
    (ok (equal (mapcar #'custom-field-name (schema-custom-fields schema)) '("seo")))
    (ok (equal (mapcar #'field-name (field-fields (model-field (find-model "kept" "post") "meta"))) '("title" "image"))
        "and a model read back has them in its custom field"))
  (replace-schema "kept" (make-schema :models (list (make-model "post" :list (list (make-field :title :text))))))
  (ok (null (schema-custom-fields (load-schema "kept"))) "and a deploy without them drops them")
  (delete-space "kept"))

(deftest a-field-removed-from-a-custom-field-takes-its-values-with-it
  (create-space "inner")
  (replace-schema "inner" (seo-schema (make-field :title :text) (make-field :note :text)))
  (let* ((content (create "inner" (find-model "inner" "post")
                          (list :title "Post" :meta (list :title "Searchable" :note "Gone soon")) :publish t))
         (id (content-id content)))
    (ok (string= (accesses (data-text (content-published content)) :meta :title) "Searchable")
        "the text of a custom field is kept with the rest, field by field")
    (let ((changes (replace-schema "inner" (seo-schema (make-field :title :text)))))
      (ok (member :remove-field (mapcar (lambda (c) (getf c :op)) changes))))
    (let ((meta (access (content-published (stored-content "inner" id)) :meta)))
      (ng (nth-value 1 (access meta :note)) "the value inside is gone")
      (ok (string= (access meta :title) "Searchable") "and the rest stays"))
    (ok (null (search "Gone soon" (fetch-text "inner" id))) "and so is its text")
    (ok (= (length (list-revisions "inner" id)) 1))
    (dolist (revision (list-revisions "inner" id))
      (ng (nth-value 1 (access (access (revision-data revision) :meta) :note)) "and the history's")))
  (delete-space "inner"))

(defun fetch-text (space id &optional (column "published_text"))
  (col (first (fetch (format nil "SELECT ~a FROM contents WHERE space = ? AND id = ?" column) space id)) column))

(defun blocks-schema (&rest heading-fields)
  (make-schema :custom-fields (list (make-custom-field "heading" heading-fields)
                                    (make-custom-field "quote" (list (make-field :text :text) (make-field :note :text))))
               :models (list (make-model "post" :list (list (make-field :title :text)
                                                          (make-field :blocks :repeater :custom-fields '(heading quote)))
                                         :history t))))

(deftest a-field-removed-from-a-row-kind-leaves-the-other-rows
  (create-space "rows")
  (replace-schema "rows" (blocks-schema (make-field :text :text) (make-field :note :text)))
  (let* ((content (create "rows" (find-model "rows" "post")
                          (list :title "P" :blocks (vector (list :field-id "heading" :text "Head" :note "Gone")
                                                                (list :field-id "quote" :text "Quoted" :note "Kept")))
                          :publish t))
         (id (content-id content)))
    (replace-schema "rows" (blocks-schema (make-field :text :text)))
    (let ((rows (access (content-published (stored-content "rows" id)) :blocks)))
      (ng (nth-value 1 (access (aref rows 0) :note)) "the field goes from the rows of its custom field")
      (ok (string= (access (aref rows 1) :note) "Kept") "and stays in rows of another")
      (ok (string= (access (aref rows 0) :text) "Head")))
    (ng (search "Gone" (fetch-text "rows" id)) "its text goes too")
    (ok (search "Quoted" (fetch-text "rows" id)) "the text of every row is kept")
    (ok (= (length (list-revisions "rows" id)) 1))
    (dolist (revision (list-revisions "rows" id))
      (ng (nth-value 1 (access (aref (access (revision-data revision) :blocks) 0) :note)) "and the history's")))
  (delete-space "rows"))

(deftest a-custom-field-taken-out-of-a-repeater-takes-its-rows-out-of-the-history
  (create-space "kinds")
  (flet ((kinds-schema (&rest kinds)
           (make-schema :custom-fields (list (make-custom-field "heading" (list (make-field :text :text)))
                                             (make-custom-field "quote" (list (make-field :text :text))))
                        :models (list (make-model "post" :list (list (make-field :blocks :repeater :custom-fields kinds))
                                                  :history t)))))
    (replace-schema "kinds" (kinds-schema 'heading 'quote))
    (let ((id (content-id (create "kinds" (find-model "kinds" "post")
                                  (list :blocks (vector (list :field-id "heading" :text "Head")
                                                            (list :field-id "quote" :text "Quoted")))
                                  :publish t))))
      (publish "kinds" (find-model "kinds" "post") id
               :data (list :blocks (vector (list :field-id "quote" :text "Quoted"))))
      (update-draft "kinds" (find-model "kinds" "post") id
                    (list :blocks (vector (list :field-id "heading" :text "Next"))))
      (replace-schema "kinds" (kinds-schema 'quote))
      (ok (data-equal (access (content-draft (stored-content "kinds" id)) :blocks)
                      (vector (list :field-id "heading" :text "Next")))
          "a draft is left as it is: a deploy refuses a schema its contents do not fit before this")
      (let ((history (list-revisions "kinds" id)))
        (ok (= (length history) 3) "every version stays")
        (ok (equal (mapcar (lambda (revision) (map 'list (lambda (row) (access row :field-id)) (access (revision-data revision) :blocks)))
                           history)
                   '(() ("quote") ("quote")))
            "holding only the rows of the custom fields the repeater still has"))
      (ok (data-equal (access (content-published (stored-content "kinds" id)) :blocks)
                      (vector (list :field-id "quote" :text "Quoted")))
          "and the content as it was")))
  (delete-space "kinds"))

(defun slugs-fit-p (space)
  (every (lambda (row)
           (flet ((fits (data column)
                    (equal (col row column)
                           (let ((value (and data (jget (parse-json data) "slug"))))
                             (and (stringp value) (plusp (length value)) value)))))
             (and (fits (col row "published") "published_slug")
                  (fits (col row "draft") "draft_slug"))))
         (fetch "SELECT published, draft, published_slug, draft_slug FROM contents WHERE space = ?" space)))

(deftest the-slug-of-each-content-is-kept-beside-it
  (create-space "slugs")
  (flet ((deploy (&rest fields)
           (replace-schema "slugs" (make-schema :models (list (make-model "post" :list fields)))))
         (post () (find-model "slugs" "post"))
         (slugs (id) (let ((row (fetch-one "SELECT published_slug, draft_slug FROM contents WHERE id = ?" id)))
                       (list (col row "published_slug") (col row "draft_slug")))))
    (deploy (make-field :title :text) (make-field :slug :slug))
    (let ((draft (content-id (create "slugs" (post) (list :title "Draft" :slug "draft"))))
          (live (content-id (create "slugs" (post) (list :title "Live" :slug "live") :publish t)))
          (bare (content-id (create "slugs" (post) (list :title "Bare")))))
      (ok (slugs-fit-p "slugs") "a content made, as a draft or published")
      (ok (equal (slugs bare) '(nil nil)) "a content without a slug has none")
      (update-draft "slugs" (post) live (list :slug "live-next"))
      (ok (equal (slugs live) '("live" "live-next")) "a draft saved keeps the published slug beside the new one")
      (publish "slugs" (post) live)
      (ok (equal (slugs live) '("live-next" nil)) "published")
      (update-draft "slugs" (post) live (list :slug "again"))
      (discard "slugs" (post) live)
      (ok (slugs-fit-p "slugs") "a draft discarded")
      (unpublish "slugs" (post) live)
      (ok (equal (slugs live) '(nil "live-next")) "unpublished")
      (publish "slugs" (post) draft)
      (deploy (make-field :title :text) (make-field :path :slug :was :slug))
      (ok (equal (slugs draft) '("draft" nil)) "a slug field renamed keeps its slugs")
      (deploy (make-field :title :text) (make-field :path :slug) (make-field :note :text))
      (ok (equal (slugs draft) '("draft" nil)) "and a deploy that leaves the slug field alone keeps them too")
      (deploy (make-field :title :text) (make-field :note :text))
      (ok (equal (slugs draft) '(nil nil)) "a slug field removed takes them")
      (deploy (make-field :title :text) (make-field :slug :slug))
      (ok (equal (slugs draft) '(nil nil)) "and one added has none yet")))
  (delete-space "slugs"))

(deftest a-slug-stored-before-becomes-a-key
  (migrated-to 15)
  (create-space "older")
  (flet ((model (name definition)
           (exec "INSERT INTO models (space, name, kind, definition, position) VALUES ('older', ?, 'list', ?, 0)"
                 name definition))
         (row (id model published draft)
           (exec "INSERT INTO contents (id, space, model, status, published, draft, created_at, updated_at)
                  VALUES (?, 'older', ?, ?, ?, ?, '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z')"
                 id model (if published (if draft "published+draft" "published") "draft") published draft)))
    (model "post" "{\"name\":\"post\",\"kind\":\"list\",\"fields\":[{\"name\":\"title\",\"type\":\"text\"},{\"from\":\"title\",\"name\":\"slug\",\"type\":\"slug\",\"unique\":true}]}")
    (model "page" "{\"name\":\"page\",\"kind\":\"list\",\"fields\":[{\"from\":\"title\",\"name\":\"slug\",\"type\":\"slug\"},{\"name\":\"title\",\"type\":\"text\"}]}")
    (model "twin" "{\"name\":\"twin\",\"kind\":\"list\",\"fields\":[{\"name\":\"title\",\"type\":\"text\"},{\"from\":\"title\",\"name\":\"a\",\"type\":\"slug\"},{\"from\":\"title\",\"name\":\"b\",\"type\":\"slug\"}]}")
    (row "one" "post" "{\"title\":\"One\",\"slug\":\"one\"}" "{\"title\":\"One\",\"slug\":\"one-next\"}")
    (row "first" "page" "{\"slug\":\"same\"}" nil)
    (row "second" "page" nil "{\"slug\":\"same\"}")
    (row "only" "page" "{\"slug\":\"only\"}" nil)
    (row "pair" "twin" "{\"a\":\"x\",\"b\":\"y\"}" nil))
  (ok (equal (migrate) '(16 17 18 19 20 21 22 23 24 25 26 27)))
  (testing "the schema loses what a slug no longer takes, and is read"
    (dolist (row (fetch "SELECT definition FROM models WHERE space = 'older'"))
      (ng (search "\"from\"" (col row "definition")))
      (ng (search "\"unique\"" (col row "definition"))))
    (ok (load-schema "older")))
  (testing "each content's slug is kept beside it"
    (let ((row (fetch-one "SELECT published_slug, draft_slug FROM contents WHERE id = 'one'")))
      (ok (string= (col row "published_slug") "one"))
      (ok (string= (col row "draft_slug") "one-next"))))
  (testing "what the rules now refuse is left as it was"
    (ok (equal (mapcar (lambda (id) (access (content-data-of id) :slug)) '("first" "second")) '("same" "same"))
        "two contents that share a slug keep it")
    (ok (string= (access (content-data-of "pair") :a) "x") "and a model with two slug fields keeps both"))
  (testing "and finds nothing by slug until it is put right"
    (ok (signals (content-by-slug "older" "page" "same") 'not-found) "a slug two contents hold")
    (ok (signals (delivered-list-content-by-slug "older" (find-model "older" "page") "same" (parse-query nil)) 'not-found)
        "even where one of them holds it only in a draft the delivery API does not show")
    (ok (string= (content-id (content-by-slug "older" "page" "only")) "only") "while one slug held once still finds its content")
    (ok (signals (content-by-slug "older" "twin" "x") 'not-found) "a model with two slug fields")
    (ok (signals (update-draft "older" (find-model "older" "page") "second" (list :title "Changed")) 'validation-error)
        "a content that shares a slug is refused on its next save"))
  (migrated-fully))

(defun content-data-of (id)
  (let ((content (stored-content "older" id)))
    (or (content-published content) (content-draft content))))

(deftest a-null-stored-before-is-taken-away
  (migrated-to 16)
  (create-space "older")
  (exec "INSERT INTO models (space, name, kind, definition, position) VALUES (?, ?, ?, ?, ?)"
        "older" "post" "list"
        "{\"name\":\"post\",\"kind\":\"list\",\"fields\":[{\"name\":\"title\",\"type\":\"text\"},{\"name\":\"body\",\"type\":\"richtext\"}]}"
        0)
  (exec "INSERT INTO contents (id, space, model, status, published, draft, created_at, updated_at)
         VALUES ('nulled', 'older', 'post', 'published+draft', '{\"title\":\"Live\",\"body\":null}', '{\"title\":null,\"body\":\"<p>b</p>\"}',
                 '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z')")
  (exec "INSERT INTO contents (id, space, model, status, published, draft, published_text, created_at, updated_at)
         VALUES ('clean', 'older', 'post', 'published', '{\"title\":\"Clean\",\"card\":{}}', NULL, '{\"title\":\"Clean\"}',
                 '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z')")
  (exec "INSERT INTO contents (id, space, model, status, published, draft, published_text, created_at, updated_at)
         VALUES ('worded', 'older', 'post', 'published', '{\"title\":\"Null checks\",\"card\":{}}', NULL, '{\"title\":\"Null checks\"}',
                 '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z')")
  (exec "INSERT INTO contents (id, space, model, status, published, draft, published_text, created_at, updated_at)
         VALUES ('listed', 'older', 'post', 'published', '{\"title\":\"Listed\",\"card\":{},\"tags\":[null]}', NULL, '{\"title\":\"Listed\"}',
                 '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z')")
  (exec "INSERT INTO content_revisions (space, content_id, event, data, written_by, created_at)
         VALUES ('older', 'nulled', 'draft', '{\"title\":null,\"rows\":[{\"fieldId\":\"h\",\"text\":null}]}', '', '2026-01-01T00:00:00.000Z')")
  (ok (equal (migrate) '(17 18 19 20 21 22 23 24 25 26 27)))
  (let ((content (stored-content "older" "nulled")))
    (ok (string= (content-status content) "published+draft") "the content is as it was")
    (ok (equal (content-published content) '(:title "Live")) "less the nulls of its published data")
    (ok (equal (content-draft content) '(:body "<p>b</p>")) "and of its draft"))
  (ok (data-equal (revision-data (first (list-revisions "older" "nulled"))) (list :rows (vector (list :field-id "h"))))
      "and of its history, inside a row too")
  (ok (texts-fit-p "older") "and its text follows")
  (ok (string= (col (fetch-one "SELECT published FROM contents WHERE id = 'clean'") "published")
               "{\"title\":\"Clean\",\"card\":{}}")
      "a content that holds no null is left as it is written")
  (ok (string= (col (fetch-one "SELECT published FROM contents WHERE id = 'worded'") "published")
               "{\"title\":\"Null checks\",\"card\":{}}")
      "even when its text says null")
  (ok (string= (col (fetch-one "SELECT published FROM contents WHERE id = 'listed'") "published")
               "{\"title\":\"Listed\",\"card\":{},\"tags\":[null]}")
      "and a null in an array, which is not a field without a value, is not taken")
  (migrated-fully))

(deftest a-key-whose-id-or-hash-is-taken-is-not-written
  (create-space "keyed")
  (create-space "other")
  (flet ((key (insert space id hash)
           (funcall insert space (make-key :id id :hash hash :created-at "2024-01-01T00:00:00.000Z"))))
    (dolist (insert (list #'insert-delivery-key #'insert-management-key))
      (ok (key insert "keyed" "01ARZ3NDEKTSV4RRFFQ69G5FA1" "aaaa") "a key is written")
      (ng (key insert "other" "01ARZ3NDEKTSV4RRFFQ69G5FA2" "aaaa") "not one whose hash another key has")
      (ng (key insert "other" "01ARZ3NDEKTSV4RRFFQ69G5FA1" "bbbb") "nor one whose id another key has")))
  (ok (= 2 (col (fetch-one "SELECT (SELECT count(*) FROM delivery_keys) + (SELECT count(*) FROM management_keys) AS n") "n"))
      "and nothing is written for them")
  (delete-space "keyed")
  (delete-space "other"))

(defun open-statements ()
  (length (sqlite::sqlite-handle-statements (dbi:connection-handle koya-server/infra/db/connection:*db*))))

(deftest a-query-leaves-no-statement-open
  (exec "DELETE FROM settings")
  (exec "INSERT INTO settings (key, value, updated_at) VALUES ('kept', '', '')")
  (let ((before (open-statements)))
    (dotimes (i 100)
      (fetch "SELECT key FROM settings WHERE key = ?" "kept")
      (fetch-one "SELECT value FROM settings WHERE key = ?" "kept")
      (exec "UPDATE settings SET value = ? WHERE key = ?" (princ-to-string i) "kept"))
    (ok (<= (open-statements) (+ before 3)) "a statement run again is the one already prepared")
    (dotimes (i 100)
      (apply #'fetch (format nil "SELECT key FROM settings WHERE key IN (~{~*?~^, ~})" (make-list (1+ i))) (make-list (1+ i) :initial-element "kept")))
    (ok (<= (open-statements) (+ before 32)) "statements that differ do not pile up")
    (dotimes (i 100)
      (handler-case (exec "INSERT INTO settings (key, value, updated_at) VALUES ('kept', '', '')")
        (error () nil)))
    (ok (<= (open-statements) (+ before 32)) "nor does a statement that fails")
    (dotimes (i 100)
      (with-db-transaction
        (with-db-transaction
          (exec "UPDATE settings SET value = ? WHERE key = ?" (princ-to-string i) "kept"))))
    (ok (<= (open-statements) (+ before 32)) "nor does a transaction inside another"))
  (ok (equal (col (fetch-one "SELECT value FROM settings WHERE key = ?" "kept") "value") "99")
      "and what was run did its work")
  (exec "DELETE FROM settings"))

(deftest a-transaction-keeps-all-or-nothing
  (flet ((value () (col (fetch-one "SELECT value FROM settings WHERE key = 'kept'") "value"))
         (put (value) (exec "UPDATE settings SET value = ? WHERE key = 'kept'" value)))
    (exec "DELETE FROM settings")
    (exec "INSERT INTO settings (key, value, updated_at) VALUES ('kept', 'before', '')")
    (ng (in-transaction-p))
    (with-db-transaction
      (ok (in-transaction-p) "a transaction knows it is open")
      (put "outer")
      (handler-case (with-db-transaction
                      (ok (in-transaction-p))
                      (put "inner")
                      (error "abandoned"))
        (error () nil))
      (ok (equal (value) "outer") "one inside another undoes only its own part")
      (ok (in-transaction-p) "and leaves the outer one open"))
    (ng (in-transaction-p))
    (ok (equal (value) "outer") "the outer one is kept")
    (handler-case (with-db-transaction
                    (put "lost")
                    (with-db-transaction (put "lost inside"))
                    (error "abandoned"))
      (error () nil))
    (ng (in-transaction-p))
    (ok (equal (value) "outer") "a failed transaction undoes everything in it, what is inside it too")
    (exec "DELETE FROM settings")))

(deftest a-fragment-carries-its-values-in-the-order-of-its-text
  (let ((where (fragment "~a = ~a AND id IN ~a"
                         (json-at (sql "published") "seo" "title") (bound "x") (in-list '("a" "b")))))
    (ok (equal (sql-text where) "json_extract(published, ?) = ? AND id IN (?, ?)")
        "a field name is not written into the text, it is bound as a JSON path")
    (ok (equal (sql-params where) '("$.seo.title" "x" "a" "b"))))
  (let ((either (any-of (list (sql "a = ?" 1) nil (sql "b = ?" 2)))))
    (ok (equal (sql-text either) "(a = ? OR b = ?)") "a condition left out is dropped")
    (ok (equal (sql-params either) '(1 2))))
  (ng (all-of (list nil nil)) "and none at all is no condition")
  (ok (equal (like-pattern "50%_\\") "%50\\%\\_\\\\%") "a LIKE pattern escapes its wildcards and the escape")
  (ok (equal (like-pattern "ab" :prefix t) "ab%"))
  (ok (= (fetch-value (fragment "SELECT ~a" (json-at (bound "{\"seo\":{\"title\":7}}") "seo" "title"))) 7)
      "and SQLite reads the bound path"))
