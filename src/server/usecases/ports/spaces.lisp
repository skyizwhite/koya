(defpackage #:koya-server/usecases/ports/spaces
  (:use #:cl)
  (:export #:list-spaces
           #:find-space
           #:insert-space
           #:delete-space
           #:load-schema
           #:save-schema
           #:find-model
           #:model-order
           #:set-model-order
           #:space-webhooks
           #:space-webhook-secret
           #:set-webhook-secret
           #:space-origin
           #:set-space-origin))
(in-package #:koya-server/usecases/ports/spaces)

(defgeneric list-spaces ())

(defgeneric find-space (name))

(defgeneric insert-space (name webhook-secret))

(defgeneric delete-space (name))

(defgeneric load-schema (space-name))

(defgeneric save-schema (space-name schema changes &key by via))

(defgeneric find-model (space-name model-name))

(defgeneric model-order (space-name))

(defgeneric set-model-order (space-name names))

(defgeneric space-webhooks (name))

(defgeneric space-webhook-secret (space-name))

(defgeneric set-webhook-secret (space-name secret))

(defgeneric space-origin (space-name))

(defgeneric set-space-origin (space-name origin))
