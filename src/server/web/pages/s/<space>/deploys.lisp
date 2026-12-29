(defpackage #:koya-server/web/pages/s/<space>/deploys
  (:use #:cl #:hsx)
  (:import-from #:koya-core/data #:blank-p)
  (:import-from #:ningle-actions #:defaction)
  (:import-from #:koya-server/usecases/schema #:list-deploys #:count-deploys #:+deploys-kept+)
  (:import-from #:koya-server/usecases/spaces #:find-space)
  (:import-from #:koya-server/domain/deploy
                #:deploy-changes #:deploy-change-count #:deploy-destructive #:deploy-by
                #:deploy-created-at #:deploy-imported-p #:deploy-duplicated-from #:change-op #:change-destructive #:change-description)
  (:import-from #:koya-server/web/lib/http #:path-param #:param #:replace-url)
  (:import-from #:koya-server/web/lib/paging #:+page-size+ #:page-number #:last-page #:page-offset)
  (:import-from #:koya-server/web/lib/display #:short-time #:caller-name)
  (:import-from #:koya-server/web/lib/urls #:deploys-url)
  (:import-from #:koya-server/web/lib/document #:set-title)
  (:import-from #:koya-server/web/ui/layout #:~layout #:~missing)
  (:import-from #:koya-server/web/ui/elements #:~empty-state #:~pager)
  (:import-from #:koya-server/web/ui/icon #:~icon)
  (:import-from #:koya-server/web/ui/toast #:action-refusal)
  (:import-from #:koya-server/web/lib/i18n #:say)
  (:export #:@get #:browse-deploys))
(in-package #:koya-server/web/pages/s/<space>/deploys)

(defun deployed-by (deploy)
  (let* ((name (caller-name (deploy-by deploy)))
         (via (if (blank-p name) "" (say "via ~a" name)))
         (source (deploy-duplicated-from deploy)))
    (cond ((deploy-imported-p deploy) (say "~a (imported)" via))
          (source (say "~a (duplicated from ~a)" via source))
          (t via))))

(defun line-class (change)
  (let ((op (or (change-op change) "")))
    (cond ((change-destructive change) "text-danger")
          ((eql 0 (search "add_" op)) "text-ok")
          ((eql 0 (search "rename_" op)) "text-accent")
          (t "text-muted"))))

(defcomp ~diff (&key changes)
  (hsx
   (pre :class "max-h-96 overflow-auto rounded border border-line bg-base px-3 py-2 font-mono text-xs leading-5"
     (loop :for change :in changes :collect
       (hsx (div :class (line-class change) (change-description change)))))))

(defcomp ~deploy (&key deploy)
  (hsx
   (li
     (details :class "group"
       (summary :class "row-toggle flex cursor-pointer items-center gap-2 px-4 py-3 text-sm hover:bg-base"
         (span :class "shrink-0 text-muted transition-transform group-open:rotate-90" (~icon :name :next))
         (span :class "min-w-0 flex-1 *:my-0.5 *:mr-2 *:inline-block *:align-middle"
           (span :class "whitespace-nowrap text-muted" (short-time (deploy-created-at deploy)))
           (when (deploy-destructive deploy)
             (hsx (span :class "badge bg-danger/10 text-danger" (say "destructive"))))))
       (div :class "border-t border-line px-4 py-3"
         (p :class "mb-2 text-sm font-medium *:mr-1 *:inline-block"
           (span (say "~a change~:p" (deploy-change-count deploy)))
           (unless (blank-p (deployed-by deploy))
             (hsx (span (deployed-by deploy)))))
         (~diff :changes (deploy-changes deploy)))))))

(defcomp ~deploys (&key space page)
  (let* ((pages (last-page (count-deploys space)))
         (page (min page pages))
         (items (list-deploys space :limit +page-size+ :offset (page-offset page))))
    (hsx
     (div :id "deploys"
       (if (null items)
           (hsx (~empty-state (say "Nothing has been deployed yet.")))
           (hsx (ul :class "divide-y divide-line overflow-hidden rounded-md border border-line bg-panel"
                  (loop :for deploy :in items :collect
                    (hsx (~deploy :deploy deploy))))))
       (~pager :page page :pages pages
               :browse (lambda (n) (browse-deploys :space space :page n)))))))

(defcomp ~deploys-page (&key space page)
  (hsx
   (~layout :space space :here :deploys
     (h1 :class "mb-2 text-2xl font-bold" (say "Schema Deploys"))
     (p :class "mb-4 text-sm text-muted"
       (say "~a deploy~:p, the newest ~a kept." (count-deploys space) +deploys-kept+))
     (~deploys :space space :page page))))

(defaction browse-deploys :get (params)
  (let ((space (param params "space")))
    (cond ((not (and space (find-space space))) (action-refusal (say "Space not found.") 404))
          (t (let ((page (min (page-number params) (last-page (count-deploys space)))))
               (replace-url (deploys-url space :page page))
               (hsx (~deploys :space space :page page)))))))

(defun @get (params)
  (let ((space (path-param params :space)))
    (cond ((null (find-space space)) (hsx (~missing :message (say "Space not found"))))
          (t
           (set-title (format nil "~a · ~a · koya" (say "Schema Deploys") space))
           (hsx (~deploys-page :space space :page (page-number params)))))))
