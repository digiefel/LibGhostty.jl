# Generate src/C.jl, the Julia bindings of every function and type in libghostty-vt's C headers.
#
#     julia --project=gen gen/generator.jl path/to/include
#
# The argument is the `include` folder that `zig build -Demit-lib-vt` installs.
using Clang.Generators

include_dir = normpath(ARGS[1])
headers = [joinpath(include_dir, "ghostty", "vt.h")]
options = load_options(joinpath(@__DIR__, "generator.toml"))
args = get_default_args()
push!(args, "-I$include_dir")
cd(@__DIR__) do
    context = create_context(headers, args, options)
    build!(context)
end
