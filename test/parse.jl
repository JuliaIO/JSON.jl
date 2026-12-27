using JSON, StructUtils, UUIDs, Dates, Test

struct CustomJSONStyle <: JSON.JSONStyle end
struct RefValueStyle <: JSON.JSONStyle end
struct DateStringStyle <: JSON.JSONStyle end
struct DateObjectStyle <: JSON.JSONStyle end
struct DateMaterializedObjectStyle <: JSON.JSONStyle end
struct TestAllownanInt
    a::Int64
end

struct RationalHolder
    r::Rational{Int}
end
Base.:(==)(a::RationalHolder, b::RationalHolder) = a.r == b.r

struct A
    a::Int
    b::Int
    c::Int
    d::Int
end

@noarg mutable struct B
    a::Int
    b::Int
    c::Int
    d::Int
end

struct C
end

struct D
    a::Int
    b::Float64
    c::String
end

struct LotsOfFields
    x1::String
    x2::String
    x3::String
    x4::String
    x5::String
    x6::String
    x7::String
    x8::String
    x9::String
    x10::String
    x11::String
    x12::String
    x13::String
    x14::String
    x15::String
    x16::String
    x17::String
    x18::String
    x19::String
    x20::String
    x21::String
    x22::String
    x23::String
    x24::String
    x25::String
    x26::String
    x27::String
    x28::String
    x29::String
    x30::String
    x31::String
    x32::String
    x33::String
    x34::String
    x35::String
end

struct Wrapper
    x::NamedTuple{(:a, :b), Tuple{Int, String}}
end

@noarg mutable struct UndefGuy
    id::Int
    name::String
end

struct E
    id::Int
    a::A
end

@kwarg struct F
    id::Int
    rate::Float64
    name::String
end

@kwarg struct G
    id::Int
    rate::Float64
    name::String
    f::F
end

struct H
    id::Int
    name::String
    properties::Dict{String, Any}
    addresses::Vector{String}
end

@enum Fruit apple banana

struct I
    id::Int
    name::String
    fruit::Fruit
end

abstract type Vehicle end

struct Car <: Vehicle
    type::String
    make::String
    model::String
    seatingCapacity::Int
    topSpeed::Float64
end

struct Truck <: Vehicle
    type::String
    make::String
    model::String
    payloadCapacity::Float64
end

struct J
    id::Union{Int, Nothing}
    name::Union{String, Nothing}
    rate::Union{Int64, Float64}
end

struct K
    id::Int
    value::Union{Float64, Missing}
end

@kwarg struct System
    duration::Real = 0 # mandatory
    cwd::Union{Nothing, String} = nothing
    environment::Union{Nothing, Dict} = nothing
    batch::Union{Nothing, Dict} = nothing
    shell::Union{Nothing, Dict} = nothing
end


# Keep the System and Q cases next to their types. Compiling them after
# the other typed parses can trigger quadratic work in Julia 1.13.5 during
# inference (JuliaLang/julia#65055).
@testset "abstract Real field" begin
    @test JSON.parse("""{"duration": 3600.0}""", System) == System(duration=3600.0)
end
StructUtils.@defaults struct L
    id::Int
    first_name::String &(json=(name=:firstName,),)
    rate::Float64 = 33.3
end

StructUtils.@tags struct ThreeDates
    date::Date &(json=(dateformat=dateformat"yyyy_mm_dd",),)
    datetime::DateTime &(json=(dateformat=dateformat"yyyy/mm/dd HH:MM:SS",),)
    time::Time &(json=(dateformat=dateformat"HH/MM/SS",),)
end

struct M
    id::Int
    value::Union{Nothing,K}
end

struct Recurs
    id::Int
    value::Union{Nothing,Recurs}
end

struct N
    id::Int
    uuid::UUID
end

struct O
    id::Int
    name::Union{I,L,Missing,Nothing}
end

struct Point
    x::Int
    y::Int
end

@defaults struct P
    num::Int64
    foo::String = "bar"
end

# example from JSON.parse docstring
abstract type AbstractMonster end

struct Dracula <: AbstractMonster
    num_victims::Int
end

JSON.lower(x::Dracula) = (type="vampire", num_victims=x.num_victims)

struct Werewolf <: AbstractMonster
    witching_hour::DateTime
end

JSON.lower(x::Werewolf) = (type="werewolf", witching_hour=x.witching_hour)

JSON.@choosetype AbstractMonster x -> x.monster_type[] == "vampire" ? Dracula : Werewolf

@nonstruct struct Percent <: Number
    value::Float64
end

JSON.lift(::Type{Percent}, x) = Percent(Float64(x))
StructUtils.liftkey(::Type{Percent}, x::String) = Percent(parse(Float64, x))

@defaults struct FrankenStruct
    id::Int = 0
    name::String = "Jim"
    address::Union{Nothing, String} = nothing
    rate::Union{Missing, Float64} = missing
    type::Symbol = :a &(json=(name="franken_type",),)
    notsure::Any = nothing
    monster::AbstractMonster = Dracula(0)
    percent::Percent = Percent(0.0)
    birthdate::Date = Date(0) &(json=(dateformat="yyyy/mm/dd",),)
    percentages::Dict{Percent, Int} = Dict{Percent, Int}()
    json_properties::JSONText = JSONText("")
    matrix::Matrix{Float64} = Matrix{Float64}(undef, 0, 0)
end

@tags struct Q
    id::Int
    any::Any &(choosetype=x -> x.type[] == "int" ? @NamedTuple{type::String, value::Int} : x.type[] == "float" ? @NamedTuple{type::String, value::Float64} : @NamedTuple{type::String, value::String},)
end

@testset "choosetype tag on an Any field" begin
    @test JSON.parse("{\"id\":1,\"any\":{\"type\":\"int\",\"value\":10}}", Q) == Q(1, (type="int", value=10))
    @test JSON.parse("{\"id\":1,\"any\":{\"type\":\"float\",\"value\":3.14}}", Q) == Q(1, (type="float", value=3.14))
    @test JSON.parse("{\"id\":1,\"any\":{\"type\":\"string\",\"value\":\"hi\"}}", Q) == Q(1, (type="string", value="hi"))
    err = try
        JSON.parse("{\"id\":1,\"any\":{\"type\":\"int\",\"value\":1.5}}", Q; error_context=true)
    catch e
        e
    end
    @test err isa JSON.ParseError
    @test err.path == "/any/value" && err.cause isa InexactError
end

# https://github.com/JuliaIO/JSON.jl/issues/453 - custom JSONStyle dictlike dispatch
@kwdef struct DictlikeViaCustomStyle
    vals::Dict{String,Int} = Dict{String,Int}()
end
Base.keytype(::DictlikeViaCustomStyle) = String
Base.valtype(::DictlikeViaCustomStyle) = Int
StructUtils.addkeyval!(a::DictlikeViaCustomStyle, k, v) = StructUtils.addkeyval!(a.vals, k, v)
StructUtils.dictlike(::CustomJSONStyle, ::Type{DictlikeViaCustomStyle}) = true

# https://github.com/JuliaIO/JSON.jl/issues/464 - trait methods for every style, or every JSONStyle
struct PlainStructStyle <: StructUtils.StructStyle end
struct DictlikeForAnyStyle
    vals::Dict{String,Int}
end
StructUtils.initialize(::StructUtils.StructStyle, ::Type{DictlikeForAnyStyle}, source) =
    DictlikeForAnyStyle(Dict{String,Int}())
Base.keytype(::DictlikeForAnyStyle) = String
Base.valtype(::DictlikeForAnyStyle) = Int
StructUtils.addkeyval!(a::DictlikeForAnyStyle, k, v) = (a.vals[k] = v)
StructUtils.dictlike(::StructUtils.StructStyle, ::Type{DictlikeForAnyStyle}) = true
struct DictlikeForJSONStyles
    vals::Dict{String,Int}
end
StructUtils.initialize(::JSON.JSONStyle, ::Type{DictlikeForJSONStyles}, source) =
    DictlikeForJSONStyles(Dict{String,Int}())
Base.keytype(::DictlikeForJSONStyles) = String
Base.valtype(::DictlikeForJSONStyles) = Int
StructUtils.addkeyval!(a::DictlikeForJSONStyles, k, v) = (a.vals[k] = v)
StructUtils.dictlike(::JSON.JSONStyle, ::Type{DictlikeForJSONStyles}) = true
@nonstruct struct NonStructWord
    word::String
end
StructUtils.lift(::Type{NonStructWord}, x::String) = NonStructWord(x)

StructUtils.structlike(::RefValueStyle, ::Type{Base.RefValue{Int}}) = false
StructUtils.lower(::RefValueStyle, x::Base.RefValue{Int}) = x[]
StructUtils.lift(::RefValueStyle, ::Type{Base.RefValue{Int}}, x::Integer) = Ref{Int}(x), nothing

JSON.lower(::DateStringStyle, d::Date) = string(d)
JSON.lift(::DateStringStyle, ::Type{Date}, x::String) = Date(x)
JSON.lower(::DateObjectStyle, d::Date) = (; time=string(d))
JSON.lift(::DateObjectStyle, ::Type{Date}, x::JSON.LazyValue) = Date(x.time[])
JSON.lower(::DateMaterializedObjectStyle, d::Date) = (; time=string(d))
JSON.lift(::DateMaterializedObjectStyle, ::Type{Date}, x::JSON.Object) = Date(x["time"])

# recursive and Any-field targets for the maxdepth tests
struct DepthNode
    children::Vector{DepthNode}
end
struct DepthBox
    x::Any
end

@testset "JSON.parse" begin
    @testset "errors" begin
        # Unexpected character in array
        @test_throws ArgumentError JSON.lazy("[1,2,3/4,5,6,7]")[]
        # Unexpected character in object
        @test_throws ArgumentError JSON.lazy("{\"1\":2, \"2\":3 _ \"4\":5}")[]
        # Invalid escaped character
        @test_throws ArgumentError JSON.lazy("[\"alpha\\α\"]")[]
        # Invalid 'simple' and 'unknown value'
        @test_throws ArgumentError JSON.lazy("[tXXe]")[]
        @test_throws ArgumentError JSON.lazy("[fail]")[]
        @test_throws ArgumentError JSON.lazy("∞")[]
        # Invalid number
        @test_throws ArgumentError JSON.lazy("[5,2,-]")[]
        @test_throws ArgumentError JSON.lazy("[5,2,+β]")[]
        # Incomplete escape
        @test_throws ArgumentError JSON.lazy("\"\\")[]
        @test_throws ArgumentError JSON.lazy("[\"🍕\"_\"🍕\"")[]
        # incomplete surrogate pair *doesn't* throw, but resulting string is invalid utf8
        # https://github.com/JuliaIO/JSON.jl/issues/232
        x = JSON.parse("{\"id\":\"5\",\"name\":\"IllegalUnicodehalf-surrogateU+D800\",\"url\":\"http://www.example.com/#\\\\\\ud800\\\\\\u597D\",\"expect_url\":\"http://www.example.com/#\\\\\\uFFFD\\\\\\u597D\"}")
        @test !isvalid(x.url)
        @test x.url == "http://www.example.com/#\\\ud800\\好"
    end # @testset "errors"

    @testset "truncated input reports UnexpectedEOF" begin
        # UnexpectedEOF is raised at the byte we wanted to read, i.e. one past
        # the end, so building the error message used to slice out of bounds and
        # throw BoundsError from the error path itself.
        for str in ("{", "[", "[1", "[1,", "\"a", "{\"a\"", "{\"a\":", "{\"a\":1,",
                    " ", "\n", "\t", "{\"a\":[1,2", "-")
            @test_throws ArgumentError JSON.parse(str)
        end
        # Same for the typed and lazy entry points.
        @test_throws ArgumentError JSON.parse("{\"a\":", @NamedTuple{a::Int})
        @test_throws ArgumentError JSON.parse("{\"x\":\"a\"", DepthBox)
        @test_throws ArgumentError JSON.parse("   ", DepthBox)
        @test_throws ArgumentError JSON.lazy("{\"a\":")[]
        # ...and when the buffer is bytes rather than a string.
        @test_throws ArgumentError JSON.parse(Vector{UInt8}("{\"a\":"))

        # The message still carries a correct position, line number and snippet.
        err = try
            JSON.parse("{\n  \"a\": 1,\n  \"b\":")
            nothing
        catch e
            e
        end
        @test err isa ArgumentError
        msg = err.msg
        @test occursin("UnexpectedEOF", msg)
        @test occursin("byte position 18", msg) || occursin("byte position 19", msg)
        @test occursin("line 3", msg)
        @test occursin("<EOF>", msg)
    end # @testset "truncated input reports UnexpectedEOF"

    @testset "nesting deeper than maxdepth" begin
        nested(n) = repeat("[", n) * repeat("]", n)
        tree(n) = repeat("{\"children\":[", n) * repeat("]}", n) # 2 levels per n
        depthmsg(f) = try f(); "" catch e; e isa ArgumentError ? e.msg : string(typeof(e)) end
        # the default limit is 512 levels; the 513th is refused before recursing
        @test length(JSON.parse(nested(512))) == 1
        @test occursin("exceeds the `maxdepth` limit of 512", depthmsg(() -> JSON.parse(nested(513))))
        # unterminated input far past the limit stops at the limit on every
        # entry point instead of overflowing the stack
        deep = repeat("[", 100_000)
        for f in (() -> JSON.parse(deep), () -> JSON.parse(deep, Any),
                  () -> JSON.parse(deep, Vector{Any}), () -> JSON.parse(deep; dicttype=Dict{String,Any}),
                  () -> JSON.parse(Vector{UInt8}(deep)), () -> JSON.lazy(deep)[],
                  () -> JSON.parse(repeat("{\"a\":", 100_000)),
                  () -> JSON.parse!(repeat("{\"a\":", 100_000), Dict{String,Any}()),
                  () -> JSON.parse(tree(50_000), DepthNode),
                  () -> JSON.parse("{\"x\":$deep", DepthBox),
                  () -> JSON.parse("{\"skipped\":$deep", DepthBox),
                  () -> JSON.parse("[$deep", Tuple{Vector{Any}}),
                  () -> JSON.parse(deep, Vector{Any}; style=CustomJSONStyle()),
                  () -> JSON.parse(deep; jsonlines=true))
            @test occursin("`maxdepth` limit of 512", depthmsg(f))
        end
        @test !JSON.isvalidjson(deep)
        # with error_context the limit error arrives as the ParseError cause
        err = try JSON.parse(tree(300), DepthNode; error_context=true) catch e; e end
        @test err isa JSON.ParseError && err.cause isa ArgumentError
        # typed targets get the full 512 levels too
        @test JSON.parse(tree(256), DepthNode) isa DepthNode
        # maxdepth raises or lowers the limit
        @test length(JSON.parse(nested(1000); maxdepth=1000)) == 1
        @test occursin("limit of 1000", depthmsg(() -> JSON.parse(nested(1001); maxdepth=1000)))
        @test JSON.parse("[1]"; maxdepth=1) == [1]
        @test length(JSON.parse(nested(600); maxdepth=typemax(Int))) == 1
        @test JSON.parse("{\"x\":1}", DepthBox; maxdepth=1).x == 1
        @test occursin("limit of 1", depthmsg(() -> JSON.parse("[[1]]"; maxdepth=1)))
        @test occursin("limit of 1", depthmsg(() -> JSON.parse("{\"x\":[1]}", DepthBox; maxdepth=1)))
    end # @testset "nesting deeper than maxdepth"

    # JSON.jl pre-1.0 compat
    x = JSON.parse("{}")
    @test isempty(x) && typeof(x) == JSON.Object{String, Any}
    x = JSON.parsefile(makefile("empty_object.json", "{}"))
    @test isempty(x) && typeof(x) == JSON.Object{String, Any}
    x = JSON.parsefile(makefile("empty_object.json", "{}"), Any)
    @test isempty(x) && typeof(x) == JSON.Object{String, Any}
    x = Dict{String, Any}()
    JSON.parsefile!(makefile("empty_object.json", "{}"), x)
    @test isempty(x)
    io = IOBuffer()
    write(io, "{}")
    seekstart(io)
    x = JSON.parse(io)
    @test isempty(x) && typeof(x) == JSON.Object{String, Any}
    seekstart(io)
    x = Dict{String, Any}()
    JSON.parse!(io, x)
    @test isempty(x)
    seekstart(io)
    @test JSON.isvalidjson(io)
    open(makefile("empty_object.json", "{}"), "r") do io
        x = Dict{String, Any}()
        JSON.parse!(io, x)
        @test isempty(x)
    end
    open(makefile("empty_object.json", "{}"), "r") do io
        @test JSON.isvalidjson(io)
    end
    @test JSON.isvalidjson("{}")
    @test !JSON.isvalidjson("{JSON")
    @test !JSON.isvalidjson("JSON")
    @test !JSON.isvalidjson(collect(codeunits("JSON")))
    # skipping a number checks its grammar without converting it
    @test JSON.isvalidjson("[0, -0.5, 1e5, -1.5E-10, 123456789012345678901234567890, 1.5e400]")
    @test !any(JSON.isvalidjson, ("[01]", "[1.]", "[-]", "[1e]", "[.5]", "[+1]", "[1.5x]"))
    # Julia's `f` exponent marker is not JSON
    @test !any(JSON.isvalidjson, ("1.5f3", "[1.5f3]", "{\"a\":2.5F-1}", "[-0.5F-2]"))
    @test_throws ArgumentError JSON.parse("1.5f3")
    @test_throws ArgumentError JSON.parse("[1.5f3]", Vector{Float64})
    # fraction digits are scanned 8 bytes at a time while 8 remain: every length up to 20,
    # at the end of the input and before a delimiter, an exponent or a non-digit byte
    for n in 1:20
        s = "0." * first("1234567890123456789012", n)
        x = Base.parse(Float64, s)
        @test JSON.parse(s) === x && JSON.parse(Vector{UInt8}(s)) === x
        @test JSON.parse("[$s,$s]") == [x, x]
        @test JSON.parse("$(s)e2", Float64) === Base.parse(Float64, "$(s)e2")
        @test JSON.isvalidjson("[$s]") && !JSON.isvalidjson("[$(s)a]") && !JSON.isvalidjson("[$(s)é]")
    end
    @test JSON.isvalidjson("[NaN, -Infinity, +1]"; allownan=true)
    # isvalidjson, and values a typed parse skips, refuse what `parse` refuses:
    # content after the value and invalid escapes (#511)
    for s in ("[1] x", "[1]]", "{}}", "2@", "\"a\" \"b\"", "[\"\\x\"]", "[\"\\u12\"]", "{\"a\\q\":1}",
              "[\"\\uD800\\u\"]", "[\"\\\t\"]", "[\"\\U0041\"]", "\"\\u00e")
        @test !JSON.isvalidjson(s)
        @test_throws ArgumentError JSON.parse(s)
        @test_throws ArgumentError JSON.parse(s, JSON.JSONText)
    end
    @test JSON.isvalidjson(" [1] \n")
    @test JSON.isvalidjson("[\"\\\"\\\\\\/\\b\\f\\n\\r\\t\\u00e9\\uD834\\uDD1E\"]")
    @test JSON.parse("\"" * "\\n\\u00e9\\t"^32 * "\"") == "\né\t"^32
    @test !JSON.isvalidjson("\"" * "\\n"^16 * "\\u00e\"")
    @test !JSON.isvalidjson("\"" * "\\t"^16 * "\\")
    # strings are scanned 8 bytes at a time: a closing quote, escape or control character at each
    # offset of a word and next to the end of the input; String, byte-vector and skipped values
    for n in 0:17, m in (0, 3, 9)
        a, b = "a"^n, "é\x7f"^m
        for (s, x) in ("\"$a$b\"" => "$a$b", "[\"$a\",\"$b$a\"]" => ["$a", "$b$a"], "{\"$a$b\":\"$b\"}" => Dict("$a$b" => b),
                       "\"$a\\n$b\\\"\"" => "$a\n$b\"", "[\"$b$a\\u00e9\"]" => ["$b$(a)é"])
            @test JSON.parse(s) == x
            @test JSON.parse(Vector{UInt8}(s)) == x
            @test JSON.isvalidjson(s) && JSON.isvalidjson("[$s,1]")
            @test JSON.lazy("[$s,2]")[2][] == 2
        end
        for c in ('\0', '\t', '\n', '\x1f'), s in ("\"$a$c$b\"", "\"$a\\n$b$c\"")
            @test !JSON.isvalidjson(s)
            @test_throws ArgumentError JSON.parse(s)
        end
        @test !JSON.isvalidjson("\"$a$b") && !JSON.isvalidjson("[\"$a\\\"$b]")
        @test_throws ArgumentError JSON.parse("\"$a$b")
    end
    @test_throws ArgumentError JSON.parse("{\"a\":1,\"b\":\"\\x\"}", @NamedTuple{a::Int})
    x = JSON.parse("{}")
    @test isempty(x) && typeof(x) == JSON.Object{String, Any}
    @test_throws ArgumentError JSON.parse(JSON.LazyValue(".", 1, JSON.JSONTypes.OBJECT, JSON.LazyOptions(), true, Int32(0)))
    x = JSON.lazy("1")
    @test_throws ArgumentError JSON.StructUtils.applyeach((k, v) -> nothing, x)
    x = JSON.parse("{\"a\": 1}")
    @test !isempty(x) && x["a"] == 1 && typeof(x) == JSON.Object{String, Any}
    x = JSON.parse("{\"a\": 1, \"b\": null, \"c\": true, \"d\": false, \"e\": \"\", \"f\": [], \"g\": {}}")
    @test !isempty(x) && x["a"] == 1 && x["b"] === nothing && x["c"] === true && x["d"] === false && x["e"] == "" && x["f"] == Any[] && x["g"] == JSON.Object{String, Any}()
    # https://github.com/JuliaIO/JSON.jl/issues/456
    x = JSON.parse("{\"a\": 1}", JSON.Object)
    @test x isa JSON.Object{String, Any} && x["a"] == 1
    # custom dicttype
    x = JSON.parse("{\"a\": 1, \"b\": null, \"c\": true, \"d\": false, \"e\": \"\", \"f\": [], \"g\": {}}"; dicttype=Dict{String, Any})
    # test that x isa Dict and nested x.g is also a Dict
    @test x isa Dict{String, Any} && !isempty(x) && x["a"] == 1 && x["b"] === nothing && x["c"] === true && x["d"] === false && x["e"] == "" && x["f"] == Any[] && x["g"] == Dict{String, Any}() && typeof(x["g"]) == Dict{String, Any}
    # alternative key types
    x = JSON.parse("{\"a\": 1, \"b\": null}"; dicttype=JSON.Object{Symbol, Any})
    @test x isa JSON.Object{Symbol, Any} && !isempty(x) && x[:a] == 1 && x[:b] === nothing
    x = JSON.parse("{\"apple\": 1, \"banana\": null}"; dicttype=JSON.Object{Fruit, Any})
    @test x isa JSON.Object{Fruit, Any} && !isempty(x) && x[apple] == 1 && x[banana] === nothing
    x = JSON.parse("[]")
    @test isempty(x) && x == Any[]
    x = JSON.parse("[1, null, true, false, \"\", [], {}]")
    @test !isempty(x) && x[1] == 1 && x[2] === nothing && x[3] === true && x[4] === false && x[5] == "" && x[6] == Any[] && x[7] == JSON.Object{String, Any}()
    x = JSON.parse("1")
    @test x == 1
    x = JSON.parse("true")
    @test x === true
    x = JSON.parse("false")
    @test x === false
    x = JSON.parse("null")
    @test x === nothing
    x = JSON.parse("\"\"")
    @test x == ""
    x = JSON.parse("\"a\"")
    @test x == "a"
    x = JSON.parse("\"\\\"\"")
    @test x == "\""
    x = JSON.parse("\"\\\\\"")
    @test x == "\\"
    x = JSON.parse("\"\\/\"")
    @test x == "/"
    x = JSON.parse("\"\\b\"")
    @test x == "\b"
    x = JSON.parse("\"\\f\"")
    @test x == "\f"
    x = JSON.parse("\"\\n\"")
    @test x == "\n"
    x = JSON.parse("\"\\r\"")
    @test x == "\r"
    x = JSON.parse("\"\\t\"")
    @test x == "\t"
    x = JSON.parse("\"\\u0000\"")
    @test x == "\0"
    x = JSON.parse("\"\\uD83D\\uDE00\"")
    @test x == "😀"
    # a surrogate that isn't a high surrogate followed by a low one is kept as a lone surrogate
    @test JSON.parse("\"\\ud800\"") == "\ud800"
    @test JSON.parse("\"\\ud800x\"") == "\ud800x"
    @test JSON.parse("\"\\ud800\\u0041\"") == "\ud800A"
    @test JSON.parse("\"\\ud800\\ud800\"") == "\ud800\ud800"
    @test JSON.parse("\"\\udc00\\ud800\\udc00\"") == "\udc00\U10000"
    # escapes at each offset of the 8-byte words that unescaping copies, next to the string's end,
    # and as the whole string; String and byte-vector input
    for n in 0:17, (esc, dec) in ("\\n" => "\n", "\\\"" => "\"", "\\\\" => "\\", "\\u00e9" => "é",
                                  "\\uD83D\\uDE00" => "😀", "\\ud800" => "\ud800")
        a, b = "a"^n, "é"^(n % 5)
        for (s, x) in ("\"$a$esc$b\"" => "$a$dec$b", "[\"$esc$a\",\"$a$esc\"]" => ["$dec$a", "$a$dec"],
                       "{\"$a$esc\":\"$esc$esc$a\"}" => Dict("$a$dec" => "$dec$dec$a"))
            @test JSON.parse(s) == x
            @test JSON.parse(Vector{UInt8}(s)) == x
        end
    end
    @test_throws ArgumentError JSON.parse("[\"" * "a"^9 * "\\x" * "a"^9 * "\"]")
    x = JSON.parse("\"\\u0061\"")
    @test x == "a"
    x = JSON.parse("\"\\u2028\"")
    @test x == "\u2028"
    x = JSON.parse("\"\\u2029\"")
    @test x == "\u2029"
    @test_throws ArgumentError JSON.parse("nula")
    @test_throws ArgumentError JSON.parse("nul")
    @test_throws ArgumentError JSON.parse("trub")
    # allownan for parsing normally invalid json values
    @test JSON.parse("NaN"; allownan=true) === NaN
    @test JSON.parse("Inf"; inf="Inf", allownan=true) === Inf
    @test JSON.parse("Infinity"; allownan=true) === Inf
    @test JSON.parse("-Infinity"; allownan=true) === -Inf
    @test JSON.parse("Inf"; allownan=true) === Inf
    @test JSON.parse("-Inf"; allownan=true) === -Inf
    @test isequal(JSON.parse("[Inf,NaN,-Infinity]"; allownan=true), [Inf, NaN, -Inf])
    @test_throws ArgumentError JSON.parse("-"; allownan=true)
    @test_throws ArgumentError JSON.parse("+"; allownan=true)
    @test JSON.parse("+1"; allownan=true) === 1.0
    @test JSON.parse("+Inf"; allownan=true) === Inf
    @test isnan(JSON.parse("0"; allownan=true, nan="0"))
    @test JSON.parse("1"; allownan=true, inf="1") === Inf
    @test JSON.parse("-1"; allownan=true, ninf="-1") === -Inf
    @test_throws InexactError JSON.parse("0", Int64; allownan=true, nan="0")
    for source in ("01", "1.", "1e", "1e+", "1.0e-", "nan", "inf")
        @test_throws ArgumentError JSON.parse(source; allownan=true)
        @test_throws ArgumentError JSON.parse(source, Int64; allownan=true)
    end
    # allownan=true materializes all numbers as Float64 when no type is requested...
    @test JSON.parse("1"; allownan=true) === 1.0
    @test JSON.parse("[1,2.5]"; allownan=true) == [1.0, 2.5]
    @test only(JSON.parse("[1]", Vector{Any}; allownan=true)) === 1.0
    @test JSON.parse("1", Float64; allownan=true) === 1.0
    @test JSON.parse("[1,2]", Vector{Float64}; allownan=true) == [1.0, 2.0]
    for T in (Float16, Float32, Float64, BigFloat, Real, Number, Any)
        @test signbit(JSON.parse("-0", T; allownan=true))
        @test signbit(only(JSON.parse(b"[-0]", Vector{T}; allownan=true)))
    end
    # ...but a requested type parses the token exactly (#478)
    @test JSON.parse(string(typemax(Int64)), Int64; allownan=true) === typemax(Int64)
    @test JSON.parse(string(typemin(Int64)), Int64; allownan=true) === typemin(Int64)
    @test JSON.parse(string(typemax(UInt64)), UInt64; allownan=true) === typemax(UInt64)
    @test JSON.parse(string(typemax(Int128)), Int128; allownan=true) === typemax(Int128)
    @test JSON.parse("9007199254740993e0", Int64; allownan=true) === Int64(9007199254740993)
    @test JSON.parse("[9007199254740993e0]", Vector{Int64}; allownan=true) == Int64[9007199254740993]
    @test JSON.parse("9223372036854775807.0", Int64; allownan=true) === typemax(Int64)
    @test JSON.parse("-9223372036854775808.0", Int64; allownan=true) === typemin(Int64)
    @test JSON.parse("18446744073709551615.0", UInt64; allownan=true) === typemax(UInt64)
    @test JSON.parse("1000000000000000000000000000000000000000e-39", Int64; allownan=true) === Int64(1)
    @test JSON.parse("-1000000000000000000000000000000000000000e-39", Int64; allownan=true) === Int64(-1)
    @test_throws InexactError JSON.parse("1.5", Int64; allownan=true)
    @test_throws InexactError JSON.parse("1.25e1", Int64; allownan=true)
    @test_throws InexactError JSON.parse("1000000000000000000000000000000000000000e-40", Int64; allownan=true)
    @test_throws InexactError JSON.parse("1e1000000000", Int64; allownan=true)
    @test_throws InexactError JSON.parse("1e-1000000000", Int64; allownan=true)
    @test_throws InexactError JSON.parse("1e-$(repeat("9", 1000))", Int64; allownan=true)
    @test_throws InexactError JSON.parse("$(repeat("9", 1000))e-1", Int64; allownan=true)
    @test_throws InexactError JSON.parse("$(repeat("9", 40))e-$(repeat("9", 1000))", Int64; allownan=true)
    @test_throws InexactError JSON.parse("1e1000000000", BigInt; allownan=true)
    @test JSON.parse("{\"a\":$(typemax(Int64))}", TestAllownanInt; allownan=true).a === typemax(Int64)
    mktempdir() do dir
        file = joinpath(dir, "typed-integer.json")
        for value in (typemin(Int64), typemax(Int64), Int64(2)^53 + 1)
            JSON.json(file, TestAllownanInt(value); allownan=true)
            @test JSON.parsefile(file, TestAllownanInt; allownan=true).a === value
        end
    end
    for T in (Bool, Int8, UInt8, Int16, UInt16, Int32, UInt32, Int64, UInt64, Int128, UInt128)
        for value in (typemin(T), typemax(T)), source in (
            string(BigInt(value), ".0"),
            string(BigInt(value), "e0"),
            string(BigInt(value) * 10, "e-1"),
        )
            @test JSON.parse(source, T; allownan=true) === value
            @test only(JSON.parse(Vector{UInt8}(codeunits("[ $source ]")), Vector{T}; allownan=true)) === value
        end
        @test_throws InexactError JSON.parse(string(BigInt(typemax(T)) + 1, ".0"), T; allownan=true)
        @test_throws InexactError JSON.parse(string(BigInt(typemin(T)) - 1, "e0"), T; allownan=true)
    end
    # jsonlines support
    @test JSON.parse("1"; jsonlines=true) == [1]
    @test JSON.parse("1 \t"; jsonlines=true) == [1]
    @test JSON.parse("1 \t\r"; jsonlines=true) == [1]
    @test JSON.parse("1 \t\r\n"; jsonlines=true) == [1]
    @test JSON.parse("1 \t\r\nnull"; jsonlines=true) == [1, nothing]
    @test JSON.lazy("1\nnull"; jsonlines=true)[] == [1, nothing]
    @test JSON.parse("1\n\n2\n\n"; jsonlines=true) == [1, 2]
    # auto-detected jsonlines
    @test JSON.parsefile(makefile("jsonlines.jsonl", "1\n2\n3\n4")) == [1, 2, 3, 4]
    # missing newline
    @test_throws ArgumentError JSON.parse("1 \t\bnull"; jsonlines=true)
    # input with no lines is an empty array, including what `JSON.json([]; jsonlines=true)` writes
    for empty in ("", "\n", " \t\r\n\n", "\ufeff", "\ufeff\n")
        @test JSON.parse(empty; jsonlines=true) == []
        @test JSON.parse(Vector{UInt8}(empty); jsonlines=true) == []
        @test JSON.parse(empty, Vector{Int}; jsonlines=true) == Int[]
        @test JSON.isvalidjson(empty; jsonlines=true)
        @test isempty(JSON.lazy(empty; jsonlines=true)[])
    end
    @test JSON.parse(JSON.json([]; jsonlines=true); jsonlines=true) == []
    @test_throws ArgumentError JSON.parse("", Tuple{Int}; jsonlines=true)
    @test_throws ArgumentError JSON.parse("1\n2", Tuple{Int,Int}; jsonlines=true)
    @test JSON.parsefile(makefile("empty.jsonl", "")) == []
    @test_throws ArgumentError JSON.parse("")
    @test_throws ArgumentError JSON.parse("\xff\xfe"; jsonlines=true)
    @test JSON.parse("1\n2\n3\n4"; jsonlines=true) == [1, 2, 3, 4]
    @test JSON.parse("[1]\n[2]\n[3]\n[4]"; jsonlines=true) == [[1], [2], [3], [4]]
    @test JSON.parse("{\"a\": 1}\n{\"b\": 2}\n{\"c\": 3}\n{\"d\": 4}"; jsonlines=true) == [Dict("a" => 1), Dict("b" => 2), Dict("c" => 3), Dict("d" => 4)]
    @test JSON.parse("""
    ["Name", "Session", "Score", "Completed"]
    ["Gilbert", "2013", 24, true]
    ["Alexa", "2013", 29, true]
    ["May", "2012B", 14, false]
    ["Deloise", "2012A", 19, true]
    """; jsonlines=true, allownan=true) ==
    [["Name", "Session", "Score", "Completed"],
     ["Gilbert", "2013", 24, true],
     ["Alexa", "2013", 29, true],
     ["May", "2012B", 14, false],
     ["Deloise", "2012A", 19, true]]
    @test JSON.parse("""
    {"name": "Gilbert", "wins": [["straight", "7♣"], ["one pair", "10♥"]]}
    {"name": "Alexa", "wins": [["two pair", "4♠"], ["two pair", "9♠"]]}
    {"name": "May", "wins": []}
    {"name": "Deloise", "wins": [["three of a kind", "5♣"]]}
    """; jsonlines=true) ==
    [Dict("name" => "Gilbert", "wins" => [["straight", "7♣"], ["one pair", "10♥"]]),
     Dict("name" => "Alexa", "wins" => [["two pair", "4♠"], ["two pair", "9♠"]]),
     Dict("name" => "May", "wins" => []),
     Dict("name" => "Deloise", "wins" => [["three of a kind", "5♣"]])]
    
    @test_throws ArgumentError JSON.parse("{\"a\" 1}")
    @test_throws ArgumentError JSON.parse("123a")
    @test_throws ArgumentError JSON.parse("123.4a")
    @test_throws ArgumentError JSON.parse("[1]e")
    @test_throws ArgumentError JSON.parse("\"abc\"e+")
    @test_throws ArgumentError JSON.parse("1a\n2\n3"; jsonlines=true)
    @test_throws ArgumentError JSON.parse("1\n2\n3a"; jsonlines=true)
    @test_throws ArgumentError JSON.parse(" 123a")

    @testset "Number parsing" begin
        @test JSON.parse("1") === Int64(1)
        @test JSON.parse("1 ") === Int64(1)
        @test JSON.parse("-1") === Int64(-1)
        @test_throws ArgumentError JSON.parse("1.")
        @test_throws ArgumentError JSON.parse("-1.")
        @test_throws ArgumentError JSON.parse("-1. ")
        @test JSON.parse("1.1") === 1.1
        @test JSON.parse("1e1") === 10.0
        @test JSON.parse("1E23") === 1e23
        # @test JSON.parse("1f23") === 1f23
        # @test JSON.parse("1F23") === 1f23
        @test JSON.parse("100000000000000000000000") == 100000000000000000000000
        for T in (Int8, Int16, Int32, Int64, Int128)
            @test JSON.parse(string(T(1))) == T(1)
            @test JSON.parse(string(T(-1))) == T(-1)
        end

        @test JSON.parse("428.0E+03") === 428e3
        @test JSON.parse("1e+1") === 10.0
        @test JSON.parse("1e-1") === 0.1
        @test JSON.parse("1.1e1") === 11.0
        @test JSON.parse("1.1e+1") === 11.0
        @test JSON.parse("1.1e-1") === 0.11
        @test JSON.parse("1.1e-01") === 0.11
        @test JSON.parse("1.1e-001") === 0.11
        @test JSON.parse("1.1e-0001") === 0.11
        @test JSON.parse("9223372036854775797") === 9223372036854775797
        @test JSON.parse("9223372036854775798") === 9223372036854775798
        @test JSON.parse("9223372036854775799") === 9223372036854775799
        @test JSON.parse("9223372036854775800") === 9223372036854775800
        @test JSON.parse("9223372036854775801") === 9223372036854775801
        @test JSON.parse("9223372036854775802") === 9223372036854775802
        @test JSON.parse("9223372036854775803") === 9223372036854775803
        @test JSON.parse("9223372036854775804") === 9223372036854775804
        @test JSON.parse("9223372036854775805") === 9223372036854775805
        @test JSON.parse("9223372036854775806") === 9223372036854775806
        @test JSON.parse("9223372036854775807") === 9223372036854775807
        @test JSON.parse("-9223372036854775808") === typemin(Int64)
        x = JSON.parse("-9223372036854775809")
        @test x isa BigInt && x == -9223372036854775809
        # long mantissas and negative zeros that Parsers < 2.8.8 crashed on or misparsed
        # (Base.parse(Float64, ...) itself throws on this one, so compare directly)
        @test JSON.parse("295574326048237151328925.8099133506971425945276929554326e-440") === 0.0
        for source in ("-773185451005006305224330936226383685.195e3",
                       "0.72741733550162454424961322208253163690E+61",
                       "-75738806850214820018096823497.7e229")
            @test JSON.parse(source) === Base.parse(Float64, source)
            @test JSON.parse(Vector{UInt8}(codeunits(source))) === Base.parse(Float64, source)
        end
        @test JSON.parse("-0.0e100") === -0.0
        # promote to BigInt
        x = JSON.parse("9223372036854775808")
        # only == here because BigInt don't compare w/ ===
        @test x isa BigInt && x == 9223372036854775808
        x = JSON.parse("170141183460469231731687303715884105727")
        @test x isa BigInt && x == 170141183460469231731687303715884105727
        x = JSON.parse("170141183460469231731687303715884105728")
        @test x isa BigInt && x == 170141183460469231731687303715884105728
        @test JSON.parse("170141183460469231731687303715884105728") !== x
        # 19 digits fit in UInt64 but may overflow Int64. Longer runs can wrap to small values.
        for n in 17:20, sign in ("", "-"), d in ("1", "9")
            s = sign * d^n
            want = parse(BigInt, s)
            got = JSON.parse(s)
            @test got == want && got isa (typemin(Int64) <= want <= typemax(Int64) ? Int64 : BigInt)
            @test only(JSON.parse("[$s]", Vector{Int128})) == want
            @test JSON.parse(s * ".0", Int128) == want
        end
        for n in (big(2)^64, big(2)^64 + 1), sign in (1, -1)
            @test JSON.parse(string(sign * n)) == sign * n
            @test JSON.parse(string(sign * n, ".0"), Int128) == sign * n
        end
        # long integers convert through GMP, whose conversion is subquadratic
        for n in (1999, 2000, 2001, 2002, 5000), sign in ("", "-")
            s = sign * "1" * "7"^(n - 1)
            @test JSON.parse(s) == JSON.parse(Vector{UInt8}(s)) == only(JSON.parse("[$s]")) == parse(BigInt, s)
        end
        long = "9"^3_000_000
        JSON.parse(long)
        # converting by limb-sized chunks took about 8 seconds here
        @test @elapsed(JSON.parse(long)) < 3
        # each long integer once cost time proportional to the whole document (about 5 s here)
        many = "[" * join(fill("7"^2100, 4000), ",") * "]"
        @test JSON.parse(many)[end] == parse(BigInt, "7"^2100)
        @test @elapsed(JSON.parse(many)) < 2
        # BigFloat
        @test JSON.parse("1.7976931348623157e310") == big"1.7976931348623157e310"

        # zeros
        @test JSON.parse("0") === Int64(0)
        @test JSON.parse("0e0") === 0.0
        @test JSON.parse("-0e0") === -0.0
        @test JSON.parse("0e-0") === 0.0
        @test JSON.parse("-0e-0") === -0.0
        @test JSON.parse("0e+0") === 0.0
        @test JSON.parse("-0e+0") === -0.0
        @test JSON.parse("0e+01234567890123456789") == big"0.0"
        @test JSON.parse("0.00e-01234567890123456789") == big"0.0"
        @test JSON.parse("-0e+01234567890123456789") == big"0.0"
        @test JSON.parse("-0.00e-01234567890123456789") == big"0.0"
        @test JSON.parse("0e291") === 0.0
        @test JSON.parse("0e292") === 0.0
        @test JSON.parse("0e347") == big"0.0"
        @test JSON.parse("0e348") == big"0.0"
        @test JSON.parse("-0e291") === -0.0
        @test JSON.parse("-0e292") === -0.0
        @test JSON.parse("-0e347") == big"0.0"
        @test JSON.parse("-0e348") == big"0.0"
        @test JSON.parse("2e-324") === 0.0
        # extremes
        @test JSON.parse("1e310") == big"1e310"
        @test JSON.parse("-1e310") == big"-1e310"
        @test JSON.parse("1e-305") === 1e-305
        @test JSON.parse("1e-306") === 1e-306
        @test JSON.parse("1e-307") === 1e-307
        @test JSON.parse("1e-308") === 1e-308
        @test JSON.parse("1e-309") === 1e-309
        @test JSON.parse("1e-310") === 1e-310
        @test JSON.parse("1e-322") === 1e-322
        @test JSON.parse("5e-324") === 5e-324
        @test JSON.parse("4e-324") === 5e-324
        @test JSON.parse("3e-324") === 5e-324
        # errors
        @test_throws ArgumentError JSON.parse("1e")
        @test_throws ArgumentError JSON.parse("1.0ea")
        @test_throws ArgumentError JSON.parse("1e+")
        @test_throws ArgumentError JSON.parse("1e-")
        @test_throws ArgumentError JSON.parse(".")
        @test_throws ArgumentError JSON.parse("1.a")
        @test_throws ArgumentError JSON.parse("1e1.")
        @test_throws ArgumentError JSON.parse("-")
        @test_throws ArgumentError JSON.parse("1.1.")
        @test_throws ArgumentError JSON.parse("+0e0")
        @test_throws ArgumentError JSON.parse("+0e+0")
        @test_throws ArgumentError JSON.parse("+0e-0")
        @test_throws ArgumentError JSON.parse(".1")
        @test_throws ArgumentError JSON.parse("+1")
    end
    @testset "JSON.parse with types" begin
        obj = JSON.parse("""{ "a": 1,"b": 2,"c": 3,"d": 4}""", A)
        @test obj == A(1, 2, 3, 4)
        @test JSON.parse("""{ "a": 1,"b": 2,"c": 3,"d": 4, "e": 5}""", A) == A(1, 2, 3, 4)
        # test order doesn't matter
        obj2 = JSON.parse("""{ "d": 1,"b": 2,"c": 3,"a": 4}""", A)
        @test obj2 == A(4, 2, 3, 1)
        # NamedTuple
        obj = JSON.parse("""{ "d": 1,"b": 2,"c": 3,"a": 4}""", NamedTuple{(:a, :b, :c, :d), Tuple{Int, Int, Int, Int}})
        @test obj == (a = 4, b = 2, c = 3, d = 1)
        @test JSON.parse("{}", C) === C()
        # we also support materializing singleton from JSON.json output
        @test JSON.parse("\"C()\"", C) === C()
        obj = B()
        JSON.parse!("""{ "a": 1,"b": 2,"c": 3,"d": 4}""", obj)
        @test obj.a == 1 && obj.b == 2 && obj.c == 3 && obj.d == 4
        obj = JSON.parse("""{ "a": 1,"b": 2,"c": 3,"d": 4}""", B)
        @test obj.a == 1 && obj.b == 2 && obj.c == 3 && obj.d == 4
        # can materialize json array into struct assuming field order
        obj = JSON.parse("""[1, 2, 3, 4]""", A)
        @test obj == A(1, 2, 3, 4)
        # must be careful though because we don't check that the array is the same length as the struct
        @test JSON.parse("""[1, 2, 3, 4, 5]""", A) == A(1, 2, 3, 4)
        @test_throws Any JSON.parse("""[1, 2, 3]""", A)
        # materialize singleton from empty json array
        @test JSON.parse("""[]""", C) == C()
        # materialize mutable from json array
        obj = JSON.parse("""[1, 2, 3, 4]""", B)
        @test obj.a == 1 && obj.b == 2 && obj.c == 3 && obj.d == 4
        obj = B()
        JSON.parse!("""[1, 2, 3, 4]""", obj)
        @test obj.a == 1 && obj.b == 2 && obj.c == 3 && obj.d == 4
        # materialize kwdef from json array
        obj = JSON.parse("""[1, 3.14, "hey there sailor"]""", F)
        @test obj == F(1, 3.14, "hey there sailor")
        # materialize NamedTuple from json array
        obj = JSON.parse("""[1, 3.14, "hey there sailor"]""", NamedTuple{(:id, :rate, :name), Tuple{Int, Float64, String}})
        @test obj == (id = 1, rate = 3.14, name = "hey there sailor")
        # materialize Tuple from json array
        obj = JSON.parse("""[1, 3.14, "hey there sailor"]""", Tuple{Int, Float64, String})
        @test obj == (1, 3.14, "hey there sailor")
        obj = JSON.parse("""{ "a": 1,"b": 2.0,"c": "3"}""", Tuple{Int, Float64, String})
        @test obj == (1, 2.0, "3")
        obj = JSON.parse("""{ "a": 1,"b": 2.0,"c": "3"}""", D)
        @test obj == D(1, 2.0, "3")
        obj = JSON.parse("""{ "x1": "1","x2": "2","x3": "3","x4": "4","x5": "5","x6": "6","x7": "7","x8": "8","x9": "9","x10": "10","x11": "11","x12": "12","x13": "13","x14": "14","x15": "15","x16": "16","x17": "17","x18": "18","x19": "19","x20": "20","x21": "21","x22": "22","x23": "23","x24": "24","x25": "25","x26": "26","x27": "27","x28": "28","x29": "29","x30": "30","x31": "31","x32": "32","x33": "33","x34": "34","x35": "35"}""", LotsOfFields)
        @test obj == LotsOfFields("1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20", "21", "22", "23", "24", "25", "26", "27", "28", "29", "30", "31", "32", "33", "34", "35")
        obj = JSON.parse("""{ "x": {"a": 1, "b": "2"}}""", Wrapper)
        @test obj == Wrapper((a=1, b="2"))
        obj = JSON.parse!("""{ "id": 1, "name": "2"}""", UndefGuy)
        @test obj.id == 1 && obj.name == "2"
        obj = JSON.parse!("""{ "id": 1}""", UndefGuy)
        @test obj.id == 1 && !isdefined(obj, :name)
        obj = JSON.parse("""{ "id": 1, "a": {"a": 1, "b": 2, "c": 3, "d": 4}}""", E)
        @test obj == E(1, A(1, 2, 3, 4))
        @test_throws ArgumentError JSON.parse("""{ "a": 1,"b": 2,"c": 3,"d": 4, "e": 5}""", A; unknown_fields=:error)
        @test_throws ArgumentError JSON.parse("""{ "id": 1, "a": {"a": 1, "b": 2, "c": 3, "d": 4, "e": 5}}""", E; unknown_fields=:error)
        obj = B()
        @test_throws ArgumentError JSON.parse!("""{ "a": 1,"b": 2,"c": 3,"d": 4, "e": 5}""", obj; unknown_fields=:error)
        @test_throws ArgumentError JSON.parse("""[1, 2, 3, 4, 5]""", A; unknown_fields=:error)
        @test_throws ArgumentError JSON.parse("""{ "a": 1,"b": 2,"c": 3,"d": 4}""", A; unknown_fields=:boom)
        @test_throws ArgumentError JSON.parse("""{ "a": 1}"""; unknown_fields=:error)
        obj = JSON.parse("""{ "id": 1, "rate": 2.0, "name": "3"}""", F)
        @test obj == F(1, 2.0, "3")
        obj = JSON.parse("""{ "id": 1, "rate": 2.0, "name": "3", "f": {"id": 1, "rate": 2.0, "name": "3"}}""", G)
        @test obj == G(1, 2.0, "3", F(1, 2.0, "3"))
        # Dict/Array fields
        obj = JSON.parse("""{ "id": 1, "name": "2", "properties": {"a": 1, "b": 2}, "addresses": ["a", "b"]}""", H)
        @test obj.id == 1 && obj.name == "2" && obj.properties == Dict("a" => 1, "b" => 2) && obj.addresses == ["a", "b"]
        # Enum
        @test JSON.parse("\"apple\"", Fruit) == apple
        @test JSON.parse("""{"id": 1, "name": "2", "fruit": "banana"}  """, I) == I(1, "2", banana)
        # abstract type
        @test JSON.parse("""{"id": 1, "name": "2", "fruit": "banana"}  """, Any) == JSON.Object("id" => 1, "name" => "2", "fruit" => "banana")
        @test JSON.parse("""{"id": 1, "f": {"id": 1, "rate": 2.0, "ints": [1, 2, 3]}}""", @NamedTuple{id::Int, f::Any}) == (id = 1, f = JSON.Object("id" => 1, "rate" => 2.0, "ints" => [1, 2, 3]))

        JSON.@choosetype Vehicle x -> x.type[] == "car" ? Car : x.type[] == "truck" ? Truck : throw(ArgumentError("Unknown vehicle type: $(x.type[])"))

        @test JSON.parse("""{"type": "car","make": "Mercedes-Benz","model": "S500","seatingCapacity": 5,"topSpeed": 250.1}""", Vehicle) == Car("car", "Mercedes-Benz", "S500", 5, 250.1)
        @test JSON.parse("""{"type": "truck","make": "Isuzu","model": "NQR","payloadCapacity": 7500.5}""", Vehicle) == Truck("truck", "Isuzu", "NQR", 7500.5)
        # union
        @test JSON.parse("""{"id": 1, "name": "2", "rate": 3}""", J) == J(1, "2", Int64(3))
        @test JSON.parse("""{"id": null, "name": null, "rate": 3.14}""", J) == J(nothing, nothing, 3.14)
        # test K
        @test JSON.parse("""{"id": 1, "value": null}""", K) == K(1, missing)
        # struct + jsonlines
        for raw in [
            """
            { "a": 1,  "b": 3.14,  "c": "hey" }
            { "a": 2,  "b": 6.28,  "c": "hi"  }
            """,
            # No newline at end
            """
            { "a": 1,  "b": 3.14,  "c": "hey" }
            { "a": 2,  "b": 6.28,  "c": "hi"  }""",
            # No newline, extra whitespace at end
            """
            { "a": 1,  "b": 3.14,  "c": "hey" }
            { "a": 2,  "b": 6.28,  "c": "hi"  }   """,
            # Whitespace at start of line
            """
              { "a": 1,  "b": 3.14,  "c": "hey" }
              { "a": 2,  "b": 6.28,  "c": "hi"  }
            """,
            # Extra whitespace at beginning, end of lines, end of string
            " { \"a\": 1,  \"b\": 3.14,  \"c\": \"hey\" }  \n" *
            "  { \"a\": 2,  \"b\": 6.28,  \"c\": \"hi\"  }  \n  ",
        ]
            for nl in ("\n", "\r", "\r\n")
                jsonl = replace(raw, "\n" => nl)
                dss = JSON.parse(jsonl, Vector{D}, jsonlines=true)
                @test length(dss) == 2
                @test dss[1].a == 1
                @test dss[1].b == 3.14
                @test dss[1].c == "hey"
                @test dss[2].a == 2
                @test dss[2].b == 6.28
                @test dss[2].c == "hi"
            end
        end
        # test L
        @test JSON.parse("""{"id": 1, "firstName": "george", "first_name": "harry"}""", L) == L(1, "george", 33.3)
        # test Char
        @test JSON.parse("\"a\"", Char) == 'a'
        @test JSON.parse("\"\u2200\"", Char) == '∀'
        @test_throws ArgumentError JSON.parse("\"ab\"", Char)
        # test UUID
        @test JSON.parse("\"ffffffff-ffff-ffff-ffff-ffffffffffff\"", UUID) == UUID(typemax(UInt128))
        # test Symbol
        @test JSON.parse("\"a\"", Symbol) == :a
        # test VersionNumber
        @test JSON.parse("\"1.2.3\"", VersionNumber) == v"1.2.3"
        # test Regex
        @test JSON.parse("\"1.2.3\"", Regex) == r"1.2.3"
        # test Dates
        @test JSON.parse("\"2023-02-23T22:39:02\"", DateTime) == DateTime(2023, 2, 23, 22, 39, 2)
        @test JSON.parse("\"2023-02-23\"", Date) == Date(2023, 2, 23)
        @test JSON.parse("\"22:39:02\"", Time) == Time(22, 39, 2)
        @test JSON.parse("{\"date\":\"2023_02_23\",\"datetime\":\"2023/02/23 12:34:56\",\"time\":\"12/34/56\"}", ThreeDates) ==
            ThreeDates(Date(2023, 2, 23), DateTime(2023, 2, 23, 12, 34, 56), Time(12, 34, 56))
        # test Array w/ lifted value
        @test isequal(JSON.parse("[null,null]", Vector{Missing}), [missing, missing])
        # test Matrix
        @test JSON.parse("[[1,3],[2,4]]", Matrix{Int}) == [1 2; 3 4]
        @test JSON.parse("{\"a\": [[1,3],[2,4]]}", NamedTuple{(:a,),Tuple{Matrix{Int}}}) == (a=[1 2; 3 4],)
        # test Matrix w/ lifted value
        @test isequal(JSON.parse("[[null,null],[null,null]]", Matrix{Missing}), [missing missing; missing missing])
        # test lift on Dict values
        obj = JSON.parse("""{\"ffffffff-ffff-ffff-ffff-ffffffffffff\": null,\"ffffffff-ffff-ffff-ffff-fffffffffffe\": null}""", Dict{UUID,Missing})
        @test obj[UUID(typemax(UInt128))] === missing
        @test obj[UUID(typemax(UInt128) - 0x01)] === missing
        # parse! with custom dicttype
        obj = Dict{String, Any}()
        JSON.parse!("""{"a": {"a": 1, "b": 2}, "b": {"a": 3, "b": 4}}""", obj; dicttype=Dict{String, Any})
        @test obj["a"] == Dict("a" => 1, "b" => 2)
        @test obj["b"] == Dict("a" => 3, "b" => 4)
        # nested union struct field
        @test JSON.parse("""{"id": 1, "value": {"id": 1, "value": null}}""", M) == M(1, K(1, missing))
        # recusrive field materialization
        x = JSON.parse("""{ "id": 1, "value": { "id": 2 } }""", Recurs)
        @test x == Recurs(1, Recurs(2, nothing))
        # multidimensional arrays
        # "[[1.0],[2.0]]" => (1, 2)
        m = Matrix{Float64}(undef, 1, 2)
        m[1] = 1
        m[2] = 2
        @test JSON.parse("[[1.0],[2.0]]", Matrix{Float64}) == m
        # "[[1.0,2.0]]" => (2, 1)
        m = Matrix{Float64}(undef, 2, 1)
        m[1] = 1
        m[2] = 2
        @test JSON.parse("[[1.0,2.0]]", Matrix{Float64}) == m
        # "[[[1.0]],[[2.0]]]" => (1, 1, 2)
        m = Array{Float64}(undef, 1, 1, 2)
        m[1] = 1
        m[2] = 2
        @test JSON.parse("[[[1.0]],[[2.0]]]", Array{Float64, 3}) == m
        # "[[[1.0],[2.0]]]" => (1, 2, 1)
        m = Array{Float64}(undef, 1, 2, 1)
        m[1] = 1
        m[2] = 2
        @test JSON.parse("[[[1.0],[2.0]]]", Array{Float64, 3}) == m
        # "[[[1.0,2.0]]]" => (2, 1, 1)
        m = Array{Float64}(undef, 2, 1, 1)
        m[1] = 1
        m[2] = 2
        @test JSON.parse("[[[1.0,2.0]]]", Array{Float64, 3}) == m
        m = Array{Float64}(undef, 1, 2, 3)
        m[1] = 1
        m[2] = 2
        m[3] = 3
        m[4] = 4
        m[5] = 5
        m[6] = 6
        @test JSON.parse("[[[1.0],[2.0]],[[3.0],[4.0]],[[5.0],[6.0]]]", Array{Float64, 3}) == m
        # 0-dimensional array
        m = Array{Float64,0}(undef)
        m[1] = 1.0
        @test JSON.parse("1.0", Array{Float64,0}) == m
        # test custom JSONStyle
        # StructUtils.lift(::CustomJSONStyle, ::Type{UUID}, x) = UUID(UInt128(x))
        # @test JSON.parse("340282366920938463463374607431768211455", UUID; style=CustomJSONStyle()) == UUID(typemax(UInt128))
        # @test JSON.parse("{\"id\": 0, \"uuid\": 340282366920938463463374607431768211455}", N; style=CustomJSONStyle()) == N(0, UUID(typemax(UInt128)))
        # tricky unions
        @test JSON.parse("{\"id\":0}", O) == O(0, nothing)
        @test JSON.parse("{\"id\":0,\"name\":null}", O) == O(0, missing)
        # StructUtils.choosetype(::CustomJSONStyle, ::Type{Union{I,L,Missing,Nothing}}, val) = JSON.gettype(val) == JSON.JSONTypes.NULL ? Missing : hasproperty(val, :fruit) ? I : L
        # @test JSON.parse("{\"id\":0,\"name\":{\"id\":1,\"name\":\"jim\",\"fruit\":\"apple\"}}", O; style=CustomJSONStyle()) == O(0, I(1, "jim", apple))
        # @test JSON.parse("{\"id\":0,\"name\":{\"id\":1,\"firstName\":\"jim\",\"rate\":3.14}}", O; style=CustomJSONStyle()) == O(0, L(1, "jim", 3.14))

        StructUtils.liftkey(::JSON.JSONStyle, ::Type{Point}, x::String) = Point(parse(Int, split(x, "_")[1]), parse(Int, split(x, "_")[2]))
        @test JSON.parse("{\"1_2\":\"hi\"}", Dict{Point, String}) == Dict(Point(1, 2) => "hi")
        # https://github.com/JuliaIO/JSON.jl/issues/422 - numeric dict key round-tripping
        @test JSON.parse(JSON.json(Dict(1=>1)), Dict{Int,Int}) == Dict(1 => 1)
        @test JSON.parse(JSON.json(Dict(1=>"a", 2=>"b")), Dict{Int,String}) == Dict(1 => "a", 2 => "b")
        @test JSON.parse(JSON.json(Dict{Int,Int}()), Dict{Int,Int}) == Dict{Int,Int}()
        @test JSON.parse("{\"1\":1,\"2\":2}", Dict{Int64,Int64}) == Dict(1 => 1, 2 => 2)
        @test JSON.parse("{\"1.5\":1,\"2.5\":2}", Dict{Float64,Int}) == Dict(1.5 => 1, 2.5 => 2)
        @test JSON.parse(JSON.json(Dict(1.5=>1, 2.5=>2)), Dict{Float64,Int}) == Dict(1.5 => 1, 2.5 => 2)
        # https://github.com/quinnj/JSON3.jl/issues/138
        @test JSON.parse("""{"num": 42}""", P) == P(42, "bar")
    end
    x = JSON.parse("[1,2,3]", JSONText)
    @test x == JSONText("[1,2,3]")
    # frankenstruct
    json = """
        {
            "id": 1,
            "address": "123 Main St",
            "rate": null,
            "franken_type": "b",
            "notsure": {"key": "value"},
            "monster": {
                "monster_type": "vampire",
                "num_victims": 10
            },
            "percent": 0.1,
            "birthdate": "2023/10/01",
            "percentages": {
                "0.1": 1,
                "0.2": 2
            },
            "json_properties": {"key": "value"},
            "matrix": [[1.0, 2.0], [3.0, 4.0]],
            "extra_key": "extra_value"
        }
        """
    fr = JSON.parse(json, FrankenStruct)
    # FrankenStruct(1, "Jim", "123 Main St", missing, :b, JSON.Object{String, Any}("key" => "value"), Dracula(10), Percent(0.1), Date("2023-10-01"), Dict{Percent, Int64}(Percent(0.2) => 2, Percent(0.1) => 1), JSONText("{\"key\": \"value\"}"), [1.0 3.0; 2.0 4.0])
    @test fr.id == 1
    @test fr.name == "Jim"
    @test fr.address == "123 Main St"
    @test fr.rate === missing
    @test fr.type == :b
    @test fr.notsure == JSON.Object{String, Any}("key" => "value")
    @test fr.monster == Dracula(10)
    @test fr.percent == Percent(0.1)
    @test fr.birthdate == Date("2023-10-01")
    @test fr.percentages == Dict(Percent(0.2) => 2, Percent(0.1) => 1)
    @test fr.json_properties == JSONText("{\"key\": \"value\"}")
    @test fr.matrix == [1.0 3.0; 2.0 4.0]
    # Rational now writes the num/den pair reading already expected, so it round-trips
    # exactly. Going via a float is lossy: 1//3 came back as
    # 6004799503160661//18014398509481984.
    for r in (1//3, 3//4, -1//3, 0//1, 7//1)
        @test JSON.parse(JSON.json(r), Rational{Int}) === r
    end
    @test JSON.parse("{\"num\":3,\"den\":4}", Rational{Int}) === 3//4
    @test JSON.parse(JSON.json(RationalHolder(1//3)), RationalHolder) == RationalHolder(1//3)
    # Complex is likewise multi-component and unchanged
    @test JSON.parse(JSON.json(Complex(1.0, 2.0)), Complex{Float64}) === Complex(1.0, 2.0)
    # test custom JSONStyle overload
    JSON.lift(::CustomJSONStyle, ::Type{Rational}, x) = Rational(x.num[], x.den[])
    @test JSON.parse("{\"num\": 1,\"den\":3}", Rational; style=CustomJSONStyle()) == 1//3
    @test JSON.parse("{\"num\": 1,\"den\":3}", Rational; style=CustomJSONStyle(), unknown_fields=:error) == 1//3
    # https://github.com/JuliaIO/JSON.jl/issues/434
    @test JSON.parse(JSON.json(Date(2023, 1, 1); style=DateStringStyle()), Date; style=DateStringStyle()) == Date(2023, 1, 1)
    @test JSON.parse(JSON.json(Date(2023, 1, 1); style=DateObjectStyle()), Date; style=DateObjectStyle()) == Date(2023, 1, 1)
    @test JSON.parse(JSON.json(Date(2023, 1, 1); style=DateMaterializedObjectStyle()), Date; style=DateMaterializedObjectStyle()) == Date(2023, 1, 1)
    # https://github.com/JuliaIO/JSON.jl/issues/453 - dictlike dispatch on custom JSONStyle must reach user method
    let res = JSON.parse("""{"a": 1, "b": 2}""", DictlikeViaCustomStyle; style=CustomJSONStyle())
        @test res.vals == Dict("a" => 1, "b" => 2)
    end
    # https://github.com/JuliaIO/JSON.jl/issues/464 - with every style, no method ambiguity
    for style in (StructUtils.DefaultStyle(), CustomJSONStyle(), PlainStructStyle())
        @test JSON.parse("""{"a": 1}""", DictlikeForAnyStyle; style).vals == Dict("a" => 1)
        @test JSON.parse("""{"a": 1}""", DictlikeForJSONStyles; style).vals == Dict("a" => 1)
        @test JSON.parse("\"hi\"", NonStructWord; style) == NonStructWord("hi")
    end
    # https://github.com/JuliaIO/JSON.jl/issues/462 - structlike dispatch on custom JSONStyle must reach user method
    let json = JSON.json(Ref{Int}(1); style=RefValueStyle())
        @test json == "1"
        @test JSON.parse(json, Base.RefValue{Int}; style=RefValueStyle())[] == 1
    end
    @test isequal(JSON.parse("{\"num\": 1,\"den\":null}", @NamedTuple{num::Int, den::Union{Int, Missing}}; null=missing, style=StructUtils.DefaultStyle()), (num=1, den=missing))
    # extra tests for tuples since we have a custom implementation
    @test JSON.parse("[1,2,3]", Tuple{Int, Int, Int}) == (1, 2, 3)
    @test JSON.parse("[1,2,3, 4]", Tuple{Int, Int, Int}) == (1, 2, 3)
    @test_throws ArgumentError JSON.parse("[]", Tuple{Int, Int, Int})
    @test_throws ArgumentError JSON.parse("[1,2]", Tuple{Int, Int, Int})
    @test JSON.parse("{\"a\":1,\"b\":2,\"c\":3}", Tuple{Int, Int, Int}) == (1, 2, 3)
    @test JSON.parse("{\"a\":1,\"b\":2,\"c\":3,\"d\":4}", Tuple{Int, Int, Int}) == (1, 2, 3)
    @test_throws ArgumentError JSON.parse("{}", Tuple{Int, Int, Int})
    @test_throws ArgumentError JSON.parse("{\"a\":1,\"b\":2}", Tuple{Int, Int, Int})
    # the empty tuple, which `JSON.json(())` writes as `[]`
    @test JSON.parse("[]", Tuple{}) === ()
    @test JSON.parse(" { } ", Tuple{}) === ()
    @test JSON.parse("[1,2]", Tuple{}) === ()
    @test JSON.parse(JSON.json((1, (), "a")), Tuple{Int, Tuple{}, String}) == (1, (), "a")
    # members past the tuple's length are unknown fields, as for structs
    @test_throws ArgumentError JSON.parse("[1,2]", Tuple{Int}; unknown_fields=:error)
    @test_throws ArgumentError JSON.parse("{\"a\":1,\"b\":2}", Tuple{Int}; unknown_fields=:error)
    @test_throws ArgumentError JSON.parse("[1]", Tuple{}; unknown_fields=:error)
    @test_throws "ExpectedComma" JSON.parse("[1,2 3]", Tuple{Int})
    @test_throws "ExpectedColon" JSON.parse("{\"a\":1,\"b\" 2}", Tuple{Int})
    let err = try JSON.parse("[1,2]", Tuple{Int}; unknown_fields=:error, error_context=true) catch e; e end
        @test err isa JSON.ParseError && err.path == "/1" && err.cause isa ArgumentError
    end
end

@testset "isroot=false allows trailing" begin
    # default behavior: trailing content causes an error
    @test_throws ArgumentError JSON.parse("{\"hello\": \"world\"} asdaa")
    @test_throws ArgumentError JSON.parse("[1,2,3] extra")
    @test_throws ArgumentError JSON.parse("123 {}")

    # isroot=false: trailing content is ignored
    @test JSON.parse("{\"hello\": \"world\"} asdaa", isroot=false) == JSON.Object("hello" => "world")
    @test JSON.parse("[1,2,3] extra", isroot=false) == Any[1, 2, 3]
    @test JSON.parse("123 {}", isroot=false) == 123

    # isroot=false with typed parse
    @test JSON.parse("{\"a\": 1, \"b\": 2.0, \"c\": \"hi\"} trailing", D; isroot=false) == D(1, 2.0, "hi")
end

@testset "duplicate object keys" begin
    input = "{\"a\":1,\"a\":2}"
    @test JSON.parse(input) == JSON.Object("a" => 2)

    err = try
        JSON.parse(input; duplicate_keys=:error)
        nothing
    catch e
        e
    end
    @test err isa JSON.DuplicateKeyError
    @test err.key == "a"
    @test err.position == 8
    @test occursin("duplicate JSON object key", sprint(showerror, err))

    @test_throws JSON.DuplicateKeyError JSON.parse("{\"outer\":{\"x\":1,\"x\":2}}"; duplicate_keys=:error)
    @test_throws JSON.DuplicateKeyError JSON.parse("{\"a\":1,\"\\u0061\":2}"; duplicate_keys=:error)
    @test_throws JSON.DuplicateKeyError JSON.parse("{\"a\":1}\n{\"b\":1,\"b\":2}"; jsonlines=true, duplicate_keys=:error)
    @test_throws JSON.DuplicateKeyError JSON.parse(input, Dict{String, Int}; duplicate_keys=:error)
    @test JSON.isvalidjson(input)
    @test !JSON.isvalidjson(input; duplicate_keys=:error)
    @test_throws ArgumentError JSON.parse("{}"; duplicate_keys=:keep_first)
end

@testset "objects with the keys of the object before them" begin
    # an object with the same keys in the same order as the one before it in an array (or at the
    # same place in the element before) shares that object's key Strings
    x = JSON.parse("[{\"id\":1,\"name\":\"a\",\"u\":{\"k\":[{\"z\":1}]}},{\"id\":2,\"name\":\"b\",\"u\":{\"k\":[{\"z\":2}]}}]")
    k1, k2 = collect(keys(x[1])), collect(keys(x[2]))
    @test k1 == k2 == ["id", "name", "u"] && all(pointer.(k1) .== pointer.(k2))
    @test pointer(only(keys(x[1].u))) == pointer(only(keys(x[2].u)))
    @test pointer(only(keys(x[1].u.k[1]))) == pointer(only(keys(x[2].u.k[1])))
    # an object's value that is an object follows the value before it, as in a map of ids to records
    m = JSON.parse("{\"x1\":{\"id\":1,\"tags\":[{\"t\":1}]},\"x2\":{\"id\":2,\"tags\":[{\"t\":2}]},\"n\":3,\"x3\":{\"id\":3}}")
    @test pointer(first(keys(m.x1))) == pointer(first(keys(m.x2)))
    @test pointer(only(keys(m.x1.tags[1]))) == pointer(only(keys(m.x2.tags[1])))
    @test m == JSON.Object("x1" => JSON.Object("id" => 1, "tags" => [JSON.Object("t" => 1)]),
                           "x2" => JSON.Object("id" => 2, "tags" => [JSON.Object("t" => 2)]), "n" => 3, "x3" => JSON.Object("id" => 3))
    @test x == [JSON.Object("id" => 1, "name" => "a", "u" => JSON.Object("k" => [JSON.Object("z" => 1)])),
                JSON.Object("id" => 2, "name" => "b", "u" => JSON.Object("k" => [JSON.Object("z" => 2)]))]
    # Caller-supplied null replacements are not parsed records.
    repeated = JSON.Object{String,Any}("a" => 1, "a" => 2)
    uninitialized = Vector{Any}(undef, 1)
    for error_context in (false, true)
        result = JSON.parse("[null,{\"a\":3,\"a\":4}]"; null=repeated, error_context)
        @test result[1] === repeated
        @test collect(result[2]) == ["a" => 4]
        result = JSON.parse("[null,[1,2]]"; null=uninitialized, error_context)
        @test result[1] === uninitialized && result[2] == [1, 2]
    end
    # keys that stop following the template: reordered, missing, extra, repeated (last value wins),
    # escaped, and more than the 5 keys after which a set tracks them
    ks = ["a", "b", "c", "d", "e", "f", "g"]
    obj(pairs) = "{" * join(("\"$k\":$v" for (k, v) in pairs), ",") * "}"
    for second in (ks, reverse(ks), ks[1:3], vcat(ks, ["h", "i"]), vcat(ks[1:2], ["a"]), vcat(ks, ["c"]),
                   vcat(ks[1:6], ["a", "g", "b"]), ["\\u0061", "b"], ["a", "a"], String[], vcat(ks, ks))
        pairs2 = [k => i for (i, k) in enumerate(second)]
        for s in ("[" * obj(k => 0 for k in ks) * "," * obj(pairs2) * "]",
                  obj(k => 0 for k in ks) * "\n" * obj(pairs2))
            y = JSON.parse(s; jsonlines=!startswith(s, "["))
            expected = JSON.Object{String,Any}()
            for (k, v) in pairs2
                expected[k == "\\u0061" ? "a" : k] = v
            end
            @test y[2] == expected
            @test collect(keys(y[2])) == collect(keys(expected))
            @test y[1] == JSON.Object{String,Any}(k => 0 for k in ks)
        end
    end
end

@testset "Any and Object targets materialize like the untyped parse" begin
    s = "{\"i\":1,\"f\":1.5,\"s\":\"x\",\"t\":true,\"n\":null,\"a\":[1,{\"b\":2}],\"big\":123456789012345678901234567890,\"bf\":1e400}"
    x = JSON.parse(s, Any)
    @test x == JSON.parse(s)
    @test x isa JSON.Object{String,Any}
    @test map(k -> typeof(x[k]), ["i", "f", "s", "t", "n", "a", "big", "bf"]) ==
          [Int64, Float64, String, Bool, Nothing, Vector{Any}, BigInt, BigFloat]
    @test x["a"][2] isa JSON.Object{String,Any}
    # the style's object type and null value apply below an `Any` slot
    @test JSON.parse(s, Any; dicttype=Dict{String,Any}) == JSON.parse(s; dicttype=Dict{String,Any})
    @test JSON.parse(s, Dict{String,Any}; dicttype=Dict{String,Any})["a"][2] isa Dict{String,Any}
    @test JSON.parse("[null]", Vector{Any}; null=missing)[1] === missing
    # an Object target appends in order and keeps the duplicate-key policy
    @test JSON.parse(s, JSON.Object{String,Any}) == JSON.parse(s)
    @test JSON.parse("{\"a\":1,\"a\":2}", JSON.Object{String,Any}) == JSON.Object("a" => 2)
    @test_throws JSON.DuplicateKeyError JSON.parse("{\"a\":1,\"a\":2}", JSON.Object{String,Any}; duplicate_keys=:error)
    @test JSON.parse("{\"a\":1,\"a\":2}", Dict{String,Any}) == Dict("a" => 2)
    @test_throws JSON.DuplicateKeyError JSON.parse("{\"a\":1,\"a\":2}", Dict{String,Any}; duplicate_keys=:error)
    @test JSON.parse("[{\"a\":[{\"b\":null}]}]", Vector{JSON.Object{String,Any}}) == JSON.parse("[{\"a\":[{\"b\":null}]}]")
end

@testset "numbers parse without a heap allocation each" begin
    floats = "[" * join((string(i + 0.5) for i in 1:10_000), ",") * "]"
    ints = "[" * join((string(i) for i in 1:10_000), ",") * "]"
    JSON.parse(floats, Vector{Float64}); JSON.parse(ints, Vector{Int}); JSON.parse(floats)
    @test @allocations(JSON.parse(floats, Vector{Float64})) < 100
    @test @allocations(JSON.parse(ints, Vector{Int})) < 100
    # one box per Float64 element of the Vector{Any}
    @test @allocations(JSON.parse(floats)) < 10_100
end

@testset "Float32, Float16 and BigFloat targets are parsed at their own precision" begin
    # just above the midpoint after 1.0: through Float64 these read as the midpoint, then round down
    @test JSON.parse("1.00000005960464477550", Float32) === nextfloat(1.0f0)
    @test JSON.parse("[1.00048828125000000001]", Vector{Float16}) == [nextfloat(Float16(1))]
    @test JSON.parse("0.1", BigFloat) == big"0.1"
    s = "3.14159265358979323846264338327950288419716939937510582097494459"
    @test JSON.parse(s, BigFloat) == parse(BigFloat, s)
    @test JSON.parse("{\"x\":[0.1]}", @NamedTuple{x::Vector{BigFloat}}).x == [big"0.1"]
    @test isequal(JSON.parse("[1e40, -0.0, 1e-50]", Vector{Float32}), [Inf32, -0.0f0, 0.0f0])
    # just below or above the midpoint between two adjacent values; Parsers 2.8.8 to 2.8.10
    # rounded these to the wrong side
    @test JSON.parse("0.0553436279296874999", Float16) === Float16(0.05533)
    @test JSON.parse("0.17999267578125001", Float16) === Float16(0.18)
    @test JSON.parse("8321.3012695312501", Float32) === 8321.302f0
    @test JSON.parse("3040267862015.9999", Float32) === 3.0402677f12
    # exponents past typemax(Int64), which those versions wrapped around
    @test JSON.parse("1e9999999999999999999", Float64) === Inf
    @test JSON.parse("1e-9999999999999999999"; allownan=true) === 0.0
    for T in (Float16, Float32, BigFloat), s in ("1.5e", "1.5e+", "-1.e5")
        @test_throws ArgumentError JSON.parse(s, T)
    end
    # long in-range tokens, and BigFloat at the current precision
    for T in (Float16, Float32)
        @test JSON.parse("1" * "0"^300 * "e-300", T) === T(1)
    end
    setprecision(BigFloat, 64) do
        @test precision(JSON.parse("0.1", BigFloat)) == 64
        @test precision(JSON.parse("1e400")) == 64
    end
    # just above or below the midpoint after 1, written with a long integer part
    for (T, mid) in ((Float32, "1000000059604644775390625"), (Float16, "100048828125"))
        k = 200
        e = length(mid) - 1 + k + 1
        @test JSON.parse(mid * "0"^k * "1e-$e", T) === nextfloat(one(T))
        below = string(parse(BigInt, mid * "0"^(k + 1)) - 1)
        @test JSON.parse(below * "e-$e", T) === one(T)
        # rounding doesn't depend on the current BigFloat precision
        setprecision(BigFloat, 8) do
            @test JSON.parse(mid * "0"^k * "1e-$e", T) === nextfloat(one(T))
        end
    end
    # isvalidjson and parse agree on a long number past Float64's range
    long = "1" * "0"^1100 * ".5"
    @test JSON.isvalidjson(long) && JSON.parse(long) isa BigFloat
    # long tokens just inside the overflow midpoint round to ±floatmax, whatever the sign
    for (T, s) in ((Float16, "65519" * "9"^200 * "e-200"),
                   (Float32, "340282356779733661637539395458142568447" * "9"^200 * "e-200"))
        @test JSON.parse(s, T) === floatmax(T)
        @test JSON.parse("-" * s, T) === -floatmax(T)
    end
    # the same next to Float64's midpoint, with more than 1080 integer digits
    s = string(BigInt(floatmax(Float64)) + big(2)^970 - 1) * "0"^800 * ".9e-800"
    @test JSON.parse(s) === floatmax(Float64)
    @test JSON.parse("-" * s) === -floatmax(Float64)
end

struct AnyField
    a::Any
end
StructUtils.@tags struct Lifted
    a::Int64 &(json=(lift=x -> 10x,),)
    b::Float64 &(json=(lift=x -> 2x,),)
end
StructUtils.@tags struct Measurement
    elapsed::Float64 &(json=(lift=x -> Float64(x - 10_000_000_000_000_000_000),),)
    logweight::Float64 &(json=(lift=x -> Float64(log10(x)),),)
end
struct CountedFields <: AbstractDict{String,Any}
    d::Dict{String,Any}
end
CountedFields() = CountedFields(Dict{String,Any}())
Base.length(x::CountedFields) = length(x.d)
Base.iterate(x::CountedFields, args...) = iterate(x.d, args...)
Base.setindex!(x::CountedFields, v, k) = (x.d[k] = v)
Base.convert(::Type{Int}, x::CountedFields) = length(x)
struct PicosecondsToNanoseconds <: JSON.JSONStyle end
StructUtils.lift(::PicosecondsToNanoseconds, ::Type{Int64}, x::Integer) = (Int64(div(x, 1000)), nothing)
struct DoubleInts <: JSON.JSONStyle end
StructUtils.lift(::DoubleInts, ::Type{T}, x::Integer) where {T<:Integer} = (T(2x), nothing)
struct UnknownKeys <: JSON.JSONStyle
    keys::Vector{Any}
end
StructUtils.unknownfield(st::UnknownKeys, ::Type{T}, key, value) where {T} = (push!(st.keys, key); nothing)
struct OnlyA
    a::Int
end

@testset "typed parse options reach Any fields, lift tags and style hooks" begin
    # `Any` fields materialize with the parse's `null`, `dicttype` and style
    @test JSON.parse("{\"a\":{\"b\":null}}", AnyField; null=missing).a["b"] === missing
    @test JSON.parse("{\"a\":{\"b\":1}}", AnyField; dicttype=Dict{String,Any}).a isa Dict{String,Any}
    @test JSON.parse("{\"a\":[null]}", @NamedTuple{a::Any}; null=missing).a[1] === missing
    @test JSON.parse("{\"a\":{\"b\":1}}", AnyField).a isa JSON.Object{String,Any}
    # `lift` tags and a style's `lift` apply to Int64/Float64 too
    @test JSON.parse("{\"a\":1,\"b\":1.5}", Lifted) == Lifted(10, 3.0)
    @test JSON.parse("1", Int64; style=DoubleInts()) == 2
    @test JSON.parse("[1,2]", Vector{Int64}; style=DoubleInts()) == [2, 4]
    # Subtract the time origin and take logs before narrowing to Float64.
    @test JSON.parse("""{"elapsed":10000000000000000001,"logweight":1e400}""", Measurement) == Measurement(1.0, 400.0)
    @test JSON.parse("10000000000000000000", Int64; style=PicosecondsToNanoseconds()) == 10_000_000_000_000_000
    # a custom `dicttype` can convert to a scalar, from its actual contents
    @test JSON.parse("{\"a\":1}", Int; dicttype=CountedFields) == 1
    # a custom style's `unknownfield` gets `String` keys, not pointers into the input
    st = UnknownKeys(Any[])
    JSON.parse("{\"a\":1,\"zz\":2}", OnlyA; style=st)
    @test st.keys == ["zz"] && st.keys[1] isa String
end

@testset "error messages point at the offending byte" begin
    errmsg(s; kw...) = try JSON.parse(s; kw...); "" catch e; e.msg end
    # the caret sits under the byte, also after tabs and newlines in the snippet
    for (s, col) in (("[,]", 2), ("[1,2,x]", 6), ("[1,\n2,\n x]", 9), ("[1,\t\tx]", 6))
        lines = split(errmsg(s), '\n')
        @test findfirst('^', lines[3]) == col
    end
    # misspelled literals get the positioned message, not the NaN/Inf hint
    for s in ("[nul]", "{\"a\": nil}", "[1, none]", "[inf]")
        @test occursin("byte position", errmsg(s)) && !occursin("NaN", errmsg(s))
    end
    @test occursin("byte position 2", errmsg("[NaN]")) && occursin("allownan", errmsg("[NaN]"))
    # a raw control character in a string reports where it is
    @test occursin("byte position 13 (line 2)", errmsg("{\"a\": \"line1\nline2\"}"))
    @test occursin("byte position 7 (line 1)", errmsg("[\"a\\nb\x01\"]"))
    # isvalidjson returns false for invalid JSON, and rethrows other errors
    @test !JSON.isvalidjson("[1,]")
    @test !JSON.isvalidjson("{\"a\":1,\"a\":2}"; duplicate_keys=:error)
    @test_throws MethodError JSON.isvalidjson("[1]"; error_context=true)
    @test_throws MethodError JSON.isvalidjson("[1]"; dicttype=Dict{String,Any})
end

JSON.@nonstruct struct LiftedWhole
    d::Any
end
JSON.lift(::Type{LiftedWhole}, x) = LiftedWhole(x)

@testset "lift targets get the parse's null and dicttype" begin
    x = JSON.parse("{\"c\":{\"a\":null,\"b\":[null]}}", @NamedTuple{c::LiftedWhole}; null=missing)
    @test x.c.d["a"] === missing && x.c.d["b"][1] === missing
    y = JSON.parse("{\"c\":{\"a\":{\"b\":1}}}", @NamedTuple{c::LiftedWhole}; dicttype=Dict{String,Any})
    @test y.c.d isa Dict{String,Any} && y.c.d["a"] isa Dict{String,Any}
    # default options: as before
    @test JSON.parse("{\"c\":{\"a\":null}}", @NamedTuple{c::LiftedWhole}).c.d isa JSON.Object{String,Any}
end

@testset "a custom style's Any values get the parse's null" begin
    for style in (PlainStructStyle(), CustomJSONStyle())
        @test JSON.parse("{\"a\":null}", Dict{String,Any}; null=missing, style)["a"] === missing
        @test JSON.parse("{\"a\":[null]}", Dict{String,Any}; null=missing, style)["a"][1] === missing
        @test JSON.parse("[{\"b\":null}]", Vector{Any}; null=missing, style)[1]["b"] === missing
        # the default `null` is unchanged
        @test JSON.parse("{\"a\":[null]}", Dict{String,Any}; style)["a"][1] === nothing
    end
end

StructUtils.@tags struct AnyLiftTag
    a::Any &(json=(lift=x -> length(x),),)
end
struct WrapAnyStyle <: StructUtils.StructStyle end
StructUtils.lift(::WrapAnyStyle, ::Type{Any}, x::AbstractVector) = ("wrapped " * string(length(x)), nothing)
struct AnyOnly
    a::Any
end
# an AbstractString with no 1-argument `codeunit` method and no `pointer`
struct MinimalString <: AbstractString
    s::String
end
Base.ncodeunits(s::MinimalString) = ncodeunits(s.s)
Base.codeunit(s::MinimalString, i::Integer) = codeunit(s.s, i)
Base.isvalid(s::MinimalString, i::Int) = isvalid(s.s, i)
Base.iterate(s::MinimalString, i::Int=1) = iterate(s.s, i)

@testset "Any fields keep lift hooks with parse options" begin
    s = "{\"a\":[1,2,3]}"
    for kw in ((;), (; null=missing), (; dicttype=Dict{String,Any}), (; error_context=true))
        @test JSON.parse(s, AnyLiftTag; kw...).a == 3
    end
    @test JSON.parse(s, AnyOnly; style=WrapAnyStyle()).a == "wrapped 3"
    # a custom style's large Any-field object is built in one pass
    big = "{\"a\":{" * join(("\"k$i\":$i" for i in 1:8000), ",") * "}}"
    @test length(JSON.parse(big, AnyOnly; style=WrapAnyStyle()).a) == 8000
end

@testset "unusual inputs report invalid JSON" begin
    bad = reinterpret(UInt8, UInt16[0x315b, 0x5d2c]) # "[1,]"
    @test !JSON.isvalidjson(bad)
    @test_throws ArgumentError JSON.parse(bad)
    @test JSON.parse(MinimalString("[1,2]")) == [1, 2]
end

@testset "fraction and exponent tokens into integer targets are exact" begin
    # these went through Float64
    @test JSON.parse("9007199254740993.0", Int64) === 9007199254740993
    @test JSON.parse("1e23", Int128) === Int128(10)^23
    @test JSON.parse("[1.0e2, -2.50e1]", Vector{Int}) == [100, -25]
    @test_throws InexactError JSON.parse("39226599126093804.09", Int64)
    @test_throws InexactError JSON.parse("1.5", Int)
    @test JSON.parse("1e30", BigInt) == big(10)^30
    @test JSON.parse("-12.50e1", BigInt) == -125
    @test JSON.parse("123456789012345678901234567890.0e5", BigInt) == big"12345678901234567890123456789000000"
    @test JSON.parse("0e-99999", BigInt) == 0
    @test_throws InexactError JSON.parse("1.25e1", BigInt)
    # negative exponents
    @test JSON.parse("90e-1", BigInt) == 9
    @test JSON.parse("-1200.00e-2", BigInt) == -12
    @test_throws InexactError JSON.parse("1e-5", BigInt)
    @test_throws InexactError JSON.parse("[25e-1]", Vector{BigInt})
    @test_throws InexactError JSON.parse("1.5e-99999999999999999999", BigInt)
    # an exponent adds at most 2,000 digits: `1e1000000000` used to allocate ~400 MiB
    @test ndigits(JSON.parse("1e2000", BigInt)) == 2001
    @test_throws InexactError JSON.parse("1e2001", BigInt)
    @test_throws InexactError JSON.parse("[1e1000000000]", Vector{BigInt})
    @test @allocated(try JSON.parse("1e1000000000", BigInt) catch end) < 1_000_000
end

@testset "fixed-width typed parses avoid PCRE, BigInt, and BigFloat" begin
    # Fixed-width float targets return Inf/-Inf on overflow and round oversized integers directly.
    @test JSON.parse("1e400", Float64) === Inf
    @test JSON.parse("-1e400", Float64) === -Inf
    @test JSON.parse("1e400", Float32) === Inf32
    @test JSON.parse("999999999999999999999999999", Float64) === 1.0e27
    @test JSON.parse("0e+01234567890123456789", Float64) === 0.0
    @test JSON.parse("-0e+01234567890123456789", Float64) === -0.0

    # Overflowing integer tokens into <=64-bit signed / <=32-bit unsigned targets throw directly.
    for T in (Bool, Int8, UInt8, Int16, UInt16, Int32, UInt32, Int64)
        @test_throws InexactError JSON.parse("9223372036854775808", T)
        @test_throws InexactError JSON.parse("-9223372036854775809", T)
    end

    # Type mismatches on default-style fixed scalars still validate syntax and raise MethodError.
    @test_throws MethodError JSON.parse("123", String)
    err = try JSON.parse("1.25", String) catch e; e end
    @test err isa MethodError && err.args[end] === 1.25
    @test_throws MethodError JSON.parse("{}", Int64)
    @test_throws MethodError JSON.parse("[]", Float64)
    @test_throws MethodError JSON.parse("{}", String)
    @test_throws ArgumentError JSON.parse("{\"bad\":", Int64)
    @test JSON.parse("123", Nothing) === nothing
    @test JSON.parse("123", Missing) === missing

    # Skipping overflowing or `allownan` numbers validates without converting.
    @test JSON.parse("{\"skip\":1e400,\"a\":1}", @NamedTuple{a::Int}) == (a = 1,)
    @test JSON.parse("{\"skip\":NaN,\"a\":2}", @NamedTuple{a::Int}; allownan=true) == (a = 2,)
    @test_throws ArgumentError JSON.parse("{\"skip\":1.,\"a\":1}", @NamedTuple{a::Int})

    # Verify lowered/typed IR does not pull in PCRE2, BigInt, or BigFloat.
    ci_inv = only(Base.code_typed(JSON._invalid, (JSON.Error, Vector{UInt8}, Int, String)))[1]
    @test !any(s -> occursin("PCRE", string(s)) || occursin("Regex", string(s)), ci_inv.code)

    LV = JSON.LazyValue{Vector{UInt8}}
    has_big(ci) = any(s -> occursin("BigInt", string(s)) || occursin("BigFloat", string(s)), ci.code)
    @test !has_big(only(Base.code_typed(JSON.skipnumber, (LV,)))[1])
    # Reflect through calls with a literal type, as real callers specialize: since Julia 1.14,
    # a `Type{Int64}` argument type leaves `T === Int64` unfolded (JuliaLang/julia#63965).
    @test !has_big(only(Base.code_typed(x -> JSON.parsenumber(x, Int64), (LV,)))[1])
    if !isdefined(JSON.Parsers, :xparse2)
        @test !has_big(only(Base.code_typed(x -> JSON.parsenumber(x, Float64), (LV,)))[1])
    end
end
