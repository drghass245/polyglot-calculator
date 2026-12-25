# XSLT 3.0

A stylesheet that does arithmetic. The parser is recursive descent, and each function returns a map
with the value and the position of the next token.

XSLT can't read the keyboard, so `run.sh` and `run.bat` save the input to a temporary file. It goes
in as a hex dump because XML doesn't allow every byte.

Needs Java (https://adoptium.net) and Saxon-HE. The release has Saxon in `lib/`; on Debian and
Ubuntu there is also `sudo apt install libsaxonhe-java`.
