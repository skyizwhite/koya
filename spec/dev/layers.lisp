(defpackage #:koya-spec/dev/layers
  (:use #:cl #:rove)
  (:import-from #:okite #:define-layers #:layer-violations))
(in-package #:koya-spec/dev/layers)

(define-layers koya-dev
  (:layers (:main "main")
           (:startup "startup"))
  (:allow (:main :startup))
  (:libraries ("koya-server" :main) ("clack" :main) ("dexador" :startup) ("usocket" :startup))
  (:forbid "koya-server/log" "koya-server/version" "koya-server/domain" "koya-server/usecases"
           "koya-server/infra" "koya-server/web" "koya-server/cli" "koya-server/main" "koya-core" "koya-sdk"))

(deftest layers
  (let ((violations (layer-violations 'koya-dev)))
    (ok (null violations) (format nil "~{~a~^~%~}" violations))))
