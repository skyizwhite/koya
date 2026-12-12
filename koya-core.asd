(defsystem "koya-core"
  :version "1.0.1"
  :description "koya - self-hosted headless CMS optimized for personal use (core: the schema, its validation and diff, content data, JSON and name conversion, time and ULIDs)"
  :author "Akira Tempaku <paku@skyizwhite.dev>"
  :license "MIT"
  :homepage "https://github.com/skyizwhite/koya"
  :source-control (:git "https://github.com/skyizwhite/koya.git")
  :class :package-inferred-system
  :pathname "src/core"
  :depends-on ("koya-core/main")
  :in-order-to ((test-op (test-op "koya-spec"))))
