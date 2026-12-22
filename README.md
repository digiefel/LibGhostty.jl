# LibGhostty.jl

Julia bindings for [libghostty-vt](https://github.com/ghostty-org/ghostty), the terminal emulator
library of Ghostty. A *terminal emulator* reads the bytes that programs write to a terminal, with
their escape sequences, and keeps the resulting screen: the text and style of each cell, the
scrollback, the cursor and the modes that programs set.

```julia
using LibGhostty
terminal = Terminal(80, 24; scrollback_bytes = 10 << 20)
write(terminal, "\e]0;build\a\e[1mhello\e[0m\r\n")
text(terminal)                 # "hello"
title(terminal)                # "build"
saved = snapshot(terminal)     # the complete state, as bytes
copy = restore(saved)          # a new terminal with the same state
```

| Function | What it does |
| --- | --- |
| `Terminal(columns, rows)` | Make a terminal with an empty screen. |
| `write(terminal, output)` | Read the bytes that a program wrote and update the screen. |
| `responses!(terminal)` | Take the bytes that the terminal wrote to answer the program, for example the cursor position. |
| `resize(terminal, columns, rows)` | Change the size of the screen. |
| `size`, `title`, `folder` | The screen size, the title, and the folder that the shell reported with OSC 7. |
| `text(terminal; format)` | The screen and scrollback as plain text, as text with escape sequences (`:vt`), or as HTML. |
| `snapshot(terminal)`, `restore(bytes)` | Save the complete state as bytes, and make a terminal from them. |

The submodule `LibGhostty.C` holds the bindings of the whole C API, one Julia function for each C
function, for anything that the functions above do not cover. The package also works in programs
compiled with `juliac --trim=safe`.

## How the library is built

```text
libghostty-vt 1.0.1 source ──zig build on one Linux machine──▶ libghostty-vt-<platform>.tar.gz
(release.files.ghostty.org)                                    for Linux, macOS and Windows,
                                                               x86-64 and ARM
                                       ──release v<version> of this repository──▶ Artifacts.toml
```

The workflow `.github/workflows/CI.yml` runs `build/build.sh`, tests the package on Linux, macOS
and Windows, and, when the version in Project.toml has no tag yet on `main`, publishes the
tarballs as a release and commits `Artifacts.toml`, from which Pkg downloads the library.

To build and test on your own machine, with Zig 0.17:

```sh
build/build.sh files
julia --project=build -e 'using Pkg; Pkg.instantiate()'
julia --project=build build/artifacts.jl files https://example.invalid --install
julia --project=test -e 'using Pkg; Pkg.instantiate()'
julia --project=test test/runtests.jl
```

`src/C.jl` is generated from the headers of libghostty-vt with Clang.jl. After a new version of
libghostty-vt, build it, then run `julia --project=gen gen/generator.jl <prefix>/include`.

## License

LibGhostty.jl is released under the [MIT license](LICENSE). The bindings in `src/C.jl` contain the
documentation from the headers of [Ghostty](https://github.com/ghostty-org/ghostty), which is under
the MIT license too, with its own copyright notice in [LICENSE.Ghostty](LICENSE.Ghostty).
