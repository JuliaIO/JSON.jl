# The default writer carries the record type only while visiting a small,
# flat record, so literal field names can reuse their string representation.
struct JSONWriteStyle{T} <: JSONStyle end
JSONWriteStyle() = JSONWriteStyle{Nothing}()

"""
    JSON.Null()

Singleton sentinel that always serializes as the JSON literal `null`,
even when `omit_null=true` at the struct or callsite level. Useful for
per-field overrides (e.g. `Union{Nothing, JSON.Null}`) or custom field
lowering that must force a `null` emission.
"""
struct Null end

"""
    JSON.Omit()

Singleton sentinel that removes the enclosing value from the JSON output,
regardless of `omit_null` / `omit_empty` settings. Valid within objects
and arrays; using it as the root value throws an error.
"""
struct Omit end

sizeguess(::Nothing) = 4
sizeguess(x::Bool) = 5
sizeguess(x::Integer) = 20
sizeguess(x::AbstractFloat) = 20
sizeguess(x::Union{Float16, Float32, Float64}) = Base.Ryu.neededdigits(typeof(x))
sizeguess(x::AbstractString) = 2 + sizeof(x)
sizeguess(::Null) = 4
sizeguess(::Omit) = 0
function sizeguess(x::Vector{T}) where {T}
    isempty(x) && return 2
    n = T <: SmallInteger ? 6 : _flat_size(T)
    n == 0 && return 512
    return 2 + min(length(x), 65536 ÷ (n + 1)) * (n + 1)
end
function sizeguess(x)
    n = _flat_size(typeof(x))
    return n == 0 ? 512 : n
end

# Julia's own code, method, type-name, and global-binding objects, and the stack frames and
# backtrace entries (`Base.InterpreterIP`) that point to them. Their fields are runtime state,
# not data: they link to method tables, type caches, and the values of globals, and on Julia
# 1.12 and 1.13 `Core.TypeName.linearcache` holds a `SimpleVector` but is declared
# `Core.MethodCache` (JuliaLang/julia#62952). Walking them as structs can crash the process or
# not finish, so they are written as `string(x)`, like `Module`, `Function`, and `Type` values.
const RuntimeMetadata = Union{Method, Core.MethodInstance, Core.CodeInstance, Core.CodeInfo,
    Core.MethodTable, Core.MethodMatch, Core.TypeName, Core.TypeMapEntry, Core.TypeMapLevel,
    Core.Binding, GlobalRef, Base.InterpreterIP, Base.StackTraces.StackFrame,
    # Julia 1.12 and later; `Union{}` adds nothing on older versions
    isdefined(Core, :BindingPartition) ? Core.BindingPartition : Union{},
    isdefined(Core, :MethodCache) ? Core.MethodCache : Union{},
    isdefined(Core, :DebugInfo) ? Core.DebugInfo : Union{}}

const StringLike = Union{Enum, AbstractChar, VersionNumber, Cstring, Cwstring, UUID, Dates.TimeType, Type, Logging.LogLevel, RuntimeMetadata}

# Date, DateTime, and Time serialize as exactly `string(x)`, but through
# fixed-format printers instead of the Dates format machinery: DateFormat
# token handling and its diagnostics are too dynamic for static compilation,
# so JSON output of temporal fields would otherwise fail `juliac --trim`
# verification.
@inline function _writetemporal!(buf::Vector{UInt8}, i::Int, value::Integer, width::Int)
    for offset in (width - 1):-1:0
        buf[i + offset] = UInt8('0') + UInt8(value % 10)
        value = divrem(value, 10)[1]
    end
    return i + width
end

function _datestring!(buf::Vector{UInt8}, i::Int, x::Dates.Date)
    y = Dates.year(x)
    if y < 0
        buf[i] = UInt8('-')
        i += 1
        y = -y
    end
    i = _writetemporal!(buf, i, y, max(4, ndigits(y)))
    buf[i] = UInt8('-')
    i = _writetemporal!(buf, i + 1, Dates.month(x), 2)
    buf[i] = UInt8('-')
    return _writetemporal!(buf, i + 1, Dates.day(x), 2)
end

function _lowerdate(x::Dates.Date)
    y = Dates.year(x)
    buf = Vector{UInt8}(undef, 6 + max(4, ndigits(abs(y))) + (y < 0 ? 1 : 0))
    _datestring!(buf, 1, x)
    return String(buf)
end

function _timestring!(buf::Vector{UInt8}, i::Int, x::Dates.Time)
    i = _writetemporal!(buf, i, Dates.hour(x), 2)
    buf[i] = UInt8(':')
    i = _writetemporal!(buf, i + 1, Dates.minute(x), 2)
    buf[i] = UInt8(':')
    i = _writetemporal!(buf, i + 1, Dates.second(x), 2)
    # `string(::Time)` prints the shortest subsecond field that loses
    # nothing — milliseconds, microseconds, or nanoseconds — and then strips
    # the fraction's trailing zeros.
    ms, us, ns = Dates.millisecond(x), Dates.microsecond(x), Dates.nanosecond(x)
    if ns != 0
        fraction, width = ms * 1_000_000 + us * 1_000 + ns, 9
    elseif us != 0
        fraction, width = ms * 1_000 + us, 6
    elseif ms != 0
        fraction, width = ms, 3
    else
        return i
    end
    while fraction % 10 == 0
        fraction = divrem(fraction, 10)[1]
        width -= 1
    end
    buf[i] = UInt8('.')
    return _writetemporal!(buf, i + 1, fraction, width)
end

function _lowertime(x::Dates.Time)
    n = Dates.nanosecond(x) != 0 ? 18 :
        Dates.microsecond(x) != 0 ? 15 :
        Dates.millisecond(x) != 0 ? 12 : 8
    buf = Vector{UInt8}(undef, n)
    return String(resize!(buf, _timestring!(buf, 1, x) - 1))
end

function _lowerdatetime(x::Dates.DateTime)
    d = Dates.Date(x)
    y = Dates.year(d)
    ms = Dates.millisecond(x)
    n = 6 + max(4, ndigits(abs(y))) + (y < 0 ? 1 : 0) + 9 + (ms != 0 ? 4 : 0)
    buf = Vector{UInt8}(undef, n)
    i = _datestring!(buf, 1, d)
    buf[i] = UInt8('T')
    i = _writetemporal!(buf, i + 1, Dates.hour(x), 2)
    buf[i] = UInt8(':')
    i = _writetemporal!(buf, i + 1, Dates.minute(x), 2)
    buf[i] = UInt8(':')
    i = _writetemporal!(buf, i + 1, Dates.second(x), 2)
    # `string(::DateTime)` omits the fraction entirely at zero milliseconds
    # and always prints three digits otherwise.
    if ms != 0
        buf[i] = UInt8('.')
        _writetemporal!(buf, i + 1, ms, 3)
    end
    return String(buf)
end

StructUtils.lower(::JSONStyle, ::Missing) = nothing
StructUtils.lower(::JSONStyle, x::Symbol) = String(x)
StructUtils.lower(::JSONStyle, x::StringLike) = string(x)
StructUtils.lower(::JSONStyle, x::Dates.Date) = _lowerdate(x)
StructUtils.lower(::JSONStyle, x::Dates.Time) = _lowertime(x)
StructUtils.lower(::JSONStyle, x::Dates.DateTime) = _lowerdatetime(x)
StructUtils.lower(::JSONStyle, x::Regex) = x.pattern
StructUtils.lower(::JSONStyle, x::Complex) = (re=real(x), im=imag(x))
# A Rational has no exact JSON number form: going through a float loses the value
# (1//3 reads back as 6004799503160661//18014398509481984), so serialize the pair that
# reading already expects. `lower` on a custom style restores a float if wanted.
StructUtils.lower(::JSONStyle, x::Rational) = (num=x.num, den=x.den)
StructUtils.lower(st::JSONStyle, x::AbstractArray{<:Any,0}) = StructUtils.lower(st, x[])
StructUtils.lower(::JSONStyle, x::AbstractArray{<:Any, N}) where {N} = (view(x, ntuple(_ -> :, N - 1)..., j) for j in axes(x, N))
StructUtils.lower(::JSONStyle, x::AbstractVector) = x
StructUtils.arraylike(::JSONStyle, x::AbstractVector{<:Pair}) = false
# `Union{}` is a subtype of `Pair`, so an empty `Vector{Union{}}` (e.g. JSON3.jl's empty
# arrays) would otherwise match the method above and be written as `{}` instead of `[]`.
StructUtils.arraylike(::JSONStyle, ::AbstractVector{Union{}}) = true
# `Selectors.List <: AbstractVector`, so without this the two methods above are ambiguous with
# StructUtils' own `arraylike(::StructStyle, ::List)` for `List{<:Pair}` and `List{Union{}}`. A
# `List` is what the selector syntax returns (a list of selected values); it is always written
# as an array.
StructUtils.arraylike(::JSONStyle, ::StructUtils.Selectors.List) = true
StructUtils.structlike(::JSONStyle, ::Type{<:NamedTuple}) = true

"""
    JSON.applyany(style::JSONStyle, f, key, value)

Called by the writer for a value whose container element type is `Any` when its runtime
type is none of the types the untyped `JSON.parse` produces (`nothing`, `Bool`, `Int64`,
`Float64`, `String`, `BigInt`, `BigFloat`, `Vector{Any}`, `JSON.Object{String,Any}`), nor
`Dict{String,Any}` or `missing`. The default lowers the value and hands it to the writer,
`f(key, StructUtils.lower(style, value))`, a dynamic call. A custom style whose `Any`-valued
containers only ever hold the types above can overload this to throw, so a program built
with `juliac --trim=safe` can resolve the write path statically. Its `lower` methods
must also return statically known types. Keep the fallback unspecialized, for example:

```julia
struct ClosedJSONStyle <: JSON.JSONStyle end
JSON.applyany(::ClosedJSONStyle, f, key, @nospecialize(value)) =
    throw(ArgumentError("unsupported JSON value"))
```
"""
applyany(st::JSONStyle, f, key, @nospecialize(value)) = f(key, StructUtils.lower(st, value))

# Writes one value of an `Any`-valued container with a concrete type for each type the untyped
# parse produces, preserving custom lowering; anything else goes to `applyany`. A macro, so the
# switch is part of each container's loop: a function would set up and clear GC root slots for
# every closure call in it on each call, once per element.
macro _applyvalue(st, f, key, v)
    return quote
        local st, f, key, v = $(esc(st)), $(esc(f)), $(esc(key)), $(esc(v))
        if v isa String
            f(key, StructUtils.lower(st, v))
        elseif v isa Int64
            f(key, StructUtils.lower(st, v))
        elseif v isa Float64
            f(key, StructUtils.lower(st, v))
        elseif v === nothing
            f(key, StructUtils.lower(st, v))
        elseif v isa Bool
            f(key, StructUtils.lower(st, v))
        elseif v isa Vector{Any}
            _writenested(f, key, StructUtils.lower(st, v))
        elseif v isa Object{String,Any}
            _writenested(f, key, StructUtils.lower(st, v))
        elseif v isa Dict{String,Any}
            _writenested(f, key, StructUtils.lower(st, v))
        elseif v === missing
            f(key, StructUtils.lower(st, v))
        elseif v isa BigInt
            f(key, StructUtils.lower(st, v))
        elseif v isa BigFloat
            f(key, StructUtils.lower(st, v))
        else
            applyany(st, f, key, v)
        end
    end
end

function StructUtils.applyeach(st::JSONStyle, f, x::AbstractDict{<:Any,Any})
    for (k, v) in x
        ret = @_applyvalue(st, f, StructUtils.lowerkey(st, k), v)
        ret isa StructUtils.EarlyReturn && return ret
    end
    return StructUtils.defaultstate(st)
end

# `Object` is a linked list: iterating it builds a `Pair{K,V}` per node and carries a
# `Union{Nothing,Object}` state, which the generic method above boxes on every entry.
# Walk the nodes directly instead; same order, same lowering, same `EarlyReturn` check.
function StructUtils.applyeach(st::JSONStyle, f, x::Object{K,Any}) where {K}
    obj = x
    while true
        k = _k(obj)
        if k !== notset
            ret = @_applyvalue(st, f, StructUtils.lowerkey(st, k::K), _v(obj))
            ret isa StructUtils.EarlyReturn && return ret
        end
        ch = _ch(obj)
        ch === notset && return StructUtils.defaultstate(st)
        obj = ch::Object{K,Any}
    end
end

function StructUtils.applyeach(st::JSONStyle, f, x::AbstractVector{Pair{K,Any}}) where {K}
    for (k, v) in x
        ret = @_applyvalue(st, f, StructUtils.lowerkey(st, k), v)
        ret isa StructUtils.EarlyReturn && return ret
    end
    return StructUtils.defaultstate(st)
end

function StructUtils.applyeach(st::JSONStyle, f, x::AbstractVector{Any})
    for i in eachindex(x)
        key = StructUtils.lowerkey(st, i)
        ret = @inbounds(isassigned(x, i)) ? @_applyvalue(st, f, key, @inbounds(x[i])) : f(key, StructUtils.lower(st, nothing))
        ret isa StructUtils.EarlyReturn && return ret
    end
    return StructUtils.defaultstate(st)
end

# `Selectors.List <: AbstractVector`, so the two methods above are ambiguous with StructUtils'
# own `applyeach(::StructStyle, f, ::List)` for `List{Any}` / `List{Pair{K,Any}}`. That method
# also hands values to `f` without `lower`, so e.g. `missing` is written as `"missing"`. Write
# the items as a plain array instead: `List{<:Pair}` is `arraylike` (see above), unlike
# `Vector{<:Pair}`, so the `AbstractVector{<:Pair}` object methods must not be used here.
function StructUtils.applyeach(st::JSONStyle, f, x::StructUtils.Selectors.List)
    items = getfield(x, :items)
    items isa Vector{Any} && return StructUtils.applyeach(st, f, items)
    return invoke(StructUtils.applyeach, Tuple{StructUtils.StructStyle, Any, AbstractArray}, st, f, items)
end

# for pre-1.0 compat, which serialized Tuple object keys by default
StructUtils.lowerkey(::JSONStyle, x::Tuple) = string(x)

"""
    JSON.omit_null(::Type{T})::Bool
    JSON.omit_null(::JSONStyle, ::Type{T})::Bool
    
Controls whether struct fields that are undefined or are `nothing` are included in the JSON output.
Returns `false` by default, meaning all fields are included, regardless of undef or `nothing`. To instead
ensure only *non-null* fields are written, set this to `true`.
This can also be controlled via the `omit_null` keyword argument in [`JSON.json`](@ref).

```julia
# Override for a specific type
JSON.omit_null(::Type{MyStruct}) = true

# Override for a custom style
struct MyStyle <: JSON.JSONStyle end
JSON.omit_null(::MyStyle, ::Type{T}) where {T} = true
```
"""
omit_null(::Type{T}) where {T} = false
omit_null(::JSONStyle, ::Type{T}) where {T} = omit_null(T)

"""
    @omit_null struct T ...
    @omit_null T

Convenience macro to set `omit_null(::Type{T})` to `true` for the struct `T`.
Can be used in three ways:
1. In front of a struct definition: `@omit_null struct T ... end`
2. Applied to an existing struct name: `@omit_null T`
3. Chained with other macros: `@omit_null @defaults struct T ... end`

The macro automatically handles complex macro expansions by walking the expression
tree to find struct definitions, making it compatible with macros like `StructUtils.@defaults`.

# Examples
```julia
# Method 1: Struct annotation
@omit_null struct Person
    name::String
    email::Union{Nothing, String}
end

# Method 2: Apply to existing struct
struct User
    id::Int
    profile::Union{Nothing, String}
end
@omit_null User

# Method 3: Chain with @defaults
@omit_null @defaults struct Employee
    name::String = "Anonymous"
    manager::Union{Nothing, String} = nothing
end
```
"""
macro omit_null(expr)
    return _omit_macro_impl(expr, :omit_null, __module__)
end

"""
    JSON.omit_empty(::Type{T})::Bool
    JSON.omit_empty(::JSONStyle, ::Type{T})::Bool

Controls whether struct fields that are empty are included in the JSON output.
Returns `false` by default, meaning empty fields *are* included. To instead exclude empty fields,
set this to `true`. A field is considered empty if it is `nothing`, an empty collection
(empty array, dict, set, string, tuple, or named tuple), or `missing`.
This can also be controlled via the `omit_empty` keyword argument in [`JSON.json`](@ref).

```julia
# Override for a specific type
JSON.omit_empty(::Type{MyStruct}) = true

# Override for a custom style
struct MyStyle <: JSON.JSONStyle end
JSON.omit_empty(::MyStyle, ::Type{T}) where {T} = true
```
"""
omit_empty(::Type{T}) where {T} = false
omit_empty(::JSONStyle, ::Type{T}) where {T} = omit_empty(T)

is_empty(x) = false
is_empty(::Nothing) = true
# a generator over an array is how a multidimensional array is lowered
is_empty(x::Union{AbstractDict, AbstractArray, AbstractSet, AbstractString, Tuple, NamedTuple, Base.Generator{<:AbstractArray}}) = Base.isempty(x)

"""
    @omit_empty struct T ...
    @omit_empty T

Convenience macro to set `omit_empty(::Type{T})` to `true` for the struct `T`.
Can be used in three ways:
1. In front of a struct definition: `@omit_empty struct T ... end`
2. Applied to an existing struct name: `@omit_empty T`
3. Chained with other macros: `@omit_empty @other_macro struct T ... end`
"""
macro omit_empty(expr)
    return _omit_macro_impl(expr, :omit_empty, __module__)
end

# Helper function to generate the appropriate type signature for omit functions
function _make_omit_type_sig(T, is_parametric)
    if is_parametric
        # For parametric types, use <: to match all instantiations
        return :(<:$T)
    else
        return T
    end
end

# Helper function for both @omit_null and @omit_empty macros
function _omit_macro_impl(expr, omit_func_name, module_context)
    original_expr = expr
    expr = macroexpand(module_context, expr)
    # Case 1: Just a type name (Symbol or more complex type expression)
    if isa(expr, Symbol) || (Meta.isexpr(expr, :curly) || Meta.isexpr(expr, :where))
        # Extract the base type name
        T, is_parametric = _extract_type_name(expr)
        type_sig = _make_omit_type_sig(T, is_parametric)
        return esc(quote
            $JSON.$omit_func_name(::Type{$type_sig}) = true
        end)
    end
    # Case 2: Struct definition (possibly from macro expansion)
    if Meta.isexpr(expr, :struct)
        ismutable, T, fieldsblock = expr.args
        T, is_parametric = _extract_type_name(T)
        type_sig = _make_omit_type_sig(T, is_parametric)
        return esc(quote
            # insert original expr as-is, documentable
            $Base.@__doc__ $expr
            # omit function overload
            $JSON.$omit_func_name(::Type{$type_sig}) = true
        end)
    end
    # Case 3: Block expression (from complex macros like @defaults)
    if Meta.isexpr(expr, :block)
        # Try to find a struct definition in the block
        struct_expr = _find_struct_in_block(expr)
        if struct_expr !== nothing
            ismutable, T, fieldsblock = struct_expr.args
            T, is_parametric = _extract_type_name(T)
            type_sig = _make_omit_type_sig(T, is_parametric)
            return esc(quote
                # insert original expr as-is
                $original_expr
                # omit function overload
                $JSON.$omit_func_name(::Type{$type_sig}) = true
            end)
        end
    end
    # Case 4: Macro expression that we hope expands to a struct
    if Meta.isexpr(original_expr, :macrocall)
        # Try to see if the expanded form is a struct
        if Meta.isexpr(expr, :struct)
            ismutable, T, fieldsblock = expr.args
            T, is_parametric = _extract_type_name(T)
            type_sig = _make_omit_type_sig(T, is_parametric)
            return esc(quote
                # insert original expr as-is
                $original_expr
                # omit function overload
                $JSON.$omit_func_name(::Type{$type_sig}) = true
            end)
        else
            throw(ArgumentError("Macro $(original_expr.args[1]) did not expand to a struct definition"))
        end
    end
    throw(ArgumentError("Invalid usage of @$omit_func_name macro. Expected: struct definition, type name, or macro that expands to struct definition"))
end

# Helper function to recursively find a struct definition in a block expression
function _find_struct_in_block(expr)
    if Meta.isexpr(expr, :struct)
        return expr
    elseif Meta.isexpr(expr, :block)
        for arg in expr.args
            result = _find_struct_in_block(arg)
            if result !== nothing
                return result
            end
        end
    end
    return nothing
end

# Helper function to extract the base type name from various type expressions
# Returns (base_type, is_parametric) tuple
function _extract_type_name(T)
    if isa(T, Symbol)
        return (T, false)
    elseif Meta.isexpr(T, :<:)
        # Handle subtyping: struct Foo <: Bar
        return _extract_type_name(T.args[1])
    elseif Meta.isexpr(T, :curly)
        # Handle parametric types: return just the base type name (e.g., Foo from Foo{T})
        # and indicate it's parametric
        return (T.args[1], true)
    elseif Meta.isexpr(T, :where)
        # Handle where clauses: struct Foo{T} where T
        return _extract_type_name(T.args[1])
    else
        return (T, false)
    end
end

StructUtils.lowerkey(::JSONStyle, s::AbstractString) = s
StructUtils.lowerkey(::JSONStyle, sym::Symbol) = String(sym)
# Array indices also pass through this hook. Convert numeric object keys only
# when writing or sorting them, so discarded array indices do not allocate.
StructUtils.lowerkey(::JSONStyle, s::Real) = s
StructUtils.lowerkey(::JSONStyle, s::StringLike) = string(s)
StructUtils.lowerkey(::JSONStyle, x) = throw(ArgumentError("No key representation for $(typeof(x)). Define StructUtils.lowerkey(::JSON.JSONStyle, ::$(typeof(x)))"))
"""
    JSON.json(x) -> String
    JSON.json(io, x)
    JSON.json(file_name, x)
    JSON.json(Vector{UInt8}, x) -> Vector{UInt8}

Serialize `x` to JSON format. The 1st method takes just the object and returns a `String`.
In the 2nd method, `io` is an `IO` object, and the JSON output will be written to it.
For the 3rd method, `file_name` is a `String`, a file will be opened and the JSON output will be written to it.
The 4th method returns the UTF-8 encoded JSON output as a regular `Vector{UInt8}`.

All methods accept the following keyword arguments:

- `omit_null::Union{Bool, Nothing}=nothing`: Controls whether struct fields that are undefined or are `nothing` are included in the JSON output.
  If `true`, only non-null fields are written. If `false`, all fields are included regardless of being undefined or `nothing`.
  If `nothing`, the behavior is determined by `JSON.omit_null(::Type{T})`, which is `false` by default.

- `omit_empty::Union{Bool, Nothing}=nothing`: Controls whether struct fields that are empty are included in the JSON output.
  If `true`, empty fields are excluded. If `false`, empty fields are included.
  If `nothing`, the behavior is determined by `JSON.omit_empty(::Type{T})`.

- `JSON.Null()` / `JSON.Omit()` sentinels: `JSON.Null()` always emits a JSON `null`
  literal even when `omit_null=true`, enabling per-field overrides (for example by
  declaring a field as `Union{Nothing, JSON.Null}`) or defining a custom `lower` function for a field that returns `JSON.Null`.
  `JSON.Omit()` removes the enclosing value from the output regardless of global omit settings, making it easy for field-level
  lowering code to drop optional data entirely. For example, by defining a custom `lower` function for a field that returns `JSON.Omit`.
    
- `allownan::Bool=false`: If `true`, allow `Inf`, `-Inf`, and `NaN` in the output.
  If `false`, throw an error if `Inf`, `-Inf`, or `NaN` is encountered.

- `escape_html::Bool=false`: Escape `<`, `>`, `&`, `U+2028` and `U+2029` as
  `\\uXXXX` sequences in string values and object keys. This option leaves
  raw `JSONText` and custom non-finite number spellings unchanged.

- `jsonlines::Bool=false`: If `true`, input must be array-like and the output will be written in the JSON Lines format,
  where each element of the array is written on a separate line (i.e. separated by a single newline character '\`\\n\`').
  If `false`, the output will be written in the standard JSON format.

- `pretty::Union{Integer,Bool}=false`: Controls pretty printing of the JSON output.
  If `true`, the output will be pretty-printed with 2 spaces of indentation.
  If an integer, it will be used as the number of spaces of indentation.
  If `false` or `0`, the output will be compact.
  Note: Pretty printing is not supported when `jsonlines=true`.

- `sort_keys::Union{Bool, Nothing}=nothing`: Controls whether dictionary keys are sorted before writing.
  If `true`, keys for all `AbstractDict` objects are sorted by their lowered string representation.
  If `false`, dictionary iteration order is preserved. If `nothing`, plain `Dict` keys are sorted
  by default while other dictionary-like containers preserve their iteration order.

- `inline_limit::Int=0`: For arrays shorter than this limit, pretty printing will be disabled (indentation set to 0).
  Array-like values with no known length (such as a filtered generator) are always pretty-printed.

- `ninf::String="-Infinity"`: Custom string representation for negative infinity.

- `inf::String="Infinity"`: Custom string representation for positive infinity.

- `nan::String="NaN"`: Custom string representation for NaN.

- `float_style::Symbol=:shortest`: Controls how `Float16`, `Float32`, and `Float64` numbers are formatted.
  Options are:
  - `:shortest`: Use the shortest representation that preserves the value
  - `:fixed`: Use fixed-point notation
  - `:exp`: Use exponential notation

- `float_precision::Int=1`: Number of decimal places (1 to 1000000) to use when `float_style` is `:fixed` or `:exp`.

- `bufsize::Int=2^22`: Buffer size in bytes for IO operations. When writing to IO, the buffer will be flushed 
  to the IO stream once it reaches this size. This helps control memory usage during large write operations.
  Default is 4MB (2^22 bytes). This parameter is ignored when returning a `String` or `Vector{UInt8}`.

- `style::JSONStyle=JSONWriteStyle()`: Custom style object that controls serialization behavior. This allows customizing
    certain aspects of serialization, like defining a custom `lower` method for a non-owned type. Like `struct MyStyle <: JSONStyle end`,
    `JSON.lower(::MyStyle, x::Rational) = float(x)`, then calling `JSON.json(1//3; style=MyStyle())` will output
    `0.3333333333333333` instead of the default `{"num":1,"den":3}`.

By default, `x` must be a JSON-serializable object. Supported types include:
  * `AbstractString` => JSON string: types must support the `AbstractString` interface, specifically with support for
    `ncodeunits`, `codeunit(x)`, and `codeunit(x, i)`. `UInt8` code units are written as UTF-8 bytes; strings
    with other code units are converted with `String(x)` first.
  * `Bool` => JSON boolean: must be `true` or `false`
  * `Nothing` => JSON null: must be the `nothing` singleton value
  * `Number` => JSON number: `Integer` subtypes and `Float16`, `Float32`, `Float64`, and `BigFloat` have default
    implementations (a `BigFloat` is written with all of its digits); for other `Number` types, [`JSON.tostring`](@ref) is first called to convert
    the value to a `String` before being written directly to JSON output
  * `AbstractArray`/`Tuple`/`AbstractSet` => JSON array: objects for which `StructUtils.arraylike` returns `true`
     are output as JSON arrays. `arraylike` is defined by default for
    `AbstractArray`, `AbstractSet`, `Tuple`, and `Base.Generator`. For other types that define,
    they must also properly implement `StructUtils.applyeach` to iterate over the index => elements pairs.
    Note that arrays with dimensionality > 1 are written as nested arrays, with `N` nestings for `N` dimensions,
    and the 1st dimension is always the innermost nested JSON array (column-major order).
  * `AbstractDict`/`NamedTuple`/structs => JSON object: if a value doesn't fall into any of the above categories,
    it is output as a JSON object. `StructUtils.applyeach` is called, which has appropriate implementations
    for `AbstractDict`, `NamedTuple`, and structs, where field names => values are iterated over. Field names can
    be output with an alternative name via field tag overload, like `field::Type &(json=(name="alternative_name",),)`

If an object is not JSON-serializable, an override for `JSON.lower` can
be defined to convert it to a JSON-serializable object. Some default `lower` definitions
are defined in JSON itself, for example:
  * `StructUtils.lower(::Missing) = nothing`
  * `StructUtils.lower(x::Symbol) = String(x)`
  * `StructUtils.lower(x::Union{Enum, AbstractChar, VersionNumber, Cstring, Cwstring, UUID, Dates.TimeType}) = string(x)`
  * `StructUtils.lower(x::Regex) = x.pattern`
  * Julia's code and method objects (`Method`, `Core.MethodInstance`, `Core.CodeInstance`, `Core.CodeInfo`,
    `GlobalRef`, and the method-table, type-name, and binding objects they reference), stack frames, and
    backtrace entries (`Base.InterpreterIP`) are written as `string(x)`, like `Module`, `Function`, and
    `Type` values, instead of as objects of their fields.

These allow common Base/stdlib types to be serialized in an expected format.

Circular references are tracked automatically and cycles are broken by writing `null` for any children references.

For pre-formatted JSON data as a String, use `JSONText(json)` to write the string out as-is.

Keys and array indices pass through `StructUtils.lowerkey` before serializing.
JSON accepts strings or real numbers from this hook. Numeric object keys are converted
to strings when written or sorted; array indices are discarded without conversion.
For `AbstractDict` objects with non-string keys, this allows aggregate
or other types of dict keys to be converted to an appropriate string representation. See `StructUtils.liftkey`
for the reverse operation, which is called when parsing JSON data back into a dict type.

*NOTE*: `JSON.json` should _not_ be overloaded directly by custom
types as this isn't robust for various output options (IO, String, etc.)
nor recursive situations. Types should define an appropriate
`JSON.lower` definition instead.

*NOTE*: `JSON.json(str, indent::Integer)` is special-cased for backwards compatibility with pre-1.0 JSON.jl,
as this typically would mean "write out the `indent` integer to file `str`". As writing out a single integer to
a file is extremely rare, it was decided to keep the pre-1.0 behavior for compatibility reasons.

Examples:
```julia
using Dates

abstract type AbstractMonster end

struct Dracula <: AbstractMonster
    num_victims::Int
end

struct Werewolf <: AbstractMonster
    witching_hour::DateTime
end

struct Percent <: Number
    value::Float64
end

JSON.lower(x::Percent) = x.value
StructUtils.lowerkey(::JSON.JSONStyle, x::Percent) = string(x.value)

@noarg mutable struct FrankenStruct
    id::Int
    name::String # no default to show serialization of an undefined field
    address::Union{Nothing, String} = nothing
    rate::Union{Missing, Float64} = missing
    type::Symbol = :a &(json=(name="franken_type",),)
    notsure::Any = JSON.Object("key" => "value")
    monster::AbstractMonster = Dracula(10) &(json=(lower=x -> x isa Dracula ? (monster_type="vampire", num_victims=x.num_victims) : (monster_type="werewolf", witching_hour=x.witching_hour),),)
    percent::Percent = Percent(0.5)
    birthdate::Date = Date(2025, 1, 1) &(json=(dateformat="yyyy/mm/dd",),)
    percentages::Dict{Percent, Int} = Dict{Percent, Int}(Percent(0.0) => 0, Percent(1.0) => 1)
    json_properties::JSONText = JSONText("{\"key\": \"value\"}")
    matrix::Matrix{Float64} = [1.0 2.0; 3.0 4.0]
    extra_field::Any = nothing &(json=(ignore=true,),)
end

franken = FrankenStruct()
franken.id = 1

json = JSON.json(franken; omit_null=false)
# "{\"id\":1,\"name\":null,\"address\":null,\"rate\":null,\"franken_type\":\"a\",\"notsure\":{\"key\":\"value\"},\"monster\":{\"monster_type\":\"vampire\",\"num_victims\":10},\"percent\":0.5,\"birthdate\":\"2025/01/01\",\"percentages\":{\"0.0\":0,\"1.0\":1},\"json_properties\":{\"key\": \"value\"},\"matrix\":[[1.0,3.0],[2.0,4.0]]}"
```

A few comments on the JSON produced in the example above:
  - The `name` field was `#undef`, and thus was serialized as `null`.
  - The `address` and `rate` fields were `nothing` and `missing`, respectively, and thus were serialized as `null`.
  - The `type` field has a `name` field tag, so the JSON key for this field is `franken_type` instead of `type`.
  - The `notsure` field is a `JSON.Object`, so it is serialized as a JSON object.
  - The `monster` field is a `AbstractMonster`, which is a custom type. It has a `lower` field tag that specifies how the value of this field specifically (not all AbstractMonster) should be serialized
  - The `percent` field is a `Percent`, which is a custom type. It has a `lower` method that specifies how `Percent` values should be serialized
  - The `birthdate` field has a `dateformat` field tag, so the value follows the format (`yyyy/mm/dd`) instead of the default date ISO format (`yyyy-mm-dd`)
  - The `percentages` field is a `Dict{Percent, Int}`, which is a custom type. It has a `lowerkey` method that specifies how `Percent` keys should be serialized as strings
  - The `json_properties` field is a `JSONText`, so the JSONText value is serialized as-is
  - The `matrix` field is a `Matrix{Float64}`, which is a custom type. It is serialized as a JSON array, with the first dimension being the innermost nested JSON array (column-major order)
  - The `extra_field` field has a `ignore` field tag, so it is skipped when serializing

"""
function json end

@kwdef struct WriteOptions{S}
    omit_null::Union{Bool, Nothing} = nothing
    omit_empty::Union{Bool, Nothing} = nothing
    allownan::Bool = false
    escape_html::Bool = false
    jsonlines::Bool = false
    pretty::Int = 0
    ninf::String = "-Infinity"
    inf::String = "Infinity"
    nan::String = "NaN"
    inline_limit::Int = 0
    float_style::Symbol = :shortest # :shortest, :fixed, :exp
    float_precision::Int = 1
    sort_keys::Union{Bool, Nothing} = nothing
    bufsize::Int = 2^22 # 4MB default buffer size for IO flushing
    style::S = JSONWriteStyle()
end

@noinline float_style_throw(fs) = throw(ArgumentError("Invalid float style: $fs"))
float_style_check(fs) = fs == :shortest || fs == :fixed || fs == :exp || float_style_throw(fs)

# the upper bound keeps the buffer size computed for each number from overflowing; for
# Float16/32/64, every digit past about 1100 is a zero anyway
@noinline float_precision_throw(fs, fp) = throw(ArgumentError("float_precision must be between 1 and 1000000 when float_style is $fs; got $fp"))
float_precision_check(fs, fp) = (fs == :shortest || 0 < fp <= 1_000_000) || float_precision_throw(fs, fp)

# if jsonlines and pretty is not 0 or false, throw an ArgumentError
@noinline _jsonlines_pretty_throw() = throw(ArgumentError("pretty printing is not supported when writing jsonlines"))
_jsonlines_pretty_check(jsonlines, pretty) = jsonlines && pretty !== false && !iszero(pretty) && _jsonlines_pretty_throw()
@noinline _root_omit_throw() = throw(ArgumentError("JSON.Omit() is only valid inside arrays or objects"))

function writeoptions(pretty::Union{Integer,Bool}, kw)
    opts = WriteOptions(; pretty=pretty === true ? 2 : Int(pretty), kw...)
    _jsonlines_pretty_check(opts.jsonlines, opts.pretty)
    float_style_check(opts.float_style)
    float_precision_check(opts.float_style, opts.float_precision)
    return opts
end

function json(io::IO, x::T; pretty::Union{Integer,Bool}=false, kw...) where {T}
    opts = writeoptions(pretty, kw)
    y = StructUtils.lower(opts.style, x)
    # Use smaller initial buffer size, limited by bufsize
    initial_size = min(sizeguess(y), opts.bufsize)
    buf = Vector{UInt8}(undef, initial_size)
    pos = json!(buf, 1, y, opts, Any[y], io)
    # Write any remaining buffer contents to IO
    if pos > 1
        write(io, view(buf, 1:pos-1))
    end
    return nothing
end

if isdefined(Base, :StringVector)
    stringvec(n) = Base.StringVector(n)
else
    stringvec(n) = Vector{UInt8}(undef, n)
end

function json(x; pretty::Union{Integer,Bool}=false, kw...)
    opts = writeoptions(pretty, kw)
    y = StructUtils.lower(opts.style, x)
    buf = stringvec(sizeguess(y))
    pos = _write_buffer!(buf, 1, y, opts, isempty(kw) && iszero(pretty))
    return String(resize!(buf, pos - 1))
end

function json(::Type{Vector{UInt8}}, x; pretty::Union{Integer,Bool}=false, kw...)
    opts = writeoptions(pretty, kw)
    y = StructUtils.lower(opts.style, x)
    buf = Vector{UInt8}(undef, sizeguess(y))
    pos = _write_buffer!(buf, 1, y, opts, isempty(kw) && iszero(pretty))
    resize!(buf, pos - 1)
    return buf
end

function json(fname, obj; kw...)
    if obj isa Integer
        # special-case for pre-1.0 JSON compat
        return json(fname; pretty=obj)
    else
        @assert fname isa AbstractString "filename must be a string"
    end
    open(fname, "w") do io
        json(io, obj; kw...)
    end
    return fname
end

# we use the same growth strategy as Base julia does for array growing
# which starts with small N at ~5x and approaches 1.125x as N grows
# ref: https://github.com/JuliaLang/julia/pull/40453
newlen(n₀) = ceil(Int, n₀ + 4*n₀^(7 / 8) + n₀ / 8)

# Make room to write `n` bytes at `pos` and return the position to write them at.
# When writing to an IO and the buffer has reached `bufsize`, the bytes before `pos`
# are written out first and writing starts over at 1; the buffer grows only if `n`
# bytes still do not fit. Not inlined, so the writer compiled for each value type
# holds only the capacity check in `@checkn`.
@noinline function growbuffer!(buf, pos, n, io, bufsize)
    if io !== nothing && length(buf) >= bufsize && pos > 1
        write(io, view(buf, 1:pos-1))
        pos = 1
    end
    if pos + n - 1 > length(buf)
        resize!(buf, max(newlen(pos + n), 2 * length(buf)))
    end
    return pos
end

macro checkn(n)
    esc(quote
        if pos + $n - 1 > length(buf)
            pos = growbuffer!(buf, pos, $n, io, bufsize)
        end
    end)
end

# StructUtils visitors must see a string equal to the original field name.
# Keep the quoted, escaped key and colon alongside it for ordinary JSON.
struct FieldName <: AbstractString
    name::String
    encoded::String
end
Base.ncodeunits(s::FieldName) = ncodeunits(s.name)
Base.codeunit(::FieldName) = UInt8
Base.codeunit(s::FieldName, i::Integer) = codeunit(s.name, i)
Base.isvalid(s::FieldName, i::Int) = isvalid(s.name, i)
Base.iterate(s::FieldName, i::Int=1) = iterate(s.name, i)
Base.String(s::FieldName) = s.name

@inline function _writekey(buf, pos, key::FieldName, io, bufsize, escape_html)
    escape_html && return _writekey(buf, pos, key.name, io, bufsize, true)
    bytes = key.encoded
    n = sizeof(bytes)
    @checkn n
    GC.@preserve buf bytes unsafe_copyto!(pointer(buf, pos), pointer(bytes), n)
    return pos + n
end

@inline function _writekey(buf, pos, key, io, bufsize, escape_html)
    pos = _string(buf, pos, checkkey(key), io, bufsize, escape_html)
    @checkn 1
    buf[pos] = UInt8(':')
    return pos + 1
end

# A flat object has no mutable descendants to track for circular references.
# Limit specialization to short records. The estimate affects allocation only,
# never the bounds checks in the writers.
const SmallInteger = Union{Int8,Int16,Int32,Int64,UInt8,UInt16,UInt32,UInt64}
const FlatLeaf = Union{SmallInteger,Bool,Nothing,String,Float32,Float64}

function _is_flat_type(T)
    return isconcretetype(T) && !ismutabletype(T) && isstructtype(T) &&
        !(T <: Union{Number,AbstractString,AbstractArray,Tuple,Pair,StringLike,JSONText,LazyValue}) &&
        1 <= fieldcount(T) <= 32 && all(t -> t <: FlatLeaf, fieldtypes(T))
end

@generated function _flat_size(::Type{T}) where {T}
    _is_flat_type(T) || return 0
    n = 1
    for i in 1:fieldcount(T)
        t = fieldtype(T, i)
        n += sizeof(String(fieldname(T, i))) + 4 + (t <: Union{SmallInteger,Bool,Nothing} ? 6 : 20)
    end
    return n
end

@inline function _plain_record(style::JSONWriteStyle, T)
    return _flat_size(T) > 0 && StructUtils.structlike(style, T) &&
           !StructUtils.dictlike(style, T) && !StructUtils.arraylike(style, T) &&
           !omit_null(style, T) && !omit_empty(style, T) && isempty(StructUtils.fieldtags(style, T))
end

# Keep lowerkey's string result visible to custom visitors as well as the
# writer. A dynamic key, including a renamed field, uses the ordinary conversion.
@generated function StructUtils.lowerkey(::JSONWriteStyle{T}, key::Symbol) where {T}
    expr = :(String(key))
    if _is_flat_type(T)
        for name in reverse(fieldnames(T))
            expr = :(key === $(QuoteNode(name)) ? $(String(name)) : $expr)
        end
    end
    return expr
end

# Let StructUtils visit fields so custom keys, lowering, defaults and
# uninitialized fields behave the same as for the general writer.
struct FlatFields{T,P}
    buf::Vector{UInt8}
    pos::Ptr{Int}
    start::Int
    parent::P
end

@inline function (f::FlatFields{T})(key, value) where {T}
    value isa Omit && return nothing
    buf, pos = f.buf, unsafe_load(f.pos)
    io, bufsize = nothing, 0
    @checkn 1
    buf[pos] = pos == f.start ? UInt8('{') : UInt8(',')
    pos = _writekey(buf, pos + 1, key, nothing, 0, false)
    if value === f.parent && ismutabletype(typeof(value))
        pos = _null(buf, pos, io, bufsize)
    elseif value isa Union{Float32,Float64}
        # Shortest decimal output needs at most 17 significant digits, a
        # sign, a decimal point, and an exponent or leading zeroes.
        infcheck(value, false)
        @checkn 32
        pos = Base.Ryu.writeshortest(buf, pos, value)
    elseif value isa FlatLeaf
        pos = json!(buf, pos, value, WriteOptions(), nothing)
    else
        # A custom visitor or lower method can introduce a nested container.
        pos = json!(buf, pos, value, WriteOptions(), Any[f.parent, value])
    end
    unsafe_store!(f.pos, pos)
    return nothing
end

@inline function (f::FlatFields{Vector{T}})(_, row) where {T}
    row isa Omit && return nothing
    buf, pos = f.buf, unsafe_load(f.pos)
    io, bufsize = nothing, 0
    @checkn 1
    buf[pos] = pos == f.start ? UInt8('[') : UInt8(',')
    pos += 1
    if row isa T
        pos = _flat_write!(buf, pos, row, f.parent)
    elseif row === nothing || row === f.parent
        pos = _null(buf, pos, io, bufsize)
    else
        pos = json!(buf, pos, row, WriteOptions(), Any[f.parent, row])
    end
    unsafe_store!(f.pos, pos)
    return nothing
end

@inline function _flat_write!(buf, pos, x, parent)
    io, bufsize = nothing, 0
    ref = Ref(pos)
    GC.@preserve ref begin
        f = FlatFields{typeof(x),typeof(parent)}(buf, Base.unsafe_convert(Ptr{Int}, ref), pos, parent)
        style = x isa Vector ? JSONWriteStyle() : JSONWriteStyle{typeof(x)}()
        StructUtils.applyeach(style, f, x)
    end
    if ref[] == pos
        @checkn 1
        buf[pos] = x isa Vector ? UInt8('[') : UInt8('{')
        pos += 1
    else
        pos = ref[]
    end
    @checkn 1
    buf[pos] = x isa Vector ? UInt8(']') : UInt8('}')
    return pos + 1
end

@inline function _write_buffer!(buf, pos, y, opts, compact)
    if compact && opts.style isa JSONWriteStyle
        if _plain_record(opts.style, typeof(y)) ||
           (y isa Vector && _plain_record(opts.style, eltype(y)) &&
            StructUtils.arraylike(opts.style, y) && !StructUtils.dictlike(opts.style, y))
            return _flat_write!(buf, pos, y, y)
        end
    end
    return json!(buf, pos, y, opts, Any[y])
end

"""
    JSON.json_into!(buf::Vector{UInt8}, pos::Int, x; pretty=false, kw...) -> Int

Write JSON starting at byte `pos` in a reusable buffer, growing it when needed.
Return the index just past the last byte written. Only `buf[pos:nextpos-1]`
belongs to this value. The remaining capacity is available for further writes.

`pos` must be in `1:length(buf)+1`. The input must not share storage with
`buf`. If serialization fails, the output may be incomplete. Options are the
same as for [`JSON.json`](@ref).
"""
function json_into!(buf::Vector{UInt8}, pos::Int, x; pretty::Union{Integer,Bool}=false, kw...)::Int
    1 <= pos <= length(buf) + 1 || throw(BoundsError(buf, pos))
    opts = writeoptions(pretty, kw)
    y = StructUtils.lower(opts.style, x)
    y === buf && throw(ArgumentError("the input cannot be the output buffer"))
    return _write_buffer!(buf, pos, y, opts, isempty(kw) && iszero(pretty))
end

# The parent's type is not a parameter, so all objects (and all arrays) written with the same
# options and IO share one closure type and its compiled methods.
struct WriteClosure{JS, arraylike, I}
    buf::Vector{UInt8}
    pos::Ptr{Int}
    wroteany::Ptr{Bool} # to track if we wrote any data to the buffer
    indent::Int
    depth::Int
    opts::JS
    ancestor_stack::Vector{Any} # to track circular references
    io::I
    bufsize::Int
    # whether the parent object omits null or empty members
    omitnull::Bool
    omitempty::Bool
    # whether the values are the lines of a JSON Lines output, each followed by a newline; `opts`
    # (the options the values are written with) is then the output's options with `jsonlines=false`
    jsonlines::Bool
end

@inline function indent(buf, pos, ind, depth, io, bufsize)
    if ind > 0
        n = ind * depth + 1
        @checkn n
        buf[pos] = UInt8('\n')
        for i = 1:(n - 1)
            buf[pos + i] = UInt8(' ')
        end
        pos += n
    end
    return pos
end

checkkey(s::AbstractString) = s
checkkey(s::Real) = string(s)
checkkey(s) = throw(ArgumentError("Value returned from `StructUtils.lowerkey` must be a string or real number: $(typeof(s))"))

_sort_keys_by_default(x) = x isa Dict

# Writing an untyped container recurses: `@_applyvalue` narrows each element from `Any` and
# calls the closure, which writes a nested container through `json!` and `applyeach` again.
# Inference limits a recursive call whose argument types differ from the same call (same caller
# and callee methods) further up the stack. A limited call boxes the closure (an allocation per
# nested container), and `juliac --trim` cannot resolve it. So each container type gets its own
# `_writenested` method, a copy of the closure's call. The call keeps a single method, so a call
# with a value of unknown type (`applyany`) still infers as returning `nothing`.
for sig in (:((f::WriteClosure{JS, arraylike, I})(key, val) where {JS, arraylike, I}),
            :(_writenested(f::WriteClosure{JS, arraylike, I}, key, val::Vector{Any}) where {JS, arraylike, I}),
            :(_writenested(f::WriteClosure{JS, arraylike, I}, key, val::Object{String,Any}) where {JS, arraylike, I}),
            :(_writenested(f::WriteClosure{JS, arraylike, I}, key, val::Dict{String,Any}) where {JS, arraylike, I}))
    @eval $sig = begin
        # materialize a nested LazyValue (see `json!`) before the omit checks below,
        # so they see the parsed value
        val isa LazyValue && return f(key, StructUtils.lower(f.opts.style, val[]))
        # strings and numbers are written directly, so they can't be part of a cycle
        track_ref = ismutabletype(typeof(val)) && !(val isa Union{AbstractString, Number})
        is_circ_ref = track_ref && any(x -> x === val, f.ancestor_stack)
        val isa Omit && return
        if !arraylike
            # for objects, check omit_null/omit_empty
            # and skip if the value is null or empty
            f.omitnull && (is_circ_ref || val === nothing) && return
            f.omitempty && (is_circ_ref || is_empty(val)) && return
        end
        pos = unsafe_load(f.pos)
        unsafe_store!(f.wroteany, true) # at this point, we know something will be written
        buf = f.buf
        ind = f.indent
        io = f.io
        bufsize = f.bufsize
        pos = indent(buf, pos, ind, f.depth, io, bufsize)
        # if not an array, we need to write the key + ':'
        if !arraylike
            pos = _writekey(buf, pos, key, io, bufsize, f.opts.escape_html)
            if ind > 0
                @checkn 1
                buf[pos] = UInt8(' ')
                pos += 1
            end
        end
        # check if the lowered value is in our ancestor stack
        if is_circ_ref
            # if so, it's a circular reference! so we just write `null`
            pos = _null(buf, pos, io, bufsize)
        # Inline scalar writes here so the field visitor stays shared across
        # records. These values cannot introduce circular references.
        elseif val isa Union{SmallInteger, Float16, Float32, Float64}
            pos = @inline _number(buf, pos, val, f.opts, io, bufsize)
        elseif val isa FlatLeaf
            pos = @inline json!(buf, pos, val, f.opts, f.ancestor_stack, io, ind, f.depth, bufsize)
        else
            track_ref && push!(f.ancestor_stack, val)
            pos = json!(buf, pos, val, f.opts, f.ancestor_stack, io, ind, f.depth, bufsize)
            track_ref && pop!(f.ancestor_stack)
        end
        # The closing delimiter overwrites this separator after the last value. That
        # needs nothing written in between, so a flush here is safe: it leaves the
        # separator at the start of the buffer.
        @checkn 1
        @inbounds buf[pos] = f.jsonlines ? UInt8('\n') : UInt8(',')
        pos += 1
        # store our updated pos
        unsafe_store!(f.pos, pos)
        return
    end
end

# for other closures, and for values a custom `lower` turned into another type
_writenested(f, key, val) = f(key, val)

# `applyeach` writes each field of a struct by calling the closure with the field's type. For a
# struct inside a struct, that call repeats the call further up the stack, and when the field's
# type is more complex (a `Vector` field, say), inference widens it, which `juliac --trim`
# cannot resolve. The writer only recurses into the types of nested values, so let inference
# follow the recursion without widening.
if hasfield(Method, :recursion_relation)
    which(Tuple{WriteClosure, Any, Any}).recursion_relation = Returns(true)
end

@noinline throwjsonlines() = throw(ArgumentError("jsonlines only supported for arraylike"))

withoutlines(opts::WriteOptions) = WriteOptions(; omit_null=opts.omit_null, omit_empty=opts.omit_empty, allownan=opts.allownan, escape_html=opts.escape_html, jsonlines=false, pretty=opts.pretty, ninf=opts.ninf, inf=opts.inf, nan=opts.nan, inline_limit=opts.inline_limit, float_style=opts.float_style, float_precision=opts.float_precision, sort_keys=opts.sort_keys, bufsize=opts.bufsize, style=opts.style)

# assume x is lowered value
function json!(buf, pos, x, opts::WriteOptions, ancestor_stack::Union{Nothing, Vector{Any}}=nothing, io::Union{Nothing, IO}=nothing, ind::Int=opts.pretty, depth::Int=0, bufsize::Int=opts.bufsize)
    # string
    if x isa Omit
        _root_omit_throw()
    elseif x isa Null
        return _null(buf, pos, io, bufsize)
    elseif x isa AbstractString
        return _string(buf, pos, x, io, bufsize, opts.escape_html)
    # write JSONText out directly
    elseif x isa JSONText
        val = x.value
        @checkn sizeof(val)
        for i = 1:sizeof(val)
            @inbounds buf[pos + i - 1] = codeunit(val, i)
        end
        return pos + sizeof(val)
    # bool; check before Number since Bool <: Number
    elseif x isa Bool
        if x
            @checkn 4
            @inbounds buf[pos] = 't'
            @inbounds buf[pos + 1] = 'r'
            @inbounds buf[pos + 2] = 'u'
            @inbounds buf[pos + 3] = 'e'
            return pos + 4
        else
            @checkn 5
            @inbounds buf[pos] = 'f'
            @inbounds buf[pos + 1] = 'a'
            @inbounds buf[pos + 2] = 'l'
            @inbounds buf[pos + 3] = 's'
            @inbounds buf[pos + 4] = 'e'
            return pos + 5
        end
    # number
    elseif x isa Number
        return _number(buf, pos, x, opts, io, bufsize)
    # null
    elseif x === nothing
        return _null(buf, pos, io, bufsize)
    # a LazyValue is written as its default materialization, `x[]`. This isn't a
    # `StructUtils.lower` method because `StructUtils.make` also calls `lower` on
    # the lazy source it parses from, and parsing must keep that source lazy.
    elseif x isa LazyValue
        return json!(buf, pos, StructUtils.lower(opts.style, x[]), opts, ancestor_stack, io, ind, depth, bufsize)
    # object or array
    elseif StructUtils.dictlike(opts.style, x) || StructUtils.arraylike(opts.style, x) || StructUtils.structlike(opts.style, x)
        al = StructUtils.arraylike(opts.style, x)
        # override pretty indent to 0 for arrays shorter than inline_limit
        if al && opts.pretty > 0 && opts.inline_limit > 0 && Base.haslength(x) && length(x) < opts.inline_limit
            local_ind = 0
        else
            local_ind = ind
        end
        if !opts.jsonlines
            @checkn 1
            @inbounds buf[pos] = al ? UInt8('[') : UInt8('{')
            pos += 1
        else
            al || throwjsonlines()
        end
        ref = Ref(pos)
        wroteany = false
        wroteanyref = Ref(false)
        GC.@preserve ref wroteanyref begin
            T = typeof(x)
            omitnull = !al && (opts.omit_null === true || (opts.omit_null === nothing && omit_null(opts.style, T)))
            omitempty = !al && (opts.omit_empty === true || (opts.omit_empty === nothing && omit_empty(opts.style, T)))
            # the lines of a JSON Lines output are ordinary JSON values. The closure holds the options
            # its values are written with, so it never builds them per value.
            valueopts = opts.jsonlines ? withoutlines(opts) : opts
            c = WriteClosure{typeof(opts), al, typeof(io)}(buf, Base.unsafe_convert(Ptr{Int}, ref), Base.unsafe_convert(Ptr{Bool}, wroteanyref), local_ind, depth + 1, valueopts, ancestor_stack, io, bufsize, omitnull, omitempty, opts.jsonlines)
            _sort_keys = opts.sort_keys === true || (opts.sort_keys === nothing && !al && _sort_keys_by_default(x))
            if _sort_keys && !al && x isa AbstractDict
                # each key's text is made once, not per comparison, and kept with its value, so
                # writing does no lookups (each one a scan in a `JSON.Object`).
                # assert: `x` can be inferred as `Any`, and `sort!` kwcall on an untyped arg is
                # invalidated by every package adding a `sort!` kwmethod (e.g. OrderedCollections)
                entries = sort!([Pair{String,valtype(x)}(checkkey(StructUtils.lowerkey(opts.style, k)), v) for (k, v) in x]::Vector, by=first)
                for (k, v) in entries
                    if valtype(x) === Any && opts.style isa JSONStyle
                        @_applyvalue(opts.style, c, k, v)
                    else
                        c(k, StructUtils.lower(opts.style, v))
                    end
                end
            else
                # Only the visitor needs the record type to reuse encoded keys.
                style = opts.style isa JSONWriteStyle && _flat_size(T) > 0 ? JSONWriteStyle{T}() : opts.style
                StructUtils.applyeach(style, c, x)
            end
            # get updated pos
            pos = unsafe_load(c.pos)
            wroteany = unsafe_load(c.wroteany)
        end
        # in WriteClosure, we eagerly write a comma after each element
        # so for non-empty object/arrays, we can just overwrite the last comma with the closechar
        if wroteany
            pos -= 1
            pos = indent(buf, pos, local_ind, depth, io, bufsize)
        end
        # even if the input is empty and we're jsonlines, the spec says it's ok to end w/ a newline
        @checkn 1
        @inbounds buf[pos] = opts.jsonlines ? UInt8('\n') : al ? UInt8(']') : UInt8('}')
        return pos + 1
    else
        return _string(buf, pos, x, io, bufsize, opts.escape_html)
    end
end

function _null(buf, pos, io, bufsize)
    @checkn 4
    @inbounds buf[pos] = 'n'
    @inbounds buf[pos + 1] = 'u'
    @inbounds buf[pos + 2] = 'l'
    @inbounds buf[pos + 3] = 'l'
    return pos + 4
end

_string(buf, pos, x, io, bufsize, escape_html::Bool=false) =
    _string(buf, pos, string(x), io, bufsize, escape_html)
_string(buf, pos, x::LazyValues, io, bufsize, escape_html::Bool=false) =
    _string(buf, pos, getindex(x), io, bufsize, escape_html)

function _string(buf, pos, x::AbstractString, io, bufsize, escape_html::Bool=false)
    # the escape tables and the byte buffer take UTF-8 code units
    codeunit(x) === UInt8 || return _string(buf, pos, String(x), io, bufsize, escape_html)
    escape_html && return _htmlstring(buf, pos, x, io, bufsize)
    sz = ncodeunits(x)
    el = escapelength(x)
    @checkn (el + 2)
    @inbounds buf[pos] = UInt8('"')
    pos += 1
    if el > sz
        for i = 1:sz
            @inbounds escbytes = ESCAPECHARS[codeunit(x, i) + 1]
            for j = 1:length(escbytes)
                @inbounds buf[pos] = escbytes[j]
                pos += 1
            end
        end
    else
        @simd for i = 1:sz
            @inbounds buf[pos] = codeunit(x, i)
            pos += 1
        end
    end
    @inbounds buf[pos] = UInt8('"')
    return pos + 1
end

function _htmlstring(buf, pos, x, io, bufsize)
    n = ncodeunits(x)
    i = 1
    len = 2
    while i <= n
        bytes, i = html_escape(x, i, n)
        len += length(bytes)
    end
    @checkn len
    @inbounds buf[pos] = UInt8('"')
    pos += 1
    i = 1
    while i <= n
        bytes, i = html_escape(x, i, n)
        for b in bytes
            @inbounds buf[pos] = b
            pos += 1
        end
    end
    @inbounds buf[pos] = UInt8('"')
    return pos + 1
end

if isdefined(StructUtils, :lowerfieldname)
    function _encodedname(name::Symbol)
        str = String(name)
        buf = Vector{UInt8}(undef, escapelength(str) + 3)
        pos = _string(buf, 1, str, nothing, 0)
        buf[pos] = UInt8(':')
        return FieldName(str, String(buf))
    end

    # StructUtils passes literal field names, so the index and the tuple
    # lookup fold to a constant. A visitor can also supply a dynamic name.
    @generated function StructUtils.lowerfieldname(::JSONWriteStyle{T}, name::Symbol, str::String) where {T}
        _is_flat_type(T) || return :str
        names = map(_encodedname, fieldnames(T))
        return quote
            Base.@_inline_meta
            i = Base.fieldindex(T, name, false)
            i == 0 ? str : getfield($(QuoteNode(names)), i)
        end
    end
end

"""
    JSON.tostring(x)

Overloadable function that allows non-`Integer` `Number` types
to convert themselves to a `String` that is then used
when serializing `x` to JSON. Note that if the result of `tostring`
is not a valid JSON number, it will be serialized as a JSON string,
with double quotes around it.

An example overload would look something like:
```julia
JSON.tostring(x::MyDecimal) = string(x)
```
"""
tostring(x) = string(Float64(x))

split_sign(n::Integer) = unsigned(abs(n)), n < 0
split_sign(n::Unsigned) = n, false

# `Float64(x)` prints the same NaN or Inf, and keeps BigFloat formatting out of `juliac --trim` builds
@noinline infcheck(x, allownan) = isfinite(x) || allownan || throw(ArgumentError("$(Float64(x)) not allowed to be written in JSON spec; pass `allownan=true` to allow anyway"))

# Write two decimal digits per division, including for typemin(Int64).
const _DIGIT_PAIRS = ntuple(i -> UInt8('0') + UInt8(isodd(i) ? (i - 1) ÷ 20 : ((i - 1) ÷ 2) % 10), 200)

@inline function _small_integer!(buf, pos, x::SmallInteger, io, bufsize)
    magnitude, neg = split_sign(x)
    y = UInt64(magnitude)
    n = ndigits(y) + neg
    @checkn n
    neg && (@inbounds buf[pos] = UInt8('-'))
    i = pos + n
    while y >= 100
        y, pair = divrem(y, UInt64(100))
        i -= 2
        j = Int(pair) * 2 + 1
        @inbounds buf[i] = _DIGIT_PAIRS[j]
        @inbounds buf[i + 1] = _DIGIT_PAIRS[j + 1]
    end
    if y >= 10
        @inbounds buf[i - 2] = _DIGIT_PAIRS[Int(y) * 2 + 1]
    end
    @inbounds buf[i - 1] = _DIGIT_PAIRS[Int(y) * 2 + 2]
    return pos + n
end

function _number(buf, pos, x::Number, opts::WriteOptions, io, bufsize)
    if x isa BigInt
        # GMP's conversion is subquadratic; the digit loop below is quadratic for a BigInt
        return _numbertext(buf, pos, string(x), io, bufsize)
    elseif x isa SmallInteger
        return _small_integer!(buf, pos, x, io, bufsize)
    elseif x isa Integer
        y, neg = split_sign(x)
        n = i = ndigits(y, base=10, pad=1)
        @checkn (i + neg)
        if neg
            @inbounds buf[pos] = UInt8('-')
            pos += 1
        end
        while i > 0
            @inbounds buf[pos + i - 1] = 48 + rem(y, 10)
            y = oftype(y, div(y, 10))
            i -= 1
        end
        return pos + n
    elseif x isa Union{Float16, Float32, Float64, BigFloat}
        infcheck(x, opts.allownan)
        if isnan(x)
            nan = opts.nan
            @checkn sizeof(nan)
            for i = 1:sizeof(nan)
                @inbounds buf[pos + i - 1] = UInt8(codeunit(nan, i))
            end
            return pos + sizeof(nan)
        elseif isinf(x)
            if x < 0
                inf = opts.ninf
            else
                inf = opts.inf
            end
            @checkn sizeof(inf)
            for i = 1:sizeof(inf)
                @inbounds buf[pos + i - 1] = UInt8(codeunit(inf, i))
            end
            return pos + sizeof(inf)
        end
        # every digit: converting to Float64 would round the value, or overflow it to Inf
        x isa BigFloat && return _numbertext(buf, pos, _bigfloatstring(x), io, bufsize)
        if opts.float_style == :shortest
            @checkn Base.Ryu.neededdigits(typeof(x))
            return Base.Ryu.writeshortest(buf, pos, x)
        elseif opts.float_style == :fixed
            @checkn (opts.float_precision + Base.Ryu.neededdigits(typeof(x)))
            return Base.Ryu.writefixed(buf, pos, x, opts.float_precision, false, false, true)
        elseif opts.float_style == :exp
            @checkn (opts.float_precision + Base.Ryu.neededdigits(typeof(x)))
            return Base.Ryu.writeexp(buf, pos, x, opts.float_precision, false, false, true)
        else
            # unreachable as we validate float_style inputs
            @assert false
        end
    else
        str = tostring(x)
        isjsonnumber(str) || return _string(buf, pos, str, io, bufsize, opts.escape_html)
        return _numbertext(buf, pos, str, io, bufsize)
    end
end

# a finite `x` with every digit MPFR needs to read it back exactly, laid out like
# `string(x)` (which `juliac --trim` cannot compile) but with a plain integer exponent
function _bigfloatstring(x::BigFloat)
    s = codeunits(Base.MPFR.string_mpfr(x, "%Re")) # [-]d[.ddd]e±dd
    e = findlast(==(UInt8('e')), s)::Int
    expo = 0
    for i = (e + 2):length(s)
        expo = 10 * expo + Int(s[i] - UInt8('0'))
    end
    s[e + 1] == UInt8('-') && (expo = -expo)
    neg = s[1] == UInt8('-')
    lead = s[1 + neg]
    # fraction digits without trailing zeros, at least one
    last = e - 1
    while last > 2 + neg && s[last] == UInt8('0')
        last -= 1
    end
    frac = last > 2 + neg ? s[(3 + neg):last] : UInt8['0']
    out = UInt8[]
    neg && push!(out, UInt8('-'))
    if 0 <= expo < 6
        # move the point right by `expo` digits, padding with zeros
        push!(out, lead)
        for i = 1:max(expo, length(frac))
            i == expo + 1 && push!(out, UInt8('.'))
            push!(out, i <= length(frac) ? frac[i] : UInt8('0'))
        end
        expo >= length(frac) && append!(out, codeunits(".0"))
    elseif -5 < expo < 0
        append!(out, codeunits("0."))
        for _ = 1:(-expo - 1)
            push!(out, UInt8('0'))
        end
        push!(out, lead)
        frac == UInt8['0'] || append!(out, frac)
    else
        push!(out, lead, UInt8('.'))
        append!(out, frac)
        push!(out, UInt8('e'))
        append!(out, codeunits(string(expo)))
    end
    return String(out)
end

function _numbertext(buf, pos, str, io, bufsize)
    sz = ncodeunits(str)
    @checkn sz
    for i = 1:sz
        @inbounds buf[pos + i - 1] = codeunit(str, i)
    end
    return pos + sz
end

# the index after the ASCII digits starting at `i`
function _skipdigits(s, i, n)
    while i <= n && UInt8('0') <= codeunit(s, i) <= UInt8('9')
        i += 1
    end
    return i
end

# whether `s` is a JSON number: -?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?
function isjsonnumber(s)
    n = ncodeunits(s)
    i = 1 + (n > 0 && codeunit(s, 1) == UInt8('-'))
    i <= n || return false
    if codeunit(s, i) == UInt8('0')
        i += 1
    else
        j, i = i, _skipdigits(s, i, n)
        i > j || return false
    end
    if i <= n && codeunit(s, i) == UInt8('.')
        j = i + 1
        i = _skipdigits(s, j, n)
        i > j || return false
    end
    if i <= n && (codeunit(s, i) == UInt8('e') || codeunit(s, i) == UInt8('E'))
        i += 1
        i <= n && (codeunit(s, i) == UInt8('+') || codeunit(s, i) == UInt8('-')) && (i += 1)
        j, i = i, _skipdigits(s, i, n)
        i > j || return false
    end
    return i > n
end
