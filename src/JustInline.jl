###############################################################################
# MODULE     : JustInline.jl
# DESCRIPTION: A dynamically generated Julia interface for JIL.
# COPYRIGHT  : (C) 2026  Ricardo Buring
###############################################################################
# This software falls under the GNU general public license and comes WITHOUT
# ANY WARRANTY WHATSOEVER. See the file $JIL_PATH/LICENSE for more details.
# If you don't have this file, write to the Free Software Foundation, Inc.,
# 59 Temple Place - Suite 330, Boston, MA 02111-1307, USA.
###############################################################################

module JustInline

export expression, N, as_string, compound

using JIL_jll: libjil, jil_function_docs_csv
# To use JIL from the system, comment the line above and uncomment this:
#libjil = "libjil"
#jil_function_docs_csv = "doc/build/csv/jil_function_docs.csv"

abstract type JilStruct end

##########
# String #
##########

# TODO: Hide string from the public API, use String instead.

mutable struct string <: JilStruct
  ptr::Ptr{Nothing}

  function string()
    s = new(ccall((:jil_string_new, libjil), Ptr{Nothing}, ()))
    finalizer(t -> ccall((:jil_string_delete, libjil), Nothing,
                         (Ptr{Nothing},), t.ptr), s)
    return s
  end

  function string(s::String)
    # FIXME: Add a proper constructor from char* in JIL.
    return as_string(expression(s))
  end
end

function Base.convert(::Type{String}, s::string)
  data = ccall((:jil_string_get_data, libjil), Ptr{Cchar},
               (Ptr{Nothing},), s.ptr)
  len = ccall((:jil_string_get_length, libjil), UInt64,
              (Ptr{Nothing},), s.ptr)
  return unsafe_string(data, UInt32(len))
end

Base.show(io::IO, s::string) = print(io, convert(String, s))

##############
# Expression #
##############

"""
"""
mutable struct expression <: JilStruct
  ptr::Ptr{Nothing}

  function expression()
    e = new(ccall((:jil_expression_new, libjil), Ptr{Nothing}, ()))
    finalizer(f -> ccall((:jil_expression_delete, libjil), Nothing,
                         (Ptr{Nothing},), f.ptr), e)
    return e
  end

  function expression(s::String)
    e = new(ccall((:jil_expression_new_atomic, libjil), Ptr{Nothing},
                  (Cstring,), s))
    finalizer(f -> ccall((:jil_expression_delete, libjil), Nothing,
                         (Ptr{Nothing},), f.ptr), e)
    return e
  end
  
  expression(ptr::Ptr{Nothing}) = new(ptr)
end

"""
    Base.:(==)(e1::expression, e2::expression)

Returns `true` if the expressions `e1` and `e2` are equal, and `false` otherwise.
"""
function Base.:(==)(e1::expression, e2::expression)
  return ccall((:jil_expression_exact_eq, libjil), Cint,
               (Ptr{Nothing}, Ptr{Nothing}), e1.ptr, e2.ptr) == 1
end

"""
    Base.hash(e::expression)
"""
function Base.hash(e::expression)
  return ccall((:jil_expression_hash, libjil), UInt64,
               (Ptr{Nothing},), e.ptr)
end

"""
    N(e::expression)
"""
function N(e::expression)
  return ccall((:jil_expression_N, libjil), UInt64, (Ptr{Nothing},), e.ptr)
end

"""
    Base.getindex(e::expression, idx::Integer)
"""
function Base.getindex(e::expression, idx::Integer)
  return expression(ccall((:jil_expression_get_component, libjil), Ptr{Nothing},
                          (Ptr{Nothing}, UInt64), e.ptr, idx-1))
end

"""
    as_string(e::expression)
"""
function as_string(e::expression)
  s = string()
  ccall((:jil_expression_as_string, libjil), Nothing,
        (Ptr{Nothing}, Ptr{Nothing}), s.ptr, e.ptr)
  return s
end

"""
    compound(v::Vector{expression})
"""
function compound(v::Vector{expression})
  e = expression()
  vptrs = [e2.ptr for e2 in v]
  ccall((:jil_expression_compound, libjil), Nothing,
        (Ptr{Nothing}, Ptr{Nothing}, UInt64), e.ptr, vptrs, length(v))
  return e
end

"""
    Base.convert(::Type{String}, e::expression)
"""
function Base.convert(::Type{String}, e::expression)
  s = string()
  ccall((:jil_expression_as_mmx, libjil), Nothing,
        (Ptr{Nothing}, Ptr{Nothing}), s.ptr, e.ptr)
  return Base.convert(String, s)
end

"""
    Base.convert(::Type{expression}, s::String)
"""
Base.convert(::Type{expression}, s::String) = expression(s)

"""
    Base.show(io::IO, e::expression)
"""
Base.show(io::IO, e::expression) = print(io, Base.convert(String, e))

##########
# Vector #
##########

mutable struct vector
  ptr::Ptr{Nothing}
end

#########################
# C++ function pointers #
#########################

mutable struct FunctionGlue
  fun::Ptr{Nothing}
  glue::Ptr{Nothing}
end

function cpp_context_list()
  d = Ref(C_NULL)
  n = Ref{UInt64}(0)
  ccall((:jil_cpp_context_list, libjil), Nothing,
        (Ref{Ptr{Nothing}}, Ref{UInt64}), d, n)
  return [expression(d[] + 8*(i-1)) for i in 1:n[]]
end

function cpp_context_get(e::expression)
  fun = Ref(C_NULL)
  glue = Ref(C_NULL)
  ccall((:jil_cpp_context_get, libjil), Nothing,
        (Ref{Ptr{Nothing}}, Ref{Ptr{Nothing}}, Ptr{Nothing}),
        fun, glue, e.ptr)
  return FunctionGlue(fun[], glue[])
end

function cpp_context_has(e::expression)
  ccall((:jil_cpp_context_has, libjil), Cint, (Ptr{Nothing},), e.ptr) == 1
end

struct StructGlue
  new::Ptr{Nothing}
  delete::Ptr{Nothing}
end

struct VectorGlue
  new::Ptr{Nothing}
  delete::Ptr{Nothing}
  new_with_len::Ptr{Nothing}
  N::Ptr{Nothing}
  getindex::Ptr{Nothing}
  setindex::Ptr{Nothing}
end

#######################
# Generate Julia code #
#######################

jil_types = Dict{String,DataType}(
  "void" => Nothing,
  "void*" => Ptr{Nothing},
  "void**" => Ptr{Ptr{Nothing}},
  "bool" => Bool,
  "bool*" => Ptr{Bool},
  "char" => Char,
  "char*" => Cstring,
  "N8" => UInt8,
  "N16" => UInt16,
  "N32" => UInt32,
  # "N64" => UInt64 # Unused; nat is used instead.
  "nat" => UInt64,
  "nat*" => Ptr{UInt64}, # TODO: Use Ref{}?
  "Z8" => Int8,
  "Z16" => Int16,
  "Z32" => Int32,
  # "Z64" => Int64 # Unused; ent is used instead.
  "ent" => Int64,
  "R32" => Float32,
  "R64" => Float64,
  "string" => string,
  # The next two are not from JIL, rather for generated wrapper functions.
  "String" => String,
  "vector<String>" => Vector{String},
  "expression" => expression,
)

# Define non-vector types.
# NOTE: The list of structs will be fixed at pre-compile time,
# since they have to be defined at global scope.
# This is fine in practice, since JustInline.jl has JIL_jll.jl with
# a fixed version as a dependency.
for e in cpp_context_list()
  if convert(String, e[1]) != "new"
    continue
  end
  struct_name = Symbol(convert(String, e[2]))

  if startswith(Base.string(struct_name), "vector<")
    continue
  end
  # NOTE: Manually defined types.
  if struct_name == :string || struct_name == :expression
    continue
  end

  julia_struct = eval(quote
    export $struct_name
    """
    """
    mutable struct $struct_name <: JilStruct
      ptr::Ptr{Nothing}
    end
    $struct_name
  end)
  jil_types[String(struct_name)] = julia_struct
end

# JIL temporaries must be destroyed before a subsequent (possibly native)
# recording starts. Keep them alive until recorder_end, then release explicitly.
const _recording_variables = slp_variable[]
const _recording_owner = Ref{Union{Nothing,Task}}(nothing)
const _recording_lock = ReentrantLock()

function _begin_recording()
  lock(_recording_lock)
  if !isnothing(_recording_owner[])
    unlock(_recording_lock)
    throw(ArgumentError("A recording is already active"))
  end
  _recording_owner[] = current_task()
end

function _check_recording()
  _recording_owner[] === current_task() ||
    throw(ArgumentError("Call recorder_start before using recording variables"))
end

function _check_recording_variable(v::slp_variable)
  _check_recording()
  v.ptr != C_NULL || throw(ArgumentError("Recording variable has been released"))
end

function _release_recording()
  Base.disable_sigint() do
    try
      foreach(_delete_recording_variable, _recording_variables)
    finally
      empty!(_recording_variables)
      _recording_owner[] = nothing
      unlock(_recording_lock)
    end
  end
end

struct JilFunctionDoc
  arg_names::Vector{Symbol}
  arg_defaults::Vector{Any}
  doc::String
end

function jil_function_to_julia_function(name, fun_tp, fun_doc, fun_glue, jil_vector_type_glue)
  fun, glue = fun_glue.fun, fun_glue.glue
  dest_type_name = convert(String, fun_tp[3])
  dest_type = jil_types[dest_type_name]
  if dest_type <: Vector
    base_type = dest_type.parameters[1]
    base_default = (base_type <: JilStruct) ? :($base_type()) : :($base_type(0))
    dest_glue = jil_vector_type_glue[Symbol(dest_type_name)]
    glue_new = dest_glue.new
    glue_delete = dest_glue.delete
    glue_N = dest_glue.N
    glue_getindex = dest_glue.getindex
    dest_init = :(d = vector(ccall($glue_new, Ptr{Nothing}, ())))
    element_ptr = base_type <: JilStruct ? :(v[i].ptr) : :(pointer(v, i))
    # NOTE: Special automatic conversions for user convenience.
    return_v = :(return v)
    conversions = Dict(UInt64 => Int64, string => String)
    if base_type in keys(conversions)
      return_v = :(return Vector{$(conversions[base_type])}(v))
    end
    dest_return = quote
      len = ccall($glue_N, UInt64, (Ptr{Nothing},), d.ptr)
      v = [$base_default for i in 1:len]
      for i in 1:len
        GC.@preserve v ccall($glue_getindex, Nothing,
                             (Ptr{Nothing}, Ptr{Nothing}, UInt64),
                             $element_ptr, d.ptr, i-1)
      end
      ccall($glue_delete, Nothing, (Ptr{Nothing},), d.ptr)
      $return_v
    end
  else
    # NOTE: We initialize non-Vector non-JilStruct (primitive) types with zero.
    dest_default = (dest_type <: JilStruct) ? :($dest_type()) : :($dest_type(0))
    dest_init = (dest_type <: JilStruct) ? :(d = $dest_default) :
                                           :(d = Ref{$dest_type}($dest_default))
    # NOTE: Special automatic conversions for user convenience.
    if dest_type <: JilStruct
      dest_return = :(return d)
      conversions = Dict(string => String)
      if dest_type in keys(conversions)
        dest_return = :(return convert($(conversions[dest_type]), d))
      end
    else
      dest_return = :(return d[])
      conversions = Dict(UInt64 => Int64)
      # NOTE: Exception for Base.hash
      if dest_type in keys(conversions) && name != :(Base.hash)
        dest_return = :(return $(conversions[dest_type])(d[]))
      end
    end
  end

  arity = N(fun_tp[2]) - 1
  arg_names = fun_doc.arg_names
  arg_defaults = fun_doc.arg_defaults
  arg_type_names = [convert(String, fun_tp[2][1+i]) for i in 1:arity]

  arg_types = [jil_types[name] for name in arg_type_names]
  args = [arg_default == nothing ? Expr(Symbol("::"), arg_name, arg_type) :
          Expr(:kw, Expr(Symbol("::"), arg_name, arg_type), arg_default)
          for (arg_name, arg_type, arg_default) in zip(arg_names, arg_types, arg_defaults)]
  vector_arg_inits = []
  vector_arg_clears = []
  for i in 1:length(args)
    arg_type = arg_types[i]
    if arg_type <: Vector
      base_type = arg_type.parameters[1]
      arg_glue = jil_vector_type_glue[Symbol(arg_type_names[i])]
      glue_new_with_len = arg_glue.new_with_len
      glue_setindex = arg_glue.setindex
      glue_delete = arg_glue.delete
      element_ptr = base_type <: JilStruct ? :($(arg_names[i])[j].ptr) :
                                             :(pointer($(arg_names[i]), j))
      arg_init = quote
        $(Symbol("v$i")) = vector(ccall($glue_new_with_len, Ptr{Nothing},
                                        (UInt64,), length($(arg_names[i]))))
        for j in 1:length($(arg_names[i]))
          GC.@preserve $(Symbol("v$i")) ccall($glue_setindex, Nothing,
                                              (Ptr{Nothing}, UInt64, Ptr{Nothing}),
                                              $(Symbol("v$i")).ptr, j-1, $element_ptr)
        end
      end
      arg_clear = :(ccall($glue_delete, Nothing, (Ptr{Nothing},), $(Symbol("v$i")).ptr))
      push!(vector_arg_inits, arg_init)
      push!(vector_arg_clears, arg_clear)
    end
  end
  fun_args = Expr(:call, name, args...)
  arg_ptr_types = [(arg_type <: Vector || arg_type <: JilStruct) ? Ptr{Nothing} :
                   Ref{arg_type} for arg_type in arg_types]
  dest_ptr_types = dest_type == Nothing ? [] : [:(Ptr{Nothing})]
  dest_names = dest_type == Nothing ? [] :
                [(dest_type <: Vector || dest_type <: JilStruct) ? :(d.ptr) : :d]
  non_vec_arg_ptr = i -> (arg_types[i] <: JilStruct ? :($(arg_names[i]).ptr) :
                          arg_names[i])
  internal_arg_names = [arg_types[i] <: Vector ? :($(Symbol("v$i")).ptr) :
                        non_vec_arg_ptr(i) for i in 1:length(args)]
  call_fun = :(ccall($glue, Nothing, (Ptr{Nothing}, $(dest_ptr_types...),
                                      $(arg_ptr_types...)),
                     $fun, $(dest_names...), $(internal_arg_names...)))
  dest_type != Nothing && (call_fun = :(GC.@preserve d $call_fun))
  if dest_type != Nothing
    fun_code = Expr(:function, fun_args,
                    Expr(:block, dest_init,
                                 vector_arg_inits...,
                                 call_fun,
                                 vector_arg_clears...,
                                 dest_return))
  else
    fun_code = Expr(:function, fun_args,
                    Expr(:block, vector_arg_inits...,
                                 call_fun,
                                 vector_arg_clears...,
                                 :(return)))
  end
  # Protect arguments during allocations made by marshalling and native calls.
  body = :(GC.@preserve $(arg_names...) $(fun_code.args[2]))
  checks = [arg_types[i] == slp_variable ? :(_check_recording_variable($(arg_names[i]))) :
            :(foreach(_check_recording_variable, $(arg_names[i])))
            for i in eachindex(arg_types) if arg_types[i] in (slp_variable, Vector{slp_variable})]
  body = Expr(:block, checks..., body)
  if name == :recorder_start
    body = quote
      _begin_recording()
      try
        $body
      catch
        _release_recording()
        rethrow()
      end
    end
  elseif name == :recorder_end
    body = quote
      _check_recording()
      try
        $body
      finally
        _release_recording()
      end
    end
  end
  fun_code.args[2] = body
  sig = replace(repr(fun_args)[3:end-1], "JustInline." => "")
  documented_fun_code = Expr(:macrocall, Symbol("@doc"), LineNumberNode(1),
                             "    " * sig * "\n\n" * fun_doc.doc,
                             fun_code)
  return documented_fun_code
end

function jil_function_arg_wrapper(name, fun_tp, fun_doc)
  type_conversions = Dict(UInt64 => Int64, Vector{UInt64} => Vector{Int64},
                          string => String, Vector{string} => Vector{String})
  expr_conversions = Dict(expression("nat") => expression("ent"),
                          expression("vector<nat>") => expression("vector<ent>"),
                          expression("string") => expression("String"),
                          expression("vector<string>") => expression("vector<String>"))
  # NOTE: The type expressions String and vector<String> are not known to JIL,
  # we just use them to ensure the generated wrapper function is not considered
  # to conflict with an existing function.
  dest_tp = fun_tp[3]
  arity = N(fun_tp[2]) - 1
  arg_tps = [fun_tp[2][1+i] for i in 1:arity]
  # NOTE: We cannot add a wrapper to convert only the return value.
  # Converting the return value is handled separately.
  if !any(arg_tp in keys(expr_conversions) for arg_tp in arg_tps)
    return nothing, nothing
  end
  # NOTE: We don't want to redefine String equality or hashing!
  # TODO: Make this MUCH more robust.
  if name == :(Base.:(==)) || name == :(Base.hash)
    return nothing, nothing
  end
  # NOTE: Annoying cases of (nat, bool) -> string and (nat) -> string.
  # TODO: Make this MUCH more robust.
  if name == :(Base.hex) || name == :as_string
    return nothing, nothing
  end
  convert_tp = e -> e in keys(expr_conversions) ? expr_conversions[e] : e
  wrapper_dest_tp = convert_tp(dest_tp)
  wrapper_arg_tps = [convert_tp(arg_tp) for arg_tp in arg_tps]
  wrapper_tp = compound(expression["->", compound(expression["()", wrapper_arg_tps...]), wrapper_dest_tp])

  #println(name, " : ", wrapper_tp)

  dest_type_name = convert(String, wrapper_dest_tp)
  dest_type = jil_types[dest_type_name]
  arg_names = fun_doc.arg_names
  arg_defaults = fun_doc.arg_defaults
  arg_type_names = [convert(String, wrapper_arg_tps[i]) for i in 1:arity]
  arg_types = [jil_types[name] for name in arg_type_names]
  value_conversions = Dict(v => k for (k, v) in type_conversions)
  value_convert = t -> t in keys(value_conversions) ? value_conversions[t] : t

  args = [arg_default == nothing ? Expr(Symbol("::"), arg_name, arg_type) :
          Expr(:kw, Expr(Symbol("::"), arg_name, arg_type), arg_default)
          for (arg_name, arg_type, arg_default) in zip(arg_names, arg_types, arg_defaults)]
  args_converted = [arg_type == value_convert(arg_type) ? arg_name :
                    :($(value_convert(arg_type))($arg_name))
                    for (arg_name, arg_type) in zip(arg_names, arg_types)]

  call_fun = :($name($(args_converted...)))
  fun_args = Expr(:call, name, args...)
  fun_code = Expr(:function, fun_args, Expr(:block, call_fun))

  #println(fun_code)

  sig = replace(repr(fun_args)[3:end-1], "JustInline." => "")
  documented_fun_code = Expr(:macrocall, Symbol("@doc"), LineNumberNode(1),
                             "    " * sig * "\n\n" * fun_doc.doc,
                             fun_code)

  return wrapper_tp, documented_fun_code
end

function __init__()
  jil_docs = Dict{expression, JilFunctionDoc}()

  if isfile(jil_function_docs_csv)
    for jil_function_doc in eachline(jil_function_docs_csv)
      parts = split(jil_function_doc, '\t')
      num_parts = length(parts)
      @assert iszero((num_parts - 3) % 3)
      num_args = div(num_parts - 3, 3)
      name = String(parts[1])
      args_with_types = Vector{String}(parts[2:end-2])
      arg_names = [Symbol(args_with_types[3*i-2]) for i in 1:num_args]
      arg_types = [args_with_types[3*i-1] for i in 1:num_args]
      arg_defaults = [Meta.parse(args_with_types[3*i]) for i in 1:num_args]
      ret = String(parts[end-1])
      doc = Base.unescape_string(parts[end][2:end-1])
      signature = compound(expression[":", name, compound(expression["->", compound(expression["()", arg_types...]), ret])])
      jil_docs[signature] = JilFunctionDoc(arg_names, arg_defaults, doc)
    end
  end

  jil_cpp_types = Dict{Symbol, StructGlue}()

  cpp_context_keys = cpp_context_list()

  for e in cpp_context_keys
    if convert(String, e[1]) == "new"
      struct_name = convert(String, e[2])
      jil_cpp_types[Symbol(struct_name)] = StructGlue(
        cpp_context_get(compound(expression["new", struct_name])).glue,
        cpp_context_get(compound(expression["delete", struct_name])).glue
      )
    end
  end

  # Define outer constructors for non-vector types.
  for struct_name in keys(jil_cpp_types)
    if startswith(Base.string(struct_name), "vector<")
      continue
    end
    if struct_name == :string || struct_name == :expression # NOTE: Manually defined types.
      continue
    end
    new_fun = jil_cpp_types[struct_name].new
    delete_fun = jil_cpp_types[struct_name].delete
    recording_check = struct_name == :slp_variable ? :(_check_recording()) : nothing
    destroy = quote
      ptr = q.ptr
      q.ptr = C_NULL
      ptr == C_NULL || ccall($delete_fun, Nothing, (Ptr{Nothing},), ptr)
    end
    if struct_name == :slp_variable
      eval(:(function _delete_recording_variable(q::slp_variable); $destroy; end))
      # Avoid scanning Julia's finalizer lists for each recording temporary.
      own = :(push!(_recording_variables, p))
    else
      own = :(finalizer(q -> $destroy, p))
    end
    eval(quote
      function $struct_name()
        $recording_check
        p = $struct_name(ccall($new_fun, Ptr{Nothing}, ()))
        $own
        return p
      end

      """
          Base.show(io::IO, p::$(replace(Base.string($struct_name), "JustInline." => "")))
      """
      function Base.show(io::IO, p::$struct_name)
        Base.show(io, pretty(p))
      end
    end)
  end

  jil_vector_type_glue = Dict{Symbol, VectorGlue}()

  # Define vector types.
  for struct_name in keys(jil_cpp_types)
    name = Base.string(struct_name)
    if !startswith(name, "vector<")
      continue
    end
    base_name = name[length("vector<")+1:length(name)-length(">")]
    jil_types[name] = Vector{jil_types[base_name]}
    jil_vector_type_glue[Symbol(struct_name)] = VectorGlue(
      cpp_context_get(compound([expression("new"),
                                expression(Base.string(struct_name))])).glue,
      cpp_context_get(compound([expression("delete"),
                                expression(Base.string(struct_name))])).glue,
      cpp_context_get(compound([expression("vector_new_with_len"),
                                expression(Base.string(struct_name))])).glue,
      cpp_context_get(compound([expression("vector_N"),
                                expression(Base.string(struct_name))])).glue,
      cpp_context_get(compound([expression("vector_getindex"),
                                expression(Base.string(struct_name))])).glue,
      cpp_context_get(compound([expression("vector_setindex"),
                                expression(Base.string(struct_name))])).glue,
    )
  end

  # Define functions.
  for e in cpp_context_keys
    if convert(String, e[1]) != ":"
      continue
    end
    name = Symbol(convert(String, e[2]))
    fun_tp = e[3]
    # NOTE: Skip special cases, already defined manually.
    if name in [Symbol("operator =="), :N, :hash, :as_string] &&
        convert(String, fun_tp[2][2]) == "expression"
      continue
    end

    do_export = true
    # Extend a function in Base when possible.
    # TODO: needs review on a case by case basis.
    if isdefined(Base, name)
      do_export = false
      name = Expr(:., :Base, QuoteNode(name))
    end
    # NOTE: The following operators need to be renamed:
    # TODO: Make more generic, for all operators.
    if name == Symbol("operator +")
      name = :(Base.:+)
      do_export = false
    elseif name == Symbol("operator -")
      name = :(Base.:-)
      do_export = false
    elseif name == Symbol("operator *")
      name = :(Base.:*)
      do_export = false
    elseif name == Symbol("operator /")
      name = :(Base.:/)
      do_export = false
    elseif name == Symbol("operator ==")
      name = :(Base.:(==))
      do_export = false
    end
    @assert convert(String, fun_tp[1]) == "->"

    if do_export
      eval(:(export $name))
    end

    arity = N(fun_tp[2]) - 1
    fun_doc = e in keys(jil_docs) ? jil_docs[e] : JilFunctionDoc([Symbol("s$i") for i in 1:arity],
                                                                 [nothing for i in 1:arity], "")
    fun_glue = cpp_context_get(e)
    fun_code = jil_function_to_julia_function(name, fun_tp, fun_doc, fun_glue, jil_vector_type_glue)
    #println(fun_code)
    eval(fun_code)

    wrapper_tp, wrapper_code = jil_function_arg_wrapper(name, fun_tp, fun_doc)
    if wrapper_tp != nothing
      # NOTE: Check if wrapper would collide with an existing function.
      if !cpp_context_has(compound(expression[":", e[2], wrapper_tp]))
        #println(wrapper_code)
        eval(wrapper_code)
      #else
      #  @info name, wrapper_tp
      end
    end
  end

  # TODO: Avoid this special case?
  pretty(rec::slp_recorder) = pretty(rec.ptr)
end

###############
# Conversions #
###############

Base.convert(::Type{ref}, x::object) = as_ref(x)
Base.convert(::Type{object}, x::ref) = as_object(x)

include("highlevel.jl")

end # module JustInline
