# C#

Button interface in a single file, with no project file.

The release program runs without .NET installed. To build it, get the .NET 10 SDK
(https://dot.net or `sudo apt install dotnet-sdk-10.0`) and run

    dotnet publish calc.cs -o build

Native AOT needs a C linker as well: `clang` or `gcc` on Linux, the Visual Studio C++ build tools on Windows. `dotnet run calc.cs` works without one.
