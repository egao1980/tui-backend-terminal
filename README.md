# tui-backend-terminal

Headless [`tui-protocol`](https://github.com/egao1980/tui-protocol) backend: the "terminal" is any [`terminal-protocol`](https://github.com/egao1980/terminal-protocol) emulator (ghostty or pure Lisp). Use it to test TUIs, drive them from agents, or embed one TUI inside another program.

```lisp
(let ((tui (tui-backend-terminal:make-headless-tui (make-instance 'my-app) :cols 80 :rows 24)))
  (tui-backend-terminal:tui-wait-for tui "Ready")
  (tui-backend-terminal:tui-type tui "hello")
  (tui-backend-terminal:tui-press tui :enter)
  (tui-backend-terminal:tui-press tui :arrow-down :modifiers '(:shift))
  (tui-backend-terminal:tui-click tui 10 3)           ; for programs started with :mouse t
  (tui-backend-terminal:tui-resize tui 100 30)
  (tui-backend-terminal:tui-screen tui)               ; ⇒ ("┌─ my app ─…" …)
  (tui-backend-terminal:tui-stop tui))                ; ⇒ the final model
```

- The program runs on its own thread with `run-tui`.
- Everything it writes goes through the emulator, and the emulator's replies come back as input.
- Keys, mouse, paste and focus are encoded by the emulator in its live modes, so the program receives exactly the bytes a real terminal would send.
- A `tui-send` from another thread is handled at once (`tui:backend-wake`), not at the next poll of the input.
- `tui-wait-for` / `tui-wait-until` poll the screen. A program error is re-signalled from the waiting call.

## A loop of your own (0.3.0)

`make-headless-tui` starts `run-tui` itself, on its own thread. When something else runs the loop (`ui-protocol`'s `run-ui`, or your own call of `run-tui`), open the terminal without a program:

```lisp
(let ((tui (tui-backend-terminal:open-headless-tui :cols 80 :rows 24)))
  (tui-backend-terminal:tui-type tui "hello")         ; kept until the loop reads it
  (tui-backend-terminal:tui-press tui :enter)
  (tui-backend-terminal:tui-hang-up tui)              ; the end of the input ends the loop
  (tui-protocol:run-tui (make-instance 'my-app) :alt-screen nil ; ⇒ the final model
                        :backend (tui-backend-terminal:headless-tui-backend tui))
  (tui-backend-terminal:tui-screen tui))              ; ⇒ what the program left there
```

- Everything above works on it: `tui-press`, `tui-click`, `tui-resize`, `tui-wait-for`, ... With the loop on another thread, use them while it runs.
- `tui-hang-up` only ends the input. `tui-stop` also waits for the end of the loop and closes the emulator; `tui-running-p` tells whether the loop has ended.
- The final model and an error of the program go to whoever called the loop, so `tui-stop` and `tui-result` answer NIL here.

The tests run the same app on both emulators. They also check that `tui-protocol`'s renderer reproduces a canvas cell for cell in ghostty as well as in the pure-Lisp emulator. `tui-backend-terminal/widgets/tests` runs the widgets of `tui-protocol/widgets` on the pure-Lisp emulator.

## License

MIT
