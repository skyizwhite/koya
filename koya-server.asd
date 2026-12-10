(register-system-packages "cl-dbi" '(:dbi))
(register-system-packages "bordeaux-threads" '(:bordeaux-threads-2 :bt2))
(register-system-packages "lack-middleware-session" '(:lack/middleware/session/store))
(register-system-packages "dexador" '(:dexador.body))
(register-system-packages "zippy" '(:org.shirakumo.zippy))
(register-system-packages "verbose" '(:org.shirakumo.verbose))

(defsystem "koya-server"
  :version "1.0.0"
  :description "koya - self-hosted headless CMS optimized for personal use (server)"
  :author "Akira Tempaku <paku@skyizwhite.dev>"
  :license "AGPL-3.0-or-later"
  :homepage "https://github.com/skyizwhite/koya"
  :source-control (:git "https://github.com/skyizwhite/koya.git")
  :class :package-inferred-system
  :pathname "src/server"
  :depends-on ("dbd-sqlite3"
               "clack-handler-woo"
               "clack-handler-hunchentoot"
               "koya-server/main")
  :in-order-to ((test-op (test-op "koya-spec"))))
