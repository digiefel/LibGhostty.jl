"""
    LibGhostty

Julia bindings for libghostty-vt, the terminal emulator library of Ghostty. A *terminal
emulator* reads the bytes that programs write to a terminal, with their escape sequences, and
keeps the resulting screen: the text and style of each cell, the scrollback, the cursor and the
modes that programs set.

```julia
using LibGhostty
terminal = Terminal(80, 24)
write(terminal, "\\e[1mhello\\e[0m\\r\\n")
text(terminal)                 # "hello"
saved = snapshot(terminal)     # the complete state, as bytes
copy = restore(saved)          # a new terminal with the same state
```

The submodule `LibGhostty.C` holds the generated bindings of the whole C API, one Julia function
for each C function, for anything that the functions above do not cover.
"""
module LibGhostty

using Artifacts: artifact_hash, find_artifacts_toml

export Terminal, resize, responses!, title, folder, text, snapshot, restore

library_path() =
    Sys.iswindows() ? ("bin", "ghostty-vt.dll") :
    Sys.isapple() ? ("lib", "libghostty-vt.dylib") : ("lib", "libghostty-vt.so")

"""
The path of the shared library libghostty-vt in the `libghostty_vt` artifact. `__init__` sets it
when the package loads, so that a moved depot or a bundle made by `juliac` still finds it.
"""
libghostty_vt::String = ""

include("C.jl")

# The hash of the artifact for this platform, read from Artifacts.toml when the package compiles.
const ARTIFACT = artifact_hash("libghostty_vt", find_artifacts_toml(@__FILE__))

# Look in each depot, as `artifact"libghostty_vt"` does. The macro also reads Artifacts.toml again
# at run time, which a program compiled with `juliac --trim` cannot do.
function __init__()
    ARTIFACT === nothing && error("libghostty-vt has no build for this platform")
    for depot in DEPOT_PATH
        folder = joinpath(depot, "artifacts", string(ARTIFACT))
        if isdir(folder)
            global libghostty_vt = joinpath(folder, library_path()...)
            return
        end
    end
    error("the artifact libghostty_vt $(ARTIFACT) is not installed; run `using Pkg; Pkg.instantiate()`")
end

"""
    GhosttyError(result, call)

A libghostty-vt function returned the error code `result` when `call` called it.
"""
struct GhosttyError <: Exception
    result::C.GhosttyResult
    call::Symbol
end

Base.showerror(io::IO, error::GhosttyError) =
    print(io, "libghostty-vt returned ", error.result, " in ", error.call)

function check(result::C.GhosttyResult, call::Symbol)
    result == C.GHOSTTY_SUCCESS || throw(GhosttyError(result, call))
    return nothing
end

"""
    version() -> VersionNumber

The version of the loaded libghostty-vt.
"""
function version()
    info = Ref{C.GhosttyString}()
    check(C.ghostty_build_info(C.GHOSTTY_BUILD_INFO_VERSION_STRING, info), :ghostty_build_info)
    return VersionNumber(unsafe_string(info[].ptr, info[].len))
end

"""
    Terminal(columns, rows; scrollback_bytes = nothing, continuation_bytes = 1 << 20)

A terminal emulator with a screen of `columns` × `rows` cells. Write the output of a program to
it with `write`; read the screen back with [`text`](@ref), [`title`](@ref) and
[`folder`](@ref), and save it with [`snapshot`](@ref).

`scrollback_bytes` limits the memory of the scrollback, the lines that scrolled off the top of
the screen; `nothing` keeps libghostty-vt's default of 10,000 bytes, which is about one page of
history. `continuation_bytes` is the longest unfinished escape sequence that the terminal keeps,
so that a snapshot taken between two writes that split a sequence still restores it.

When a program asks the terminal a question, for example the cursor position, libghostty-vt
writes the answer for the program. The terminal collects these bytes; take them with
[`responses!`](@ref) and send them to the program.

A terminal must be used by one task at a time. `close` frees it; so does the garbage collector.
"""
mutable struct Terminal
    handle::C.GhosttyTerminal
    responses::Vector{UInt8}
    function Terminal(handle::C.GhosttyTerminal)
        terminal = new(handle, UInt8[])
        finalizer(close, terminal)
        respond_to(terminal)
        return terminal
    end
end

function Terminal(
    columns::Integer, rows::Integer;
    scrollback_bytes::Union{Nothing,Integer} = nothing,
    continuation_bytes::Integer = 1 << 20,
)
    handle = Ref{C.GhosttyTerminal}()
    check(C.ghostty_terminal_new(C_NULL, handle, columns, rows), :ghostty_terminal_new)
    terminal = Terminal(handle[])
    if scrollback_bytes !== nothing
        set(terminal, C.GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, Ref{Csize_t}(scrollback_bytes))
    end
    set(terminal, C.GHOSTTY_TERMINAL_OPT_CONTINUATION_MAX_BYTES, Ref{Csize_t}(continuation_bytes))
    return terminal
end

function set(terminal::Terminal, option::C.GhosttyTerminalOption, value)
    GC.@preserve value begin
        pointer = value isa Ptr ? value : Base.unsafe_convert(Ptr{Cvoid}, value)
        check(C.ghostty_terminal_set(terminal.handle, option, pointer), :ghostty_terminal_set)
    end
end

function write_pty(::C.GhosttyTerminal, userdata::Ptr{Cvoid}, data::Ptr{UInt8}, length::Csize_t)
    terminal = unsafe_pointer_to_objref(userdata)::Terminal
    append!(terminal.responses, unsafe_wrap(Array, data, length))
    return nothing
end

function respond_to(terminal::Terminal)
    callback = @cfunction(write_pty, Cvoid, (C.GhosttyTerminal, Ptr{Cvoid}, Ptr{UInt8}, Csize_t))
    set(terminal, C.GHOSTTY_TERMINAL_OPT_USERDATA, pointer_from_objref(terminal))
    set(terminal, C.GHOSTTY_TERMINAL_OPT_WRITE_PTY, callback)
end

function Base.close(terminal::Terminal)
    if terminal.handle != C_NULL
        C.ghostty_terminal_free(terminal.handle)
        terminal.handle = C_NULL
    end
    return nothing
end

function Base.unsafe_convert(::Type{C.GhosttyTerminal}, terminal::Terminal)
    terminal.handle == C_NULL && throw(ArgumentError("the terminal is closed"))
    return terminal.handle
end

"""
    write(terminal::Terminal, output) -> Int

Read `output`, the bytes that a program wrote, and update the screen. A write may stop in the
middle of an escape sequence; the next write continues it.
"""
function Base.write(terminal::Terminal, output::Union{AbstractVector{UInt8},String})
    GC.@preserve terminal output begin
        handle = Base.unsafe_convert(C.GhosttyTerminal, terminal)
        C.ghostty_terminal_vt_write(handle, pointer(output), sizeof(output))
    end
    return sizeof(output)
end

"""
    responses!(terminal) -> Vector{UInt8}

Take the bytes that the terminal wrote to answer the program's questions since the last call.
"""
function responses!(terminal::Terminal)
    taken = copy(terminal.responses)
    empty!(terminal.responses)
    return taken
end

"""
    resize(terminal, columns, rows)

Change the size of the screen. Lines that no longer fit go to the scrollback.
"""
function resize(terminal::Terminal, columns::Integer, rows::Integer)
    handle = Base.unsafe_convert(C.GhosttyTerminal, terminal)
    check(C.ghostty_terminal_resize(handle, columns, rows, 0, 0), :ghostty_terminal_resize)
end

function get(terminal::Terminal, data::C.GhosttyTerminalData, ::Type{T}) where {T}
    value = Ref{T}()
    handle = Base.unsafe_convert(C.GhosttyTerminal, terminal)
    check(C.ghostty_terminal_get(handle, data, value), :ghostty_terminal_get)
    return value[]
end

function get_string(terminal::Terminal, data::C.GhosttyTerminalData)
    value = get(terminal, data, C.GhosttyString)
    return value.len == 0 ? "" : unsafe_string(value.ptr, value.len)
end

"""
    size(terminal) -> (columns, rows)
"""
Base.size(terminal::Terminal) = (
    Int(get(terminal, C.GHOSTTY_TERMINAL_DATA_COLS, UInt16)),
    Int(get(terminal, C.GHOSTTY_TERMINAL_DATA_ROWS, UInt16)),
)

"""
    title(terminal) -> String

The title that the program set with an escape sequence, or `""`.
"""
title(terminal::Terminal) = get_string(terminal, C.GHOSTTY_TERMINAL_DATA_TITLE)

"""
    folder(terminal) -> String

The working folder that the shell reported with OSC 7, as the URL it sent, for example
`"file://host/home/user"`, or `""` if it reported none.
"""
folder(terminal::Terminal) = get_string(terminal, C.GHOSTTY_TERMINAL_DATA_PWD)

const FORMATS = (plain = C.GHOSTTY_FORMATTER_FORMAT_PLAIN, vt = C.GHOSTTY_FORMATTER_FORMAT_VT,
    html = C.GHOSTTY_FORMATTER_FORMAT_HTML)

"""
    text(terminal; format = :plain) -> String

The screen and its scrollback as text. `format` is `:plain` for the characters alone, `:vt` for
the characters with the escape sequences that reproduce their style, or `:html`.
"""
function text(terminal::Terminal; format::Symbol = :plain)
    formatter = Ref{C.GhosttyFormatter}()
    handle = Base.unsafe_convert(C.GhosttyTerminal, terminal)
    check(C.ghostty_formatter_terminal_new(C_NULL, formatter, handle), :ghostty_formatter_terminal_new)
    try
        emit = Ref(getfield(FORMATS, format))
        GC.@preserve emit check(
            C.ghostty_formatter_set(formatter[], C.GHOSTTY_FORMATTER_OPT_EMIT, emit),
            :ghostty_formatter_set)
        return String(allocated(:ghostty_formatter_format_alloc) do bytes, length
            C.ghostty_formatter_format_alloc(formatter[], C_NULL, bytes, length)
        end)
    finally
        C.ghostty_formatter_free(formatter[])
    end
end

# Call `allocate(bytes, length)`, which makes libghostty-vt allocate a buffer, and copy it.
function allocated(allocate, call::Symbol)
    bytes = Ref{Ptr{UInt8}}(C_NULL)
    length = Ref{Csize_t}(0)
    check(allocate(bytes, length), call)
    try
        return copy(unsafe_wrap(Array, bytes[], length[]))
    finally
        C.ghostty_free(C_NULL, bytes[], length[])
    end
end

"""
    snapshot(terminal) -> Vector{UInt8}

The complete state of the terminal as bytes: screen, scrollback, cursor, modes, colors, title
and any unfinished escape sequence. [`restore`](@ref) makes a terminal from them. The format of
these bytes can change between versions of libghostty-vt.
"""
function snapshot(terminal::Terminal)
    handle = Base.unsafe_convert(C.GhosttyTerminal, terminal)
    return allocated(:ghostty_snapshot_encode_alloc) do bytes, length
        C.ghostty_snapshot_encode_alloc(handle, C_NULL, bytes, length)
    end
end

"""
    restore(snapshot::AbstractVector{UInt8}; scrollback_bytes = nothing, continuation_bytes = 1 << 20) -> Terminal

A new terminal with the state saved in `snapshot`, which [`snapshot`](@ref) made. The program
of the old terminal is not part of it: whatever writes to the new terminal next continues on
the restored screen. The keywords are those of [`Terminal`](@ref), as the snapshot does not
hold them.
"""
function restore(saved::AbstractVector{UInt8};
    scrollback_bytes::Union{Nothing,Integer} = nothing, continuation_bytes::Integer = 1 << 20)
    decoder = Ref{C.GhosttySnapshotDecoder}()
    GC.@preserve saved begin
        check(C.ghostty_snapshot_decoder_new_buf(C_NULL, decoder, pointer(saved), sizeof(saved)),
            :ghostty_snapshot_decoder_new_buf)
        try
            retain = Ref(true)
            limit = Ref{Csize_t}(continuation_bytes)
            GC.@preserve retain limit begin
                C.ghostty_snapshot_decoder_set(decoder[],
                    C.GHOSTTY_SNAPSHOT_DECODER_OPT_MAX_CONTINUATION_BYTES, limit)
                C.ghostty_snapshot_decoder_set(decoder[],
                    C.GHOSTTY_SNAPSHOT_DECODER_OPT_RETAIN_CONTINUATION, retain)
            end
            handle = Ref{C.GhosttyTerminal}()
            check(C.ghostty_snapshot_decoder_decode(decoder[], handle),
                :ghostty_snapshot_decoder_decode)
            terminal = Terminal(handle[])
            if scrollback_bytes !== nothing
                set(terminal, C.GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, Ref{Csize_t}(scrollback_bytes))
            end
            return terminal
        finally
            C.ghostty_snapshot_decoder_free(decoder[])
        end
    end
end

end
