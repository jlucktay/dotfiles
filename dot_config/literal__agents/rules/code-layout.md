# Code layout

- In every language, put one blank line before each control-flow statement: a branch (`if`, `case`, `switch`, `match`, `select`), a loop (`for`, `while`, `until`) or a jump (`return`, `exit`, `break`, `continue`, `goto`, `throw`, `raise`). That includes a check on a value assigned on the line above, such as Go's `if err != nil`.
- The first statement of a block sits directly under its opener (`{`, `then`, `do`, `:`, the function signature), with only comment lines between them. Continuation clauses (`else`, `elif`, `catch`, `except`, `finally` and `case` arms) follow the line above directly.
- Apply this layout to the lines being written or edited, and leave untouched code as it stands.
- A repo's documented style, linter or formatter takes precedence over this layout.
