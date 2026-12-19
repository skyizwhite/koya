(defpackage #:koya-spec/core/ulid
  (:use #:cl #:rove)
  (:import-from #:koya-core/ulid
                #:make-ulid))
(in-package #:koya-spec/core/ulid)

(deftest make-ulid
  (let ((id (make-ulid)))
    (ok (= (length id) 26))
    (ok (every (lambda (c) (find c "0123456789ABCDEFGHJKMNPQRSTVWXYZ")) id) "Crockford's Base32")
    (ok (string/= id (make-ulid)) "two ulids differ"))
  (testing "embeds the timestamp and sorts by it"
    (let ((a (make-ulid 1000))
          (b (make-ulid 2000)))
      (ok (string= (subseq a 0 10) "00000000Z8"))
      (ok (string= (subseq b 0 10) "00000001YG"))
      (ok (string< a b))))
  (testing "max timestamp encodes to 7ZZZZZZZZZ"
    (ok (string= (subseq (make-ulid (1- (expt 2 48))) 0 10) "7ZZZZZZZZZ"))))
