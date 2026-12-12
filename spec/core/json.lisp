(defpackage #:koya-spec/core/json
  (:use #:cl #:rove)
  (:import-from #:koya-core/json #:parse-json #:json-parse-error #:json-values-within-p)
  (:import-from #:babel #:string-to-octets))
(in-package #:koya-spec/core/json)

(deftest text-that-is-not-json
  (ok (signals (parse-json "{x") 'json-parse-error) "is a json-parse-error, whatever parses it"))

(deftest counting-values
  (testing "every array, object, key and atom counts"
    (ok (json-values-within-p "[1,[2],{\"a\":3},\"x\",null]" 9))
    (ng (json-values-within-p "[1,[2],{\"a\":3},\"x\",null]" 8)))
  (testing "it reads UTF-8 octets as well as text"
    (ok (json-values-within-p (string-to-octets "[\"写真\"]" :encoding :utf-8) 2)))
  (testing "it stops at the first value past the limit, without reading on"
    (ng (json-values-within-p (make-string 1000 :initial-element #\[) 10)))
  (testing "a long string is one value"
    (ok (json-values-within-p (format nil "[\"~a\"]" (make-string (* 2 1024 1024) :initial-element #\a)) 2)))
  (testing "text that is not json is an error"
    (ok (signals (json-values-within-p "{x" 10) 'json-parse-error))))

(deftest what-it-exports-is-there
  (do-external-symbols (symbol :koya-core/json)
    (ok (or (fboundp symbol) (boundp symbol) (find-class symbol nil))
        (format nil "~(~a~) names a function, a value or a condition" symbol))))
