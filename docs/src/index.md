# JustInline.jl

[Julia](https://julialang.org/) interface for [JIL](https://sourcesup.renater.fr/projects/jil/), the library for fast computations with straight-line programs.

## Installation

JustInline.jl requires [Julia](https://julialang.org/downloads/) 1.6 or newer.
Use the current `master` branch of JustInline.jl:

```julia-repl
julia> using Pkg
julia> Pkg.add(url="https://src.koda.cnrs.fr/ODELIX/JustInline.jl.git", rev="master")
julia> using JustInline
```

To update JustInline.jl to the latest version, re-run the above commands and restart Julia if the JustInline package was loaded before.

## Example usage

Record the trace of a generic execution of a Julia function `f` to an SLP `p`:

```julia
f(x,y) = 3*x*y + 8*(x+y)
using JustInline
R64 = get_r64_domain()
recorder_start(R64)
in_ = input_variables(2)
out = output_variables(1)
out[1] = f(in_[1], in_[2])
p = recorder_end(out)
```

Next, JIT compile the SLP `p` to a map `f_jit`, and apply it to a vector `z`:

```julia
f_jit = as_jit(p)
z = as_object([object(2, R64), object(-2, R64)])
apply(f_jit, z)
```
## Types

```@autodocs
Modules = [JustInline]
Order = [:type]
```

## Functions

```@autodocs
Modules = [JustInline]
Order = [:function]
```
