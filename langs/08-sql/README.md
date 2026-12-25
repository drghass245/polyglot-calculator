# SQL (SQLite)

The whole calculator is one query: a recursive CTE that runs the shunting-yard algorithm with JSON
arrays as stacks. SQL has no way to read the keyboard, so `run.sh` and `run.bat` write what you
type to a temporary file and pass it to `sqlite3`.

- Linux: `sudo apt install sqlite3`
- Windows: sqlite-tools from https://sqlite.org/download.html, with `sqlite3.exe` on PATH
