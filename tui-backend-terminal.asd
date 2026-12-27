(defsystem "tui-backend-terminal"
  :version "0.3.0"
  :description "Headless tui-protocol backend on any terminal-protocol emulator: drive and inspect TUIs in tests"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "tui-protocol" "0.5.0") ; BACKEND-WAKE
               "terminal-protocol" "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "backend")
               (:file "headless"))
  :in-order-to ((test-op (test-op "tui-backend-terminal/tests" "tui-backend-terminal/widgets/tests"))))

(defsystem "tui-backend-terminal/tests"
  :depends-on ("tui-backend-terminal" "terminal-backend-lisp" "terminal-backend-ghostty" "bordeaux-threads"
               (:version "rove" "0.15.1") (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "headless-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))

;;; tui-protocol/widgets end to end. Moved from tui-protocol 0.8.0, whose tests
;;; must not depend on this backend.
(defsystem "tui-backend-terminal/widgets/tests"
  :depends-on ("tui-backend-terminal" (:version "tui-protocol/widgets" "0.8.0") "terminal-backend-lisp"
               (:version "rove" "0.15.1") (:version "rove-fixtures" "0.1.2"))
  :pathname "tests/widgets"
  :serial t
  :components ((:file "package")
               (:file "widgets-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))
