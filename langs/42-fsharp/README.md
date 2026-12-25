# F#

The release program runs without .NET installed. To build it: .NET 10 SDK from https://dot.net,
then `dotnet publish -o build`.

Native AOT needs a C linker as well: `clang` or `gcc` on Linux, the Visual Studio C++ build tools on Windows.
