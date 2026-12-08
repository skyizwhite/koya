(defpackage #:koya-spec/sdk/main
  (:use #:cl #:rove))
(in-package #:koya-spec/sdk/main)

(defparameter +site-api+
  '("DEFMODEL" "DEFCUSTOMFIELD" "DEFWEBHOOKS" "WEBHOOK" "CURRENT-SCHEMA" "CLEAR-SCHEMA" "FIND-MODEL"
    "*BASE-URL*" "*SPACE*" "*DELIVERY-KEY*" "*MANAGEMENT-KEY*" "CONFIGURE"
    "ME" "PLAN" "DEPLOY" "PULL"
    "GET-LIST" "GET-LIST-CONTENT" "GET-LIST-CONTENT-BY-SLUG" "GET-OBJECT"
    "ADMIN-GET-LIST" "ADMIN-GET-LIST-CONTENT" "ADMIN-GET-LIST-CONTENT-BY-SLUG" "ADMIN-CREATE-LIST-CONTENT" "ADMIN-UPDATE-LIST-CONTENT"
    "ADMIN-DELETE-LIST-CONTENT" "ADMIN-PUBLISH-LIST-CONTENT" "ADMIN-UNPUBLISH-LIST-CONTENT"
    "ADMIN-DISCARD-LIST-CONTENT-DRAFT" "ADMIN-LIST-CONTENT-DRAFT-KEY"
    "ADMIN-GET-OBJECT" "ADMIN-UPDATE-OBJECT" "ADMIN-PUBLISH-OBJECT" "ADMIN-UNPUBLISH-OBJECT"
    "ADMIN-DISCARD-OBJECT-DRAFT" "ADMIN-OBJECT-DRAFT-KEY"
    "LIST-MEDIA" "GET-MEDIA" "UPLOAD-MEDIA" "UPDATE-MEDIA" "DELETE-MEDIA"
    "LIST-DELIVERY-KEYS" "CREATE-DELIVERY-KEY" "DELETE-DELIVERY-KEY" "WEBHOOK-SECRET"
    "KOYA-ERROR" "KOYA-ERROR-STATUS" "KOYA-ERROR-CODE" "KOYA-ERROR-MESSAGE" "KOYA-ERROR-DETAILS"
    "KOYA-UNREACHABLE" "KOYA-UNREACHABLE-CAUSE"
    "NOW-ISO" "FORMAT-ISO" "PARSE-ISO"))

(deftest a-site-sees-its-api-and-nothing-else
  (let ((exported '()))
    (do-external-symbols (symbol :koya-sdk)
      (push (symbol-name symbol) exported))
    (ok (null (set-difference +site-api+ exported :test #'string=)) "all of it")
    (ok (null (set-difference exported +site-api+ :test #'string=)) "and nothing else")))

(defparameter +condition-readers+
  '(("KOYA-ERROR" "KOYA-ERROR-STATUS" "KOYA-ERROR-CODE" "KOYA-ERROR-MESSAGE" "KOYA-ERROR-DETAILS")
    ("KOYA-UNREACHABLE" "KOYA-UNREACHABLE-CAUSE")))

(deftest the-api-is-documented-where-a-site-reads-it
  (dolist (name (set-difference +site-api+ (mapcan #'rest (copy-tree +condition-readers+)) :test #'string=))
    (let ((symbol (find-symbol name :koya-sdk)))
      (ok (or (documentation symbol 'function)
              (documentation symbol 'variable)
              (documentation symbol 'type))
          name)))
  (testing "a condition's readers are named where the condition is"
    (loop :for (condition . readers) :in +condition-readers+
          :for documentation := (documentation (find-symbol condition :koya-sdk) 'type)
          :do (dolist (name readers)
                (ok (search name documentation) name)))))
