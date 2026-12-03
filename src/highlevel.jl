# A small symbolic front end; recording and path tracking are performed by JIL.
export @var, Variable, System, track

abstract type SymbolicScalar end

struct Variable <: SymbolicScalar
    name::Symbol
end

struct ScalarExpression <: SymbolicScalar
    op::Function
    args::Tuple
end

Base.broadcastable(x::SymbolicScalar) = Ref(x)
Base.show(io::IO, x::Variable) = print(io, x.name)
function Base.show(io::IO, x::ScalarExpression)
    pending = Any[x]
    while !isempty(pending)
        node = pop!(pending)
        if node isa ScalarExpression
            print(io, node.op, "(")
            push!(pending, ")")
            for i in length(node.args):-1:1
                i < length(node.args) && push!(pending, ", ")
                push!(pending, node.args[i])
            end
        else
            print(io, node)
        end
    end
end

for op in (:+, :-, :*, :/)
    @eval begin
        Base.$op(a::SymbolicScalar, b::SymbolicScalar) = ScalarExpression($op, (a, b))
        Base.$op(a::SymbolicScalar, b::Number) = ScalarExpression($op, (a, b))
        Base.$op(a::Number, b::SymbolicScalar) = ScalarExpression($op, (a, b))
    end
end
Base.:+(x::SymbolicScalar) = x
Base.:-(x::SymbolicScalar) = ScalarExpression(-, (x,))
function Base.:^(x::SymbolicScalar, n::Integer)
    n >= 0 || throw(ArgumentError("Use a nonnegative integer exponent"))
    ScalarExpression(^, (x, n))
end
Base.literal_pow(::typeof(^), x::SymbolicScalar, ::Val{n}) where {n} = x^n

"""
    @var x y v[1:2] z[1:2]

Declare symbolic scalars or one-dimensional arrays. Expressions support
`+`, `-`, `*`, `/`, and nonnegative integer powers, without expanding products.
"""
macro var(declarations...)
    assignments, names = Any[], Any[]
    constructor = GlobalRef(@__MODULE__, :Variable)
    for d in declarations
        if d isa Symbol
            push!(assignments, :($d = $constructor($(QuoteNode(d)))))
            push!(names, d)
        elseif d isa Expr && d.head == :ref && length(d.args) == 2 && d.args[1] isa Symbol
            name, indices = d.args
            i = gensym(:i)
            push!(assignments, :($name = [$constructor(Symbol($(String(name)), "[", $i, "]"))
                                          for $i in $indices]))
            push!(names, name)
        else
            throw(ArgumentError("Expected a variable name or a declaration like x[1:2]"))
        end
    end
    esc(Expr(:block, assignments..., Expr(:tuple, names...)))
end

_symbols!(s, x::Variable) = push!(s, x)
function _symbols!(s, x::ScalarExpression)
    pending = Any[x]
    while !isempty(pending)
        node = pop!(pending)
        if node isa ScalarExpression
            append!(pending, reverse(node.args))
        else
            _symbols!(s, node)
        end
    end
end
function _symbols!(s, x::Number)
    isfinite(ComplexF64(x)) || throw(ArgumentError("Coefficients must be finite"))
end
_symbols!(s, x) = throw(ArgumentError("Expected a symbolic expression or number, got $(typeof(x))"))

"""
    System(equations; variables, parameters=Variable[])

A square system H(x,p) = 0, with explicit variable and parameter ordering.
All symbols in the equations must be declared in these two lists.
"""
struct System{E}
    equations::Vector{E}
    variables::Vector{Variable}
    parameters::Vector{Variable}
end

function System(equations; variables, parameters=Variable[])
    eqs, vars, pars = collect(equations), collect(variables), collect(parameters)
    all(v -> v isa Variable, [vars; pars]) || throw(ArgumentError("Expected variables from @var"))
    length(eqs) == length(vars) > 0 || throw(ArgumentError("Need one equation per unknown"))
    allunique([vars; pars]) || throw(ArgumentError("Variables and parameters must be distinct"))
    used = Set{Variable}()
    foreach(e -> _symbols!(used, e), eqs)
    issubset(used, Set([vars; pars])) || throw(ArgumentError("An equation contains an undeclared symbol"))
    System(eqs, vars, pars)
end

_value(x::Number, env, constant) = constant(x)
_value(x::Variable, env, constant) = env[x]
function _value(e::ScalarExpression, env, constant)
    # Evaluate children before their parent, without using the Julia call stack.
    pending = Tuple{Any, Bool}[(e, false)]
    values = Any[]
    while !isempty(pending)
        node, ready = pop!(pending)
        if !(node isa ScalarExpression)
            push!(values, _value(node, env, constant))
        elseif !ready
            push!(pending, (node, true))
            args = node.op === (^) ? (node.args[1],) : node.args
            for arg in reverse(args)
                push!(pending, (arg, false))
            end
        elseif node.op === (^)
            # Keep the exponent an integer; slp_variable has no ^ overload.
            x, n = pop!(values), node.args[2]
            y = constant(1)
            while n > 0
                isodd(n) && (y = y*x)
                n = n >> 1
                n > 0 && (x = x*x)
            end
            push!(values, y)
        else
            first = length(values) - length(node.args) + 1
            value = node.op(view(values, first:length(values))...)
            resize!(values, first - 1)
            push!(values, value)
        end
    end
    only(values)
end

function _values(H::System, x, p)
    env = Dict(zip([H.variables; H.parameters], [x; p]))
    [_value(e, env, ComplexF64) for e in H.equations]
end

# JIL's Complex(R64) layout matches Julia's ComplexF64; the constructor copies.
function _complex_object(v, tp)
    data = ComplexF64.(v)
    GC.@preserve data object(Ptr{Cvoid}(pointer(data)), tp)
end

function _record_edge(H::System, a, b, tp)
    n = length(H.variables)
    recorder_start(tp)
    try
        v = input_variables(n + 1)
        t = v[end]
        constant = c -> slp_variable(_complex_object([c], tp))
        env = Dict(zip(H.variables, v[1:n]))
        for (p, ai, bi) in zip(H.parameters, a, b)
            env[p] = t*constant(ai) + (1-t)*constant(bi)
        end
        out = output_variables(n)
        for i in 1:n
            out[i] = _value(H.equations[i], env, constant)
        end
        return recorder_end(out)
    catch
        # Abandon partial code; compiling it with recorder_end may itself fail.
        _recording_owner[] === current_task() && _release_recording()
        rethrow()
    end
end

"""
    lift(H::System, x; from, to, tol=1e-10)

Lift the straight line t : 1 -> 0

    t*from + (1-t)*to.
"""
function track(H::System, x::AbstractVector; from, to, tol=1e-10)
    n, m = length(H.variables), length(H.parameters)
    length(x) == n || throw(DimensionMismatch("Expected x in C^$n, got C^$(length(x))"))
    length(from) == length(to) == m || throw(DimensionMismatch("Expected z in C^$m, got C^$(length(from))"))
    isfinite(tol) && tol > 0 || throw(ArgumentError("tol must be positive and finite"))
    start, a, b = ComplexF64.(x), ComplexF64.(collect(from)), ComplexF64.(collect(to))
    all(isfinite, [start; a; b]) || throw(ArgumentError("Coordinates must be finite"))
    maximum(abs, _values(H, start, a)) <= tol || throw(ArgumentError("Starting point does not solve H(x,from) = 0"))

    # Tracking records more SLPs internally, using the same global recorder.
    state = lock(_recording_lock) do
        tp = complex_domain(get_r64_domain())
        tr = scalar_tracker(tracker_slps(_record_edge(H, a, b, tp)))
        set_current(tr, _complex_object([start; 1], vec_domain(tp, n + 1)))
        track(tr, object(0, tp))
        result = get_current(tr)
        GC.@preserve result copy(unsafe_wrap(Vector{ComplexF64}, Ptr{ComplexF64}(get_data(result)), n + 1))
    end
    y = state[1:n]
    all(isfinite, state) && abs(state[end]) <= tol &&
        maximum(abs, _values(H, y, b)) <= tol || error("JIL did not reach the target")
    y
end
