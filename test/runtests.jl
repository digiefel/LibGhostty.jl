using LibGhostty
using Test

@testset "LibGhostty" begin
    @test LibGhostty.version() == v"1.0.1"

    @testset "a terminal keeps what a program writes" begin
        terminal = Terminal(20, 5; scrollback_bytes = 1 << 20)
        write(terminal, "\e]0;the title\a\e]7;file://host/tmp/folder\a\e[1mhello\e[0m\r\n")
        for i in 1:10
            write(terminal, "line $i\r\n")
        end
        @test size(terminal) == (20, 5)
        @test title(terminal) == "the title"
        @test folder(terminal) == "file://host/tmp/folder"
        # The scrollback keeps the lines that scrolled off the five rows of the screen.
        @test text(terminal) == join(["hello"; ["line $i" for i in 1:10]], "\n")
        @test occursin("\e[1m", text(terminal; format = :vt))
        @test occursin("<", text(terminal; format = :html))
        close(terminal)
        @test_throws ArgumentError text(terminal)
    end

    @testset "the terminal answers a program's questions" begin
        terminal = Terminal(20, 5)
        write(terminal, "ab\e[6n")
        @test String(responses!(terminal)) == "\e[1;3R"
        @test isempty(responses!(terminal))
    end

    @testset "a sequence split between two writes" begin
        terminal = Terminal(20, 5)
        write(terminal, "\e[3")
        write(terminal, "1mred")
        @test text(terminal) == "red"
    end

    @testset "a restored snapshot has the same state" begin
        terminal = Terminal(20, 5; scrollback_bytes = 1 << 20)
        for i in 1:30
            write(terminal, "line $i\r\n")
        end
        # A program switches to the alternate screen, as vim does, and the output stops in the
        # middle of an escape sequence.
        write(terminal, "\e]0;vim\a\e[?1049h\e[2J\e[Hediting\e[3")
        restored = restore(snapshot(terminal); scrollback_bytes = 1 << 20)
        @test text(restored) == text(terminal)
        @test title(restored) == "vim"
        @test size(restored) == size(terminal)
        # The unfinished sequence continues: 1m makes the text red.
        write(restored, "1mred\e[0m")
        @test occursin("\e[38;5;1mred", text(restored; format = :vt))
        # Leaving the alternate screen brings back the 30 lines.
        write(restored, "\e[?1049l")
        @test startswith(text(restored), "line 1\nline 2\n")
        @test occursin("line 30", text(restored))
    end

    @testset "resize" begin
        terminal = Terminal(20, 5)
        resize(terminal, 40, 10)
        @test size(terminal) == (40, 10)
    end

    @testset "a broken snapshot" begin
        @test_throws LibGhostty.GhosttyError restore(UInt8[1, 2, 3])
    end
end
