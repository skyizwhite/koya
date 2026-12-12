(defpackage #:koya-spec/server/domain/query
  (:use #:cl #:rove)
  (:import-from #:koya-server/domain/query
                #:parse-query #:query-filters #:query-error #:sortable-p)
  (:import-from #:koya-core/schema #:make-field #:make-model))
(in-package #:koya-spec/server/domain/query)

(defun model ()
  (make-model "post" :list (list (make-field :title :text)
                                 (make-field :slug :slug)
                                 (make-field :count :number)
                                 (make-field :featured :boolean)
                                 (make-field :day :date)
                                 (make-field :at :datetime)
                                 (make-field :summary :textarea)
                                 (make-field :body :richtext)
                                 (make-field :category :select :options '("news" "tech"))
                                 (make-field :labels :select :options '("a" "b") :many t)
                                 (make-field :cover :media)
                                 (make-field :gallery :media :many t)
                                 (make-field :author :reference :model "post")
                                 (make-field :related :reference :model "post" :many t)
                                 (make-field :meta :custom :custom-field "seo")
                                 (make-field :blocks :repeater :custom-fields '("seo")))))

(deftest a-list-sorts-by-a-field-whose-order-means-something
  (testing "a value read in order: text, slug, number, boolean, date and datetime"
    (dolist (name '("title" "slug" "count" "featured" "day" "at"))
      (ok (sortable-p (model) name) name)))
  (testing "and every system field"
    (dolist (name '("id" "createdAt" "updatedAt" "publishedAt" "revisedAt"))
      (ok (sortable-p (model) name) name)))
  (testing "not prose, a choice, an id of another record, or fields of its own"
    (dolist (name '("summary" "body" "category" "labels" "cover" "gallery" "author" "related" "meta" "blocks"))
      (ng (sortable-p (model) name) name)))
  (testing "nor a field the model does not have"
    (ng (sortable-p (model) "nope"))
    (ng (sortable-p (model) nil))))

(defun filters (string)
  (query-filters (parse-query (list (cons "filters" string)))))

(deftest filters-are-terms-joined-by-and-in-groups-split-by-or
  (testing "[and] joins terms in a group and [or] starts the next"
    (ok (equal (filters "a[equals]1[or]b[equals]2[and]c[exists]")
               '((("a" "equals" "1")) (("b" "equals" "2") ("c" "exists" ""))))))
  (testing "a bracket that is not a separator stays in the value"
    (ok (equal (filters "a[equals]x[or") '((("a" "equals" "x[or"))))))
  (testing "a separator with no term on one side is malformed"
    (dolist (string '("a[equals]1[and]" "a[equals]1[or]" "[and]a[equals]1" "[or]a[equals]1"
                      "a[equals]1[and][or]b[equals]2" "[or]"))
      (ok (signals (filters string) 'query-error) string))))

(deftest many-filters-parse-in-time-growing-with-their-length
  (testing "20,001 terms parse in a fraction of the seconds a scan of the rest at each term takes"
    (let* ((string (format nil "~{~a~^[and]~}"
                           (loop :for i :below 20001 :collect (format nil "title[equals]~a" i))))
           (start (get-internal-real-time))
           (groups (filters string)))
      (ok (< (- (get-internal-real-time) start) (/ internal-time-units-per-second 2)))
      (ok (= (length groups) 1))
      (ok (= (length (first groups)) 20001)))))
