# A program that uses LibGhostty, for checking that `juliac --trim=safe` compiles the package:
#
#     julia --project=JULIAC -m JuliaC --output-exe app --trim=safe --experimental --bundle bundle \
#         --project=test/trim test/trim/app.jl
#     bundle/bin/app
using LibGhostty
function @main(args::Vector{String})::Cint
    terminal = Terminal(20, 5; scrollback_bytes = 1 << 20)
    write(terminal, "\e]0;title\a\e[1mhello\e[0m\r\n\e[6n")
    restored = restore(snapshot(terminal))
    resize(restored, 30, 6)
    text(restored) == "hello" || return 1
    title(restored) == "title" || return 2
    size(restored) == (30, 6) || return 3
    String(responses!(terminal)) == "\e[2;1R" || return 4
    occursin("\e[1m", text(restored; format = :vt)) || return 5
    try
        restore(UInt8[1, 2, 3])
        return 6
    catch error
        error isa LibGhostty.GhosttyError || return 7
    end
    println(Core.stdout, "LibGhostty works in a trimmed program")
    return 0
end
