(defpackage #:koya-server/web/lib/binds
  (:use #:cl)
  (:export #:post
           #:submit
           #:follow
           #:ask))
(in-package #:koya-server/web/lib/binds)

(defun post (&key data confirm guard)
  (format nil "~@[~a && ~]~:[~;confirm($el.dataset.confirmText) && ~]$post($el.dataset.postUrl~@[, ~a~])"
          guard confirm data))

(defun submit (&key (data "e") confirm guard)
  (post :data data :confirm confirm :guard guard))

(defun follow ()
  "koya.follow(e) && $get($el.dataset.getUrl)")

(defun ask ()
  "$get($el.dataset.getUrl)")
