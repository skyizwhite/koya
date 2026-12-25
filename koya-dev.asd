(defsystem "koya-dev"
  :description "koya - self-hosted headless CMS optimized for personal use (the development server)"
  :author "Akira Tempaku <paku@skyizwhite.dev>"
  :license "AGPL-3.0-or-later"
  :homepage "https://github.com/skyizwhite/koya"
  :source-control (:git "https://github.com/skyizwhite/koya.git")
  :class :package-inferred-system
  :pathname "src/dev"
  :depends-on ("clack-handler-hunchentoot"
               "koya-dev/main")
  :in-order-to ((test-op (test-op "koya-spec"))))
