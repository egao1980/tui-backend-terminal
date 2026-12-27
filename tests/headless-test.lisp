(in-package #:tui-backend-terminal/tests)

;;; A small app: a counter, a log of what it received, and the size.

(defclass app () ())
(defstruct model (count 0) (log '()) (cols 0) (rows 0))

(defmethod tui:tui-init ((p app)) (values (make-model) nil))

(defmethod tui:tui-update ((p app) m (msg tui:key-message))
  (case (tui:key-message-key msg)
    (:equal (incf (model-count m)))
    (:minus (decf (model-count m)))
    (:q (return-from tui:tui-update (values m :quit)))
    (:x (when (member :ctrl (tui:key-message-modifiers msg)) (error "boom")))
    (t (push (format nil "key ~(~A~)~@[ ~A~]" (tui:key-message-key msg) (tui:key-message-text msg))
             (model-log m))))
  (values m nil))

(defmethod tui:tui-update ((p app) m (msg tui:mouse-message))
  (when (eq (tui:mouse-message-action msg) :press)
    (push (format nil "click ~D,~D" (tui:mouse-message-x msg) (tui:mouse-message-y msg))
          (model-log m)))
  (values m nil))

(defmethod tui:tui-update ((p app) m (msg tui:paste-message))
  (push (format nil "paste ~A" (tui:paste-message-text msg)) (model-log m))
  (values m nil))

(defmethod tui:tui-update ((p app) m (msg tui:resize-message))
  (setf (model-cols m) (tui:resize-message-cols msg) (model-rows m) (tui:resize-message-rows msg))
  (values m nil))

(defmethod tui:tui-update ((p app) m msg) (declare (ignore msg)) (values m nil))

(defmethod tui:tui-view ((p app) m canvas)
  (tui:draw-box canvas 0 0 (tui:canvas-cols canvas) (tui:canvas-rows canvas) :title "app")
  (tui:draw-text canvas 2 1 (format nil "count ~D  size ~Dx~D" (model-count m)
                                    (tui:canvas-cols canvas) (tui:canvas-rows canvas)))
  (loop for line in (model-log m) for y from 2 below (1- (tui:canvas-rows canvas))
        do (tui:draw-text canvas 2 y line)))

(deftest keys-drive-the-app
  (do-emulators (name backend)
    (let ((tui (h:make-headless-tui (make-instance 'app) :cols 30 :rows 8 :terminal-backend backend)))
      (ok (h:tui-wait-for tui "count 0") name)
      (h:tui-type tui "++")
      (ok (h:tui-wait-for tui "count 2") name)
      (h:tui-press tui :arrow-up)
      (ok (h:tui-wait-for tui "key arrow-up") name)
      (h:tui-type tui "q")
      (ok (= 2 (model-count (h:tui-result tui))) name))))

(deftest resize-redraws
  (do-emulators (name backend)
    (let ((tui (h:make-headless-tui (make-instance 'app) :cols 30 :rows 6 :terminal-backend backend)))
      (ok (h:tui-wait-for tui "size 30x6") name)
      (h:tui-resize tui 40 7)
      (ok (h:tui-wait-for tui "size 40x7") name)
      (ok (= 40 (length (first (h:tui-screen tui)))) name)
      (h:tui-stop tui))))

(deftest mouse-and-paste
  (do-emulators (name backend)
    (let ((tui (h:make-headless-tui (make-instance 'app) :cols 30 :rows 8 :terminal-backend backend
                                                         :mouse t)))
      (h:tui-wait-for tui "count 0")
      (h:tui-click tui 5 3)
      (ok (h:tui-wait-for tui "click 5,3") name)
      (h:tui-paste tui "hi there")
      (ok (h:tui-wait-for tui "paste hi there") name)
      (h:tui-stop tui))))

(deftest program-errors-surface-and-restore
  (do-emulators (name backend)
    (let ((tui (h:make-headless-tui (make-instance 'app) :cols 30 :rows 6 :terminal-backend backend)))
      (h:tui-wait-for tui "count 0")
      (h:tui-press tui :x :text "x" :modifiers '(:ctrl))
      (ok (signals (h:tui-result tui) 'simple-error) name)
      ;; run-tui restored the terminal on the way out.
      (ng (tp:terminal-mode (h:headless-tui-terminal tui) :bracketed-paste) name)
      (ng (tp:terminal-mode (h:headless-tui-terminal tui) :alt-screen-save-cursor-clear) name))))

;;; OPEN-HEADLESS-TUI (#2): the caller starts the loop.

(defun run-open (tui &rest options)
  "RUN-TUI an APP on TUI's backend, on this thread. → the final model."
  (apply #'tui:run-tui (make-instance 'app) :backend (h:headless-tui-backend tui) options))

(deftest the-caller-runs-the-loop
  (do-emulators (name backend)
    (let* ((tui (h:open-headless-tui :cols 30 :rows 8 :terminal-backend backend))
           (loop-thread (bt2:make-thread (lambda () (run-open tui :mouse t)) :name "caller loop")))
      (ok (h:tui-wait-for tui "count 0") name)
      (h:tui-type tui "++")
      (ok (h:tui-wait-for tui "count 2") name)
      (h:tui-press tui :arrow-up)
      (ok (h:tui-wait-for tui "key arrow-up") name)
      (ok (h:tui-running-p tui) name)
      (h:tui-hang-up tui)
      (ok (= 2 (model-count (bt2:join-thread loop-thread))) name)
      (ng (h:tui-running-p tui) name))))

(deftest input-given-before-the-loop
  (testing "one thread is enough: the input, its end, then the loop"
    (do-emulators (name backend)
      (let ((tui (h:open-headless-tui :cols 30 :rows 8 :terminal-backend backend)))
        (h:tui-type tui "+++")
        (h:tui-hang-up tui)
        (ok (= 3 (model-count (run-open tui :alt-screen nil))) name)
        (ok (search "count 3" (format nil "~{~a~}" (h:tui-screen tui))) name)))))

(deftest stopping-a-loop-of-the-caller
  (do-emulators (name backend)
    (let* ((tui (h:open-headless-tui :cols 30 :rows 8 :terminal-backend backend))
           (loop-thread (bt2:make-thread (lambda () (run-open tui)) :name "caller loop")))
      (h:tui-wait-for tui "count 0")
      (let ((start (get-internal-real-time)))
        (ok (null (h:tui-stop tui)) name)
        (ok (< (- (get-internal-real-time) start) (* 4 internal-time-units-per-second))
            "the end of the loop is seen, not the timeout"))
      (ok (= 0 (model-count (bt2:join-thread loop-thread))) "the model is the caller's"))))

(deftest an-error-in-a-loop-of-the-caller
  (do-emulators (name backend)
    (let ((tui (h:open-headless-tui :cols 30 :rows 6 :terminal-backend backend)))
      (h:tui-press tui :x :text "x" :modifiers '(:ctrl))
      (ok (signals (run-open tui) 'simple-error) name)
      (ng (h:tui-running-p tui) name))))

;;; BACKEND-WAKE (#3). The reads below ask for 5 s: one that returns at once
;;; was woken, whatever the machine's load.

(defun lisp-emulator ()
  (funcall (cdr (assoc "lisp" *emulators* :test #'string=))))

(defun wake-backend ()
  (make-instance 'h:terminal-tui-backend
                 :terminal (tp:make-terminal :cols 10 :rows 2 :backend (lisp-emulator))))

(defun timed-read (backend &optional (timeout 5))
  "→ (values octets seconds)"
  (let* ((start (get-internal-real-time))
         (octets (tui:backend-read backend :timeout timeout)))
    (values octets (/ (- (get-internal-real-time) start) internal-time-units-per-second))))

(deftest a-wake-ends-the-running-read
  (let* ((b (wake-backend))
         (waker (bt2:make-thread (lambda () (sleep 0.2) (tui:backend-wake b)))))
    (multiple-value-bind (octets seconds) (timed-read b)
      (ok (equalp octets #()) "empty, not end of input")
      (ok (< 0.1 seconds 3) (format nil "returned after ~,3F s" seconds)))
    (bt2:join-thread waker)))

(deftest a-wake-before-the-read-is-kept
  (let ((b (wake-backend)))
    (loop repeat 3 do (tui:backend-wake b))
    (multiple-value-bind (octets seconds) (timed-read b)
      (ok (equalp octets #()))
      (ok (< seconds 3) "the next read returns at once"))
    (ok (>= (nth-value 1 (timed-read b 0.2)) 0.15) "several wakes count as one")))

(deftest a-read-with-input-uses-up-the-wake
  ;; A wake left over from it would make the next read look like a timeout, which
  ;; cuts a half-received key short.
  (let ((tui (h:make-headless-tui (make-instance 'app) :cols 30 :rows 6
                                                       :terminal-backend (lisp-emulator))))
    (h:tui-type tui "q")
    (h:tui-result tui)
    ;; The program is over; its backend still takes input.
    (let ((b (h:headless-tui-backend tui)))
      (h:tui-type tui "ab")
      (tui:backend-wake b)
      (ok (equalp (timed-read b) (map 'vector #'char-code "ab")) "input goes first")
      (ok (>= (nth-value 1 (timed-read b 0.2)) 0.15) "the next read waits"))
    (h:tui-stop tui)
    (tui:backend-wake (h:headless-tui-backend tui))
    (ok (null (timed-read (h:headless-tui-backend tui))) "a wake does not hide the end of input")))

(defclass pinger () ((sent :initform nil :accessor pinger-sent)
                     (delays :initform '() :accessor pinger-delays)))

(defmethod tui:tui-init ((p pinger))
  (values 0 (tui:task (lambda ()
                        (dotimes (i 20 :done)
                          (sleep 0.063)
                          (tui:tui-send (list :ping (get-internal-real-time))))))))

(defmethod tui:tui-update ((p pinger) model message)
  (typecase message
    ((eql :done) (values model :quit))
    (cons (push (/ (- (get-internal-real-time) (second message))
                   (/ internal-time-units-per-second 1000))
                (pinger-delays p))
          (values (1+ model) nil))
    (t (values model nil))))

(defmethod tui:tui-view ((p pinger) model canvas)
  (tui:draw-text canvas 0 0 (format nil "~D" model)))

(deftest a-sent-message-is-handled-without-the-poll
  (let* ((pinger (make-instance 'pinger))
         (tui (h:make-headless-tui pinger :cols 10 :rows 2 :terminal-backend (lisp-emulator))))
    (ok (eql 20 (h:tui-result tui :timeout 30)))
    (let* ((delays (sort (copy-list (pinger-delays pinger)) #'<))
           (median (nth 10 delays)))
      (format t "~&tui-send to tui-update, ms: min ~,2F median ~,2F max ~,2F~%"
              (first delays) median (first (last delays)))
      ;; The poll alone gives about 25 ms (0 to 50).
      (ok (< median 15) (format nil "median ~,2F ms" median)))))

;;; The renderer, checked by both emulators (tui-protocol's own tests use only
;;; the pure-Lisp one).

(deftest renderer-matches-every-emulator
  (do-emulators (name backend)
    (tp:with-terminal (term :backend backend :cols 24 :rows 4)
      (let ((c (tui:make-canvas 24 4)))
        (tui:draw-box c 0 0 24 4 :title "both" :style (tp:make-style :foreground (tp:make-rgb 1 2 3)))
        (tui:draw-text c 2 1 "日本 wide" :style (tp:make-style :bold t :underline :curly))
        (tui:draw-text c 2 2 "link" :style (tp:make-style :hyperlink "https://x.test/"))
        (tp:terminal-feed term (tui:render-full c))
        (let ((cells (getf (tp:terminal-snapshot term) :cells)))
          (ok (loop for y below 4
                    always (loop for x below 24
                                 always (equalp (aref (aref cells y) x) (tui:canvas-cell c x y))))
              name))))))
