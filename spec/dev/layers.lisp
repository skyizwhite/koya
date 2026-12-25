(defpackage #:koya-spec/dev/layers
  (:use #:cl #:rove)
  (:import-from #:uiop #:string-prefix-p))
(in-package #:koya-spec/dev/layers)

(defun koya-imports (system)
  (loop :for name :in (asdf:system-depends-on (asdf:find-system system))
        :if (string-prefix-p "koya-dev/" name)
          :append (koya-imports name)
        :else :if (string-prefix-p "koya-" name)
          :collect name))

(deftest koya-dev-uses-koya-only-through-the-koya-server-package
  (ok (equal (remove-duplicates (koya-imports "koya-dev") :test #'equal) '("koya-server"))))
