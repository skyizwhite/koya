(defpackage #:koya-spec/server/web/ui/elements
  (:use #:cl #:rove)
  (:import-from #:hsx #:hsx #:render-to-string)
  (:import-from #:koya-server/web/ui/elements #:~errors #:~pager #:~search-form #:~table-box))
(in-package #:koya-spec/server/web/ui/elements)

(deftest a-component-with-nothing-to-draw-draws-nothing
  (ok (string= (render-to-string (hsx (~errors :errors nil))) ""))
  (ok (search "<div id=\"editor-errors\" hidden" (render-to-string (hsx (~errors :id "editor-errors" :errors nil))))
      "unless it has an id, where errors are drawn later")
  (ok (string= (render-to-string (hsx (~pager :page 1 :pages 1 :browse #'princ-to-string)))
               "")
      "not the word NIL"))


(deftest a-table-s-box
  (let ((box (render-to-string (hsx (~table-box :id "rows" (table))))))
    (ok (and (search "<div id=\"rows\"" box) (search "n-on-init=\"koya.keepScroll($el)\"" box) (search "<table></table>" box))
        "stays scrolled sideways, by its id, when it is drawn again")))


(deftest a-search-form
  (let ((form (render-to-string (hsx (~search-form :url "/list" :id "filters" :class "flex" (input :name "q"))))))
    (ok (search (concatenate 'string
                             "<form id=\"filters\" class=\"flex\" method=\"get\" n-scope=\"koya.search()\" data-action=\"/list\""
                             " n-on-submit.prevent=\"ask(action, $el, true)\""
                             " n-on-input.debounce300=\"ask(action, $el)\""
                             " n-on-change=\"ask(action, $el)\""
                             "><input name=\"q\"></form>")
                form)
        "asks as it is submitted, as the typing stops and as a choice changes, and keeps what else it is given"))
  (ok (not (search "n-on-input" (render-to-string (hsx (~search-form :url "/list" :changes-only t)))))
      "or not as it is typed"))
