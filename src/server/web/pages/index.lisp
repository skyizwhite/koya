(defpackage #:koya-server/web/pages/index
  (:use #:cl #:hsx)
  (:import-from #:ningle #:context)
  (:import-from #:ningle-actions #:defaction)
  (:import-from #:koya-server/web/lib/http #:param #:integer-param #:set-response-status #:uploaded-files #:send-to)
  (:import-from #:koya-server/web/lib/urls #:space-url)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout)
  (:import-from #:koya-server/web/ui/elements #:~empty-state)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/toast
                #:set-toast #:~toast #:action-refusal #:action-refused)
  (:import-from #:koya-server/domain/errors #:koya-error #:koya-error-message)
  (:import-from #:koya-server/usecases/archive #:begin-import #:continue-import #:finish-import)
  (:import-from #:koya-server/usecases/spaces
                #:create-space #:remove-space #:list-spaces #:find-space)
  (:import-from #:koya-server/usecases/duplicate #:duplicate-space)
  (:export #:@get #:add-space #:delete-space #:copy-space
           #:start-import #:send-import-piece #:end-import))
(in-package #:koya-server/web/pages/index)

(defun delete-phrase (name)
  (format nil "delete ~a" name))

(defun delete-dialog-id (name) (format nil "delete-space-~a" name))
(defun delete-phrase-id (name) (format nil "delete-phrase-~a" name))
(defun delete-error-id (name) (format nil "delete-error-~a" name))

(defcomp ~dialog-close (&key dialog children)
  (hsx (button :type "button" :commandfor dialog :command "close" :class "btn" children)))

(defcomp ~delete-error (&key name message)
  (hsx (p :id (delete-error-id name) :n-ref "error" :class "mt-2 text-sm text-danger" message)))

(defcomp ~delete-space-dialog (&key name)
  (let ((id (delete-dialog-id name))
        (phrase (delete-phrase name))
        (input (delete-phrase-id name)))
    (hsx
     (dialog :id id :closedby "any" :class "koya-dialog max-w-sm" :n-scope "koya.phrase({ phrase })" :data-phrase phrase
             :n-on-close "reset()"
       (form :method "post" :action (delete-space) :n-on-submit.prevent "$submit(e)"
         (input :type "hidden" :name "name" :value name)
         (div :class "flex items-center justify-between gap-4 border-b border-line px-4 py-3"
           (h2 :class "font-semibold" "Delete space")
           (button :type "button" :commandfor id :command "close" :class "btn btn-icon" :aria-label "Close"
             (~icon :name :close)))
         (div :class "px-4 py-4"
           (p :class "text-sm"
              "This deletes " (strong name) " with every model, content, media file and key in it. "
              "It cannot be undone.")
           (label :for input :class "label mt-4" "Type " (code (format nil "\"~a\"" phrase)) " to confirm")
           (input :type "text" :id input :name "confirm" :required t :autocomplete "off"
                  :spellcheck "false" :class "input mt-1.5"
                  :n-bind-value "typed" :n-on-input "typed = $el.value")
           (~delete-error :name name))
         (div :class "flex justify-end gap-2 border-t border-line px-4 py-3"
           (~dialog-close :dialog id "Cancel")
           (button :type "submit" :class "btn btn-danger" :disabled t
                   :n-bind-disabled "!confirmed() || $fetching"
             (~icon :name :delete) "Delete space")))))))

(defun space-menu-id (name) (format nil "space-menu-~a" name))
(defun duplicate-dialog-id (name) (format nil "duplicate-space-~a" name))
(defun duplicate-name-id (name) (format nil "duplicate-name-~a" name))
(defun duplicate-error-id (name) (format nil "duplicate-error-~a" name))

(defcomp ~duplicate-error (&key name message)
  (hsx (p :id (duplicate-error-id name) :class "mt-2 text-sm text-danger" message)))

(defcomp ~duplicate-space-dialog (&key name)
  (let ((id (duplicate-dialog-id name))
        (input (duplicate-name-id name)))
    (hsx
     (dialog :id id :closedby "any" :class "koya-dialog max-w-sm"
       (form :method "post" :action (copy-space) :n-scope t :n-on-submit.prevent "$submit(e)"
         (input :type "hidden" :name "source" :value name)
         (div :class "flex items-center justify-between gap-4 border-b border-line px-4 py-3"
           (h2 :class "font-semibold" "Duplicate space")
           (button :type "button" :commandfor id :command "close" :class "btn btn-icon" :aria-label "Close"
             (~icon :name :close)))
         (div :class "px-4 py-4"
           (p :class "text-sm"
              "This makes a new space with the models, webhooks, contents, history and media of "
              (strong name) ". Its keys are not copied: make the new space's own.")
           (label :for input :class "label mt-4" "Name")
           (input :type "text" :id input :name "name" :value (format nil "~a-copy" name) :required t
                  :autocomplete "off" :spellcheck "false"
                  :pattern "[a-z][a-z0-9\\-]*" :class "input mt-1.5")
           (p :class "mt-2 text-xs text-muted"
              "Lowercase letters, digits and hyphens, and not the name of a space that exists.")
           (label :class "mt-4 flex items-start gap-2 text-sm"
             (input :type "checkbox" :name "sync" :class "mt-0.5")
             (span (strong "Enable sync") (br)
                   (span :class "text-xs text-muted"
                     "The new space can take " name "'s contents again with " (strong "Sync")
                     " on its page, while their models are the same.")))
           (~duplicate-error :name name))
         (div :class "flex justify-end gap-2 border-t border-line px-4 py-3"
           (~dialog-close :dialog id "Cancel")
           (button :type "submit" :class "btn btn-primary" :n-bind-disabled "$fetching"
             (~icon :name :duplicate) "Duplicate")))))))

(defcomp ~space-row (&key space)
  (let ((name (getf space :name)))
    (hsx
     (li :class "relative flex items-center gap-3 px-4 py-3 hover:bg-base"
       (a :href (space-url name) :class "flex min-w-0 flex-1 flex-col gap-0.5 after:absolute after:inset-0"
         (span :class "font-semibold" name)
         (span :class "flex gap-x-4 text-sm text-muted"
           (span (format nil "~a model~:p" (getf space :models)))
           (span (format nil "~a media" (getf space :media)))))
       (button :type "button" :class "btn btn-icon relative z-10 shrink-0"
               :aria-label (format nil "Actions for ~a" name)
               :commandfor (space-menu-id name) :command "toggle-popover"
         (~icon :name :more))
       (div :id (space-menu-id name) :popover t :class "space-menu"
         (button :type "button" :class "space-menu-item"
                 :commandfor (duplicate-dialog-id name) :command "show-modal"
           (~icon :name :duplicate) "Duplicate")
         (button :type "button" :class "space-menu-item text-danger"
                 :commandfor (delete-dialog-id name) :command "show-modal"
           (~icon :name :delete) "Delete"))))))

(defcomp ~space-list (&key spaces)
  (hsx
   (div :id "spaces"
     (if (null spaces)
         (hsx (~empty-state
                (p "No spaces yet.")
                (p :class "mt-2" "Make one with " (strong "New space") ", then deploy its models from your site with "
                   "koya-ts-sdk's " (code "koya deploy") ".")))
         (hsx (<> (ul :class "tiles tiles-3"
                    (loop :for space :in spaces :collect (hsx (~space-row :space space))))
                  (loop :for space :in spaces :collect (hsx (~duplicate-space-dialog :name (getf space :name))))
                  (loop :for space :in spaces :collect (hsx (~delete-space-dialog :name (getf space :name))))))))))

(defcomp ~new-space-error (&key message)
  (hsx (p :id "new-space-error" :class "mt-2 text-sm text-danger" message)))

(defcomp ~new-space-dialog ()
  (hsx
   (dialog :id "new-space" :closedby "any" :class "koya-dialog max-w-sm"
     (form :method "post" :action (add-space) :n-scope t :n-on-submit.prevent "$submit(e)"
       (div :class "flex items-center justify-between gap-4 border-b border-line px-4 py-3"
         (h2 :class "font-semibold" "New space")
         (button :type "button" :commandfor "new-space" :command "close" :class "btn btn-icon" :aria-label "Close"
           (~icon :name :close)))
       (div :class "px-4 py-4"
         (label :for "name" :class "label" "Name")
         (input :type "text" :id "name" :name "name" :required t :autofocus t :autocomplete "off"
                :pattern "[a-z][a-z0-9\\-]*" :placeholder "website" :class "input mt-1.5")
         (p :class "mt-2 text-xs text-muted"
            "Lowercase letters, digits and hyphens. It is in every URL and in the delivery API, "
            "so it cannot be changed later.")
         (~new-space-error))
       (div :class "flex justify-end gap-2 border-t border-line px-4 py-3"
         (~dialog-close :dialog "new-space" "Cancel")
         (button :type "submit" :class "btn btn-primary" :n-bind-disabled "$fetching" (~icon :name :plus) "Create space"))))))

(defparameter +import-piece-bytes+ (* 16 1024 1024))

(defcomp ~import-space-dialog ()
  (hsx
   (dialog :id "import-space" :closedby "any" :class "koya-dialog max-w-sm"
     (form :method "post" :n-scope "koya.importer({ begin, next, finish, pieceBytes })" :n-on-submit.prevent "start()"
           :data-begin (start-import)
           :data-next (send-import-piece)
           :data-finish (end-import)
           :data-piece-bytes (princ-to-string +import-piece-bytes+)
       (div :class "flex items-center justify-between gap-4 border-b border-line px-4 py-3"
         (h2 :class "font-semibold" "Import space")
         (button :type "button" :commandfor "import-space" :command "close" :class "btn btn-icon" :aria-label "Close"
           (~icon :name :close)))
       (div :class "px-4 py-4"
         (label :for "archive" :class "label" "Archive")
         (input :type "file" :id "archive" :name "file" :required t :accept ".zip,application/zip"
                :n-ref "file" :class "input mt-1.5")
         (p :class "mt-2 text-xs text-muted"
            "A zip from a space's " (strong "Export") ". The space is made again under its own name, "
            "with its models, webhooks, contents, history, media and keys. A space of that name must not "
            "exist yet, or must be empty: no models, media or keys. Nothing is sent to the webhooks.")
         (div :class "mt-4" :hidden t :n-bind-hidden "!busy"
           (progress :class "w-full" :max "100" :n-ref "bar"
                     :n-bind-max "total || 1" :n-bind-value "sent")
           (p :class "mt-1 text-xs text-muted" :n-bind-textcontent "status")))
       (p :class "px-4 pb-3 text-sm text-danger" :hidden t
          :n-bind-hidden "!error" :n-bind-textcontent "error")
       (div :class "flex justify-end gap-2 border-t border-line px-4 py-3"
         (~dialog-close :dialog "import-space" "Cancel")
         (button :type "submit" :class "btn btn-primary" :n-bind-disabled "busy"
           (~icon :name :import)
           (span :n-bind-textcontent "busy ? 'Importing…' : 'Import'" "Import")))))))

(defcomp ~spaces-page (&key spaces)
  (hsx
   (~layout
     (div :class "mb-6 flex flex-wrap items-center justify-between gap-3"
       (h1 :class "text-2xl font-bold" "Spaces")
       (div :class "flex flex-wrap gap-2"
         (button :type "button" :class "btn" :commandfor "import-space" :command "show-modal"
           (~icon :name :import) "Import")
         (button :type "button" :class "btn btn-primary" :commandfor "new-space" :command "show-modal"
           (~icon :name :plus) "New space")))
     (~space-list :spaces spaces)
     (~new-space-dialog)
     (~import-space-dialog))))

(defun make-space (params)
  (handler-case (values (format nil "Space ~a created." (create-space (or (param params "name") ""))) nil)
    (koya-error (e) (values nil (koya-error-message e)))))

(defun import-archive (id)
  (handler-case
      (let ((space (finish-import id)))
        (set-toast (format nil "Space ~a imported." space))
        (space-url space))
    (error (e)
      (set-toast (format nil "Import failed: ~a" e) :error)
      "/")))

(defaction add-space :post (params)
  (multiple-value-bind (message error) (make-space params)
    (cond (error
           (set-response-status 422)
           (hsx (~new-space-error :message error)))
          (t
           (hsx (<> (~new-space-dialog)
                    (~space-list :spaces (list-spaces))
                    (~toast :message message)))))))

(defun delete-refusal (name message status)
  (cond ((null name) (action-refusal message status))
        (t (set-response-status status)
           (hsx (~delete-error :name name :message message)))))

(defaction delete-space :post (params)
  (let ((name (param params "name")))
    (cond ((null (and name (find-space name))) (delete-refusal name "Space not found." 404))
          ((string/= (or (param params "confirm") "") (delete-phrase name))
           (delete-refusal name (format nil "Type \"~a\" to delete this space." (delete-phrase name)) 422))
          (t (remove-space name)
             (hsx (<> (~space-list :spaces (list-spaces))
                      (~toast :message (format nil "Space ~a deleted." name))))))))

(defun duplicate-refusal (name message status)
  (cond ((null name) (action-refusal message status))
        (t (set-response-status status)
           (hsx (~duplicate-error :name name :message message)))))

(defaction copy-space :post (params)
  (let ((source (param params "source")))
    (if (null (and source (find-space source)))
        (duplicate-refusal source "Space not found." 404)
        (handler-case
            (let ((copy (duplicate-space source (or (param params "name") "") :sync (and (param params "sync") t))))
              (hsx (<> (~space-list :spaces (list-spaces))
                       (~toast :message (format nil "Space ~a duplicated as ~a." source copy)))))
          (koya-error (e) (duplicate-refusal source (koya-error-message e) 422))))))

(defaction start-import :post (params)
  (declare (ignore params))
  (setf (gethash "import" (context :session)) (begin-import))
  (hsx (<>)))

(defaction send-import-piece :post (params)
  (let ((pieces (uploaded-files params "piece")))
    (if (/= (length pieces) 1)
        (action-refusal "Send one piece of the archive." 400)
        (handler-case
            (progn (continue-import (gethash "import" (context :session))
                                    (integer-param params "offset")
                                    (first (first pieces)))
                   (hsx (<>)))
          (koya-error (e) (action-refused e))))))

(defaction end-import :post (params)
  (declare (ignore params))
  (let ((id (gethash "import" (context :session))))
    (remhash "import" (context :session))
    (send-to (import-archive id))))

(defun @get (params)
  (declare (ignore params))
  (set-title "Spaces · koya")
  (hsx (~spaces-page :spaces (list-spaces))))
