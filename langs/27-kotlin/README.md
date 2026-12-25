# Kotlin

Needs Java 17 or newer (https://adoptium.net). The release has `calc.jar` with the Kotlin runtime
packed in.

To build the jar, get the compiler from https://kotlinlang.org/docs/command-line.html:

    kotlinc calc.kt -include-runtime -d calc.jar
