# Write Artifacts.toml for the tarballs that build/build.sh made:
#
#     julia build/artifacts.jl FOLDER URL [--install]
#
# FOLDER holds the files `libghostty-vt-<platform>.tar.gz`, and URL is the address of the release
# where Pkg downloads them. Each artifact gets the hash of its files, by which Pkg finds an
# installed copy, and the SHA-256 of its tarball, which Pkg checks after a download. With
# `--install`, the script also unpacks the tarball of this machine into the depot, so that the
# tests can run before the release exists.
using Base.BinaryPlatforms, SHA, TOML, Tar
using Pkg.Artifacts: artifact_exists, create_artifact

folder, url = ARGS[1], ARGS[2]
install = "--install" in ARGS

# The hash of the files inside a tarball, computed as git computes the hash of a folder.
tree_hash(file) = Tar.tree_hash(IOBuffer(read(`gzip -dc $file`)))

const PLATFORMS = Dict(
    "x86_64-linux-gnu" => Platform("x86_64", "linux"; libc = "glibc"),
    "aarch64-linux-gnu" => Platform("aarch64", "linux"; libc = "glibc"),
    "x86_64-apple-darwin" => Platform("x86_64", "macos"),
    "aarch64-apple-darwin" => Platform("aarch64", "macos"),
    "x86_64-w64-mingw32" => Platform("x86_64", "windows"),
    "aarch64-w64-mingw32" => Platform("aarch64", "windows"),
)

function entry(name, platform)
    file = joinpath(folder, "libghostty-vt-$name.tar.gz")
    hash = tree_hash(file)
    if install && platforms_match(platform, HostPlatform()) && !artifact_exists(Base.SHA1(hash))
        made = create_artifact(dir -> Tar.extract(`gzip -dc $file`, dir))
        string(made) == hash || error("the unpacked artifact has hash $made, not $hash")
    end
    return merge(
        Dict{String,Any}(
            "git-tree-sha1" => hash,
            "download" => [Dict("url" => "$url/$(basename(file))", "sha256" => bytes2hex(open(sha256, file)))],
        ),
        Dict(k => v for (k, v) in tags(platform) if k != "julia_version"),
    )
end

built = sort!([p for p in PLATFORMS if isfile(joinpath(folder, "libghostty-vt-$(first(p)).tar.gz"))]; by = first)
artifacts = Dict("libghostty_vt" => [entry(name, platform) for (name, platform) in built])
open(io -> TOML.print(io, artifacts; sorted = true), joinpath(dirname(@__DIR__), "Artifacts.toml"), "w")
