(defpackage #:koya-server/web/ui/settings
  (:use #:cl #:hsx)
  (:import-from #:koya-server/web/lib/http #:set-response-status)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout)
  (:import-from #:koya-server/web/ui/toast #:~toast)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:settings-page #:~card-error #:answer #:refuse))
(in-package #:koya-server/web/ui/settings)

(defun settings-page (here title &rest cards)
  (set-title (format nil "~a · ~a · koya" title (say "Settings")))
  (hsx (~layout :settings t :here here
         (h1 :class "mb-8 text-2xl font-bold" title)
         (div :class "space-y-6" cards))))

(defcomp ~card-error (&key id message)
  (hsx (p :id id :class "mb-4 text-sm text-danger" :hidden (null message) message)))

(defun answer (card message)
  (if message
      (hsx (<> card (~toast :message message)))
      card))

(defun refuse (part &optional status)
  (set-response-status (or status 422))
  part)
