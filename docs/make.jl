using Documenter
using JustInline

makedocs(
    sitename = "JustInline",
    format = Documenter.HTML(;
                             repolink="https://src.koda.cnrs.fr/ODELIX/JustInline.jl",
                             size_threshold=400_000,
                             size_threshold_warn=400_000),
    modules = [JustInline],
    remotes = nothing,
)

# Documenter can also automatically deploy documentation to gh-pages.
# See "Hosting Documentation" and deploydocs() in the Documenter manual
# for more information.
#=deploydocs(
    repo = "<repository url>"
)=#
