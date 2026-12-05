(defpackage #:koya-spec/server/domain/html
  (:use #:cl #:rove)
  (:import-from #:koya-server/domain/html #:html-text #:data-text #:map-media-urls)
  (:import-from #:access #:access)
  (:import-from #:koya-core/data #:data-equal))
(in-package #:koya-spec/server/domain/html)

(deftest the-text-of-rich-text
  (ok (string= (html-text "<p>Hello <strong>bold</strong> world</p>") "Hello bold world") "tags go, the words stay")
  (ok (string= (html-text "<p>pro<em>gram</em>ming</p>") "programming") "an inline tag does not split a word")
  (ok (string= (html-text "<p>one</p><p>two</p>") "one two") "a block ends a word")
  (ok (string= (html-text "<p>line<br>break</p>") "line break"))
  (ok (string= (html-text "<a href=\"https://lisp.example/strong\" class=\"x\">link</a>") "link") "attributes are not text")
  (ok (string= (html-text "AT&amp;T &lt;tag&gt; &quot;q&quot; &#39;s&#x41;&#66;&nbsp;x") "AT&T <tag> \"q\" 'sAB x")
      "character references are what they stand for")
  (ok (string= (html-text "&bogus; & alone") "&bogus; & alone") "an unknown reference is left as it is")
  (ok (string= (html-text "a&#xD800;b&#xFFFF;c&#0;d") "a&#xD800;b&#xFFFF;c&#0;d")
      "and so is one that names no character text can hold")
  (ok (string= (html-text "日本語の<strong>本文</strong>") "日本語の本文"))
  (ok (string= (html-text "") "")))

(deftest a-media-url-in-rich-text-is-an-attribute
  (flet ((based (html) (map-media-urls html "/media/" (lambda (url) (concatenate 'string "https://cms" url)))))
    (ok (string= (based "<img src=\"/media/s/a.png\">") "<img src=\"https://cms/media/s/a.png\">"))
    (ok (string= (based "<a href=\"/media/s/a.png\">a</a>") "<a href=\"https://cms/media/s/a.png\">a</a>") "an href too")
    (ok (string= (based "<img src='/media/s/a.png'>") "<img src='https://cms/media/s/a.png'>") "single quotes kept")
    (ok (string= (based "<img src=/media/s/a.png alt=x>") "<img src=https://cms/media/s/a.png alt=x>") "and none")
    (ok (string= (based "<IMG SRC=\"/media/s/a.png\">") "<IMG SRC=\"https://cms/media/s/a.png\">") "whatever the case")
    (ok (string= (based "<img alt=\"a > b\" src = \"/media/s/a.png\">") "<img alt=\"a > b\" src = \"https://cms/media/s/a.png\">")
        "wherever it sits in its tag")
    (ok (string= (based "<img src=\"/media/a.png\" src=\"/media/b.png\">")
                 "<img src=\"https://cms/media/a.png\" src=\"https://cms/media/b.png\">"))
    (dolist (html '("<p>src=\"/media/s/a.png\"</p>" "<pre>&lt;img src=\"/media/s/a.png\"&gt;</pre>"
                    "<img data-src=\"/media/s/a.png\">" "<img src=\"/other/a.png\">" "<img alt=\"src=/media/s/a.png\">"
                    "<p>a < b src=\"/media/s/a.png\"</p>" ""))
      (ok (string= (based html) html) (format nil "~s is left as it is" html)))))

(deftest the-text-of-a-contents-data
  (let ((text (data-text (list :title "A &amp; B" :body "<p>one</p><p>two</p>" :count 3 :tags #("x") :done t))))
    (ok (string= (access text :body) "one two") "each string, as its text")
    (ok (string= (access text :title) "A & B") "whatever its field's type")
    (ng (nth-value 1 (access text :count)) "and nothing that is not a string")
    (ng (nth-value 1 (access text :tags)))
    (ng (nth-value 1 (access text :done))))
  (ok (data-equal (data-text (list :meta (list :title "<b>t</b>" :n 1) :rows (vector (list :field-id "h" :text "<i>r</i>"))))
                  (list :meta (list :title "t") :rows (vector (list :field-id "h" :text "r"))))
      "inside a custom field and a row too")
  (ok (null (data-text (list :count 3))) "data without strings has an empty text"))
