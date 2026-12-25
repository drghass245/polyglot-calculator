# Scala

Needs Java 17 or newer (https://adoptium.net). The release has the compiled classes and the Scala
library in `lib/`.

To compile it, get Scala 3 from https://www.scala-lang.org/download and run
`scalac -d classes calc.scala`. The `scala3-library` and `scala-library` jars have to be copied to
`lib/`.
