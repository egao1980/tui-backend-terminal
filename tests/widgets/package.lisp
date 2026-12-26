(defpackage #:tui-backend-terminal/widgets/tests
  (:use #:cl #:rove #:rove-fixtures)
  (:local-nicknames (#:tui #:tui-protocol)
                    (#:w #:tui-protocol/widgets) (#:h #:tui-backend-terminal)
                    (#:tl #:terminal-backend-lisp)))
(in-package #:tui-backend-terminal/widgets/tests)

;;; tui-protocol/widgets end to end: a WIDGET-PROGRAM on the headless driver
;;; with the pure-Lisp emulator, typed / pasted through the emulator's
;;; encoders, compared with TUI-SCREEN (one string per row, trailing blanks
;;; trimmed; a wide character is one string character with no spacer, a
;;; combining mark follows its base). The widgets' tests on the model and the
;;; canvas are in tui-protocol, which must not depend on this backend.

(defun u (&rest parts)
  "Concatenate strings, characters and code points: (u \"e\" #x301) → é."
  (with-output-to-string (s)
    (dolist (p parts)
      (etypecase p
        (string (write-string p s))
        (character (write-char p s))
        (integer (write-char (code-char p) s))))))

(defun pad (rows lines)
  "LINES followed by \"\" up to ROWS rows."
  (append lines (make-list (max 0 (- rows (length lines))) :initial-element "")))

(defun emulator () (make-instance 'tl:lisp-backend))

(deffixture start-widget-tui ()
  "A function (widget &key cols rows quit-on) → (values tui program) that runs
WIDGET in a WIDGET-PROGRAM on a headless COLS × ROWS emulator. The programs it
started are stopped afterwards."
  (let ((started '()))
    (yield (lambda (widget &key (cols 20) (rows 5) quit-on)
             (let* ((program (w:make-widget-program widget :quit-on quit-on))
                    (tui (h:make-headless-tui program :cols cols :rows rows
                                                      :terminal-backend (emulator))))
               (push tui started)
               (values tui program))))
    (dolist (tui started)
      (when (h:tui-running-p tui) (ignore-errors (h:tui-stop tui))))))

(defmacro with-widget-tui ((tui program widget &rest keys &key cols rows quit-on) &body body)
  "Run BODY with TUI and PROGRAM bound to START-WIDGET-TUI's values for WIDGET."
  (declare (ignore cols rows quit-on))
  (let ((start (gensym "START")))
    `(with-fixture (,start start-widget-tui)
       (multiple-value-bind (,tui ,program) (funcall ,start ,widget ,@keys)
         ,@body))))

(defun screen-is (tui expected &key (timeout 2))
  "Wait until the screen shows EXPECTED (rows after the given ones blank).
→ T, or NIL on timeout. Signals the program's error if it died."
  (and (h:tui-wait-until
        tui (lambda ()
              (let ((screen (h:tui-screen tui)))
                (equal screen (pad (length screen) expected))))
        :timeout timeout)
       t))

(defun events-reach (program n &key (timeout 2))
  "Wait until PROGRAM has recorded N events. → the events, or NIL."
  (let ((deadline (+ (get-internal-real-time) (* timeout internal-time-units-per-second))))
    (loop
      (let ((events (w:widget-program-events program)))
        (when (>= (length events) n) (return events)))
      (when (> (get-internal-real-time) deadline) (return nil))
      (sleep 0.01))))
