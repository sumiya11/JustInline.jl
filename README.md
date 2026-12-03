# JustInline.jl

[Julia](https://julialang.org/) interface for [JIL](https://sourcesup.renater.fr/projects/jil/), the library for fast computations with straight-line programs.

## Installation

JustInline.jl requires [Julia](https://julialang.org/downloads/) 1.6 or newer.
This fork's `sasha` branch contains the parameter homotopy interface and recording
lifetime fixes.
The compiled native JIL library is installed automatically through `JIL_jll`.

```julia-repl
julia> using Pkg
julia> Pkg.add(url="https://github.com/sumiya11/JustInline.jl.git", rev="sasha")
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

Recording variables belong to one recording and are released by `recorder_end`.
The resulting SLP `p` remains valid; using an old recording variable raises an
`ArgumentError`. The wrapper retains all recording temporaries until that point,
so garbage collection cannot release them during a later recording.

Next, JIT compile the SLP `p` to a map `f_jit`, and apply it to a vector `z`:

```julia
f_jit = as_jit(p)
z = as_object([object(2, R64), object(-2, R64)])
apply(f_jit, z)
```

## Parameter homotopy interface

The optional higher-level syntax is implemented in `src/highlevel.jl` and loaded
with the package. It uses JIL's native scalar tracker and adds no dependencies.

```julia
using JustInline
@var v[1:2] z[1:2]
F(x) = [x[1]^3, x[2]^3, x[1]*x[2]]
H = System(F(v)[1:2] .- z; variables=v, parameters=z)
x = ComplexF64[1, 1]
V = [[1, 1], [-1+im, -1-im], [-1-im, -1+im], [1, 1]]
for (a, b) in zip(V[1:3], V[2:4])
    x .= track(H, x; from=a, to=b)
end
@assert maximum(abs.(x .- 1)) > 1
@assert maximum(abs.(F(x) .- 1)) < 1e-10
```

`@var` declares scalars or one-dimensional arrays. Expressions support `+`, `-`,
`*`, `/`, and nonnegative integer powers, preserving their expression structure.
`System` requires one equation per unknown and explicit variable/parameter lists.
`track` lifts the straight segment between parameter vectors, returns a new
`Vector{ComplexF64}`, and checks the starting residual, final time, and final
residual using an absolute `tol` (default `1e-10`). Use regular starting points
and paths avoiding singularities; this numerical check is not a certificate.
Each call records a fresh homotopy. The original low-level API remains available.
