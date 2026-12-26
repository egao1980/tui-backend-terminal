(in-package #:tui-backend-terminal/widgets/tests)

(defun input (&rest initargs) (apply #'make-instance 'w:text-input initargs))
(defun cursor (input) (multiple-value-list (w:text-input-cursor input)))

(defun file-completer ()
  "A completion function over three files."
  (lambda (token)
    (remove-if-not (lambda (f) (and (<= (length token) (length f))
                                    (string= token f :end2 (length token))))
                   '("@src/" "@src/main.lisp" "@README.md"))))

(defun numbered (n)
  (loop for i from 1 to n collect (format nil "l~A" i)))

(defun people ()
  (w:make-table :columns '("Name" ("Age" :justify :right))
                :rows '(("Alice" 30) ("Bob" 4))
                :box :rounded))

(defun dialog ()
  (make-instance 'w:confirm-dialog :title "Allow bash?"
                                   :message "Run rm -rf build in /tmp/project now?"))

(defun boxed (width height title rows)
  "The expected lines of a W × H TUI:DRAW-BOX with TITLE and, inside, ROWS
(an alist (y . text)) drawn from column 2."
  (loop for y below height
        collect (cond ((= y 0)
                       (format nil "┌─~A~A┐" title
                               (make-string (- width (length title) 3) :initial-element #\─)))
                      ((= y (1- height))
                       (format nil "└~A┘" (make-string (- width 2) :initial-element #\─)))
                      (t (let ((text (or (cdr (assoc y rows)) "")))
                           (format nil "│ ~A~A│" text
                                   (make-string (- width 3 (length text))
                                                :initial-element #\Space)))))))

(deftest widget-program-runs-a-widget
  (let ((input (make-instance 'w:text-input :prompt "> ")))
    (with-widget-tui (tui program input :cols 20 :rows 3)
      (ok (eq input (w:widget-program-widget program)))
      (ok (screen-is tui '(">")))
      (h:tui-type tui "hi")
      (ok (screen-is tui '("> hi")))
      (h:tui-press tui :enter)
      (ok (events-reach program 1))
      (ok (screen-is tui '(">")))
      (let ((events (w:widget-program-events program)))
        (ok (= 1 (length events)))
        (ok (w:submit-event-p (first events)))
        (ok (string= "hi" (w:submit-event-text (first events))))
        (ok (eq input (w:widget-event-widget (first events))) "the event names its widget"))
      (ok (eq input (h:tui-stop tui)) "the final model is the widget"))))

(deftest widget-program-quit-on
  (let ((input (make-instance 'w:text-input)))
    (with-widget-tui (tui program input :cols 20 :rows 3 :quit-on '(w:submit-event))
      (ok (equal '(w:submit-event) (w:widget-program-quit-on program)))
      (h:tui-type tui "go")
      (h:tui-press tui :enter)
      (ok (eq input (h:tui-result tui :timeout 3)) "quits by itself on a submit-event")
      (ok (not (h:tui-running-p tui)))
      (ok (equal '("go") (mapcar #'w:submit-event-text (w:widget-program-events program)))))))

(deftest text-input-e2e-wide-and-combining
  (let ((in (input)))
    (with-widget-tui (tui program in :cols 12 :rows 2)
      (h:tui-type tui (u "日本e" #x301))
      (ok (screen-is tui (list (u "> 日本e" #x301))))
      (h:tui-stop tui)
      (ok (string= (u "日本e" #x301) (w:text-input-value in)))
      (ok (equal '(0 4) (cursor in)))
      (ok (= 5 (w:text-input-cursor-column in))))))

(deftest text-input-e2e-alt-enter-and-submit
  (let ((in (input)))
    (with-widget-tui (tui program in :cols 12 :rows 3)
      (h:tui-type tui "ab")
      (h:tui-press tui :enter :modifiers '(:alt))
      (h:tui-type tui "cd")
      (ok (screen-is tui '("> ab" "  cd")))
      (ok (null (w:widget-program-events program)))
      (h:tui-press tui :enter)
      (ok (events-reach program 1))
      (ok (string= (format nil "ab~%cd")
                   (w:submit-event-text (first (w:widget-program-events program)))))
      (ok (screen-is tui '(">"))))))

(deftest text-input-e2e-paste
  (let ((in (input)))
    (with-widget-tui (tui program in :cols 12 :rows 3)
      (h:tui-paste tui (format nil "one~%two"))
      (ok (screen-is tui '("> one" "  two")))
      (ok (null (w:widget-program-events program)) "a pasted newline does not submit"))))

(deftest text-input-e2e-history-and-words
  (let ((in (input :history '("old"))))
    (with-widget-tui (tui program in :cols 16 :rows 2)
      (h:tui-press tui :arrow-up)
      (ok (screen-is tui '("> old")))
      (h:tui-type tui " foo bar")
      (h:tui-press tui :arrow-left :modifiers '(:ctrl))
      (h:tui-type tui "X")
      (ok (screen-is tui '("> old foo Xbar"))))))

(deftest text-input-e2e-completion
  (let ((in (input :completion-function (file-completer))))
    (with-widget-tui (tui program in :cols 20 :rows 4)
      (h:tui-type tui "@s")
      (ok (screen-is tui '("> @s" "> @src/" "  @src/main.lisp")))
      (h:tui-press tui :arrow-down)
      (h:tui-press tui :tab)
      (ok (screen-is tui '("> @src/main.lisp")))
      (ok (null (w:widget-program-events program))))))

(deftest viewport-e2e-paging
  (let ((vp (make-instance 'w:viewport :lines (numbered 6))))
    (with-widget-tui (tui program vp :cols 10 :rows 3)
      (ok (screen-is tui '("l1" "l2" "l3")))
      (h:tui-press tui :page-down)
      (ok (screen-is tui '("l4" "l5" "l6")) "the height came from the canvas")
      (h:tui-press tui :arrow-up)
      (ok (screen-is tui '("l3" "l4" "l5")))
      (h:tui-press tui :home)
      (ok (screen-is tui '("l1" "l2" "l3"))))))

(deftest select-list-e2e
  (let ((l (make-instance 'w:select-list :items '("alpha" "beta" "gamma" "delta"))))
    (with-widget-tui (tui program l :cols 12 :rows 3 :quit-on '(w:select-event))
      (ok (screen-is tui '("> alpha" "  beta" "  gamma")))
      (h:tui-press tui :arrow-down)
      (h:tui-press tui :arrow-down)
      (ok (screen-is tui '("  alpha" "  beta" "> gamma")))
      (h:tui-press tui :enter)
      (ok (eq l (h:tui-result tui :timeout 3)))
      (let ((event (first (w:widget-program-events program))))
        (ok (and event (= 2 (w:select-event-index event))))
        (ok (and event (string= "gamma" (w:select-event-item event))))))))

(deftest confirm-dialog-e2e
  (let ((d (dialog)))
    (with-widget-tui (tui program d :cols 30 :rows 10 :quit-on '(w:confirm-event))
      (ok (screen-is tui (boxed 30 10 "Allow bash?"
                                '((1 . "Run rm -rf build in") (2 . "/tmp/project now?")
                                  (4 . "> 1. Allow once") (5 . "  2. Always allow")
                                  (6 . "  3. Deny")))))
      (h:tui-type tui "3")
      (h:tui-type tui "no")
      (ok (screen-is tui (boxed 30 10 "Allow bash?"
                                '((1 . "Run rm -rf build in") (2 . "/tmp/project now?")
                                  (4 . "  1. Allow once") (5 . "  2. Always allow")
                                  (6 . "> 3. Deny") (7 . "What should it do instead?")
                                  (8 . "> no")))))
      (h:tui-press tui :enter)
      (ok (eq d (h:tui-result tui :timeout 3)))
      (let ((event (first (w:widget-program-events program))))
        (ok (and event (eq :deny (w:confirm-event-choice event))))
        (ok (and event (equal "no" (w:confirm-event-feedback event))))))))

(deftest spinner-e2e
  (let ((s (make-instance 'w:spinner :label "Working" :interval 3600)))
    (with-widget-tui (tui program s :cols 20 :rows 1)
      (ok (screen-is tui '("⠋ Working")) "the first frame")))
  (let ((s (make-instance 'w:spinner :label "Working" :frames '("a" "b") :interval 0.05)))
    (with-widget-tui (tui program s :cols 20 :rows 1)
      (ok (screen-is tui '("b Working") :timeout 3) "ticks from the loop advance it"))))

(deftest status-line-e2e
  (let ((s (make-instance 'w:status-line :left "main | opus" :right "12k tok")))
    (with-widget-tui (tui program s :cols 24 :rows 2)
      (ok (screen-is tui '("main | opus      12k tok"))))))

(deftest progress-bar-e2e
  (let ((bar (make-instance 'w:progress-bar :total 4 :ascii t :interval 0.05)))
    (with-widget-tui (tui program bar :cols 40 :rows 1)
      (ok (screen-is tui '("  0%|             | 0/4 [00:00<?, ?it/s]")))
      (setf (w:progress-n bar) 4)         ; a worker's count; the next tick redraws
      (ok (h:tui-wait-until tui (lambda () (let ((row (first (h:tui-screen tui))))
                                         (and (search "100%|#" row) (search "| 4/4 [" row))))
                            :timeout 3)
          "ticks redraw a count changed elsewhere"))))

(deftest table-e2e
  (let ((tb (people)))
    (with-widget-tui (tui program tb :cols 20 :rows 4)
      (ok (screen-is tui '("╭───────┬─────╮" "│ Name  │ Age │" "├───────┼─────┤"
                           "│ Alice │  30 │")))
      (h:tui-press tui :arrow-down)
      (h:tui-press tui :arrow-down)
      (ok (screen-is tui '("├───────┼─────┤" "│ Alice │  30 │" "│ Bob   │   4 │"
                           "╰───────┴─────╯"))
          "keys scroll"))))
