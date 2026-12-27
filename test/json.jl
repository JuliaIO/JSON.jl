using JSON, Test, Logging

struct ParentRow
    id::Int
end
const PARENT_ROWS = [ParentRow(1)]
function StructUtils.applyeach(::JSON.JSONStyle, f, ::ParentRow)
    f("parent", PARENT_ROWS)
end

mutable struct CircularRef
    id::Int
    self::Union{Nothing, CircularRef}
end

struct CustomNumber <: Real
    x::Float64
end

struct ExponentNumber <: Real
    text::String
end
JSON.tostring(x::ExponentNumber) = x.text

# a string type with UTF-16 code units, like LegacyStrings.UTF16String
struct UTF16Str <: AbstractString
    units::Vector{UInt16}
end
UTF16Str(s::String) = UTF16Str(transcode(UInt16, s))
Base.ncodeunits(s::UTF16Str) = length(s.units)
Base.codeunit(::UTF16Str) = UInt16
Base.codeunit(s::UTF16Str, i::Integer) = s.units[i]
Base.isvalid(s::UTF16Str, i::Int) = checkbounds(Bool, s.units, i) && !(0xdc00 <= s.units[i] <= 0xdfff)
function Base.iterate(s::UTF16Str, i::Int=1)
    i > length(s.units) && return nothing
    c = s.units[i]
    0xd800 <= c <= 0xdbff && return Char(0x10000 + ((UInt32(c) - 0xd800) << 10) + (s.units[i + 1] - 0xdc00)), i + 2
    return Char(c), i + 1
end

# the omit macros work where the name `JSON` is not bound, and take a docstring
module OmitMacroScope
using JSON: @omit_null, @omit_empty
"A documented struct."
@omit_null struct Documented
    a::Union{Nothing, Int}
end
@omit_empty struct Empties
    a::Vector{Int}
end
end

@omit_null struct OmitNull
    id::Int
    name::Union{Nothing, String}
end

@omit_empty struct OmitEmpty
    id::Int
    value::Union{Nothing, String}
    values::Vector{Int}
end

@omit_null struct SentinelOverrides
    id::Int
    forced::Union{Nothing, JSON.Null}
    passthrough::Union{Nothing, String}
    dropped::Union{Nothing, JSON.Omit}
end

struct Issue447OrderedDict{K,V} <: AbstractDict{K,V}
    entries::Vector{Pair{K,V}}
end

Base.length(d::Issue447OrderedDict) = length(d.entries)
Base.iterate(d::Issue447OrderedDict, state=1) = state > length(d.entries) ? nothing : (d.entries[state], state + 1)
function Base.getindex(d::Issue447OrderedDict, key)
    for (k, v) in d
        isequal(k, key) && return v
    end
    throw(KeyError(key))
end

# Mutable records use the cached string in the general writer.
mutable struct OneFieldWrite
    alpha::Int
end
mutable struct FourFieldWrite
    alpha::Int
    beta::Int
    gamma::Int
    delta::Int
end
struct UppercaseKeys <: JSON.JSONStyle end
StructUtils.lowerkey(::UppercaseKeys, name::Symbol) = uppercase(String(name))

# StructUtils' `lowerfieldname` (2.13) hands the writer each field name's string, made once
@testset "struct field names are written without allocating" begin
    @test JSON.json(FourFieldWrite(1, 2, 3, 4)) == "{\"alpha\":1,\"beta\":2,\"gamma\":3,\"delta\":4}"
    @test JSON.json(OneFieldWrite(1); style=UppercaseKeys()) == "{\"ALPHA\":1}"
    if isdefined(JSON.StructUtils, :lowerfieldname)
        one, four = OneFieldWrite(1), FourFieldWrite(1, 2, 3, 4)
        JSON.json(one); JSON.json(four)
        # Adding three fields must not allocate three more key strings.
        @test @allocations(JSON.json(four)) <= @allocations(JSON.json(one))
    end
end

@noarg mutable struct FieldOptions
    absent::String
    empty::String = ""
    renamed::String = "ok" & (json=(name=:new_name,),)
    hidden::Int = 2 & (json=(ignore=true,),)
    count::Int = 2 & (json=(lower=x -> x + 1,),)
end

@testset "struct field names and object keys" begin
    for name in ("", "ordinary", "café", "雪", "line\n\"\\\x01\x7f", "<a&b>\u2028\u2029",
                 "a\"β"^150)
        key = Symbol(name)
        record = NamedTuple{(key,)}((42,))
        expected = "{" * JSON.json(name) * ":42}"
        @test JSON.json(record) == expected
        @test JSON.json([record, record]) == "[$expected,$expected]"
        @test JSON.json(record; escape_html=true) ==
            "{" * JSON.json(name; escape_html=true) * ":42}"
        buf = UInt8[0xaa]
        pos = JSON.json_into!(buf, 2, record)
        @test buf[1] == 0xaa
        @test String(buf[2:pos-1]) == expected
        @test JSON.json(Dict(key => 42)) == expected
        @test JSON.json(record; pretty=true) == "{\n  " * JSON.json(name) * ": 42\n}"
        io = IOBuffer()
        JSON.json(io, record; bufsize=1)
        @test String(take!(io)) == expected
        if isdefined(StructUtils, :lowerfieldname)
            style = JSON.JSONWriteStyle{typeof(record)}()
            field = StructUtils.lowerfieldname(style, key, name)
            @test field == name
            @test field.encoded == JSON.json(name) * ":"
            @test StructUtils.lowerfieldname(style, :other, "other") == "other"
            @test StructUtils.lowerfieldname(JSON.JSONWriteStyle(), key, name) === name
            @test JSON.json(field) == JSON.json(name)
        end
    end

    row = FieldOptions()
    @test JSON.json(row) == "{\"absent\":null,\"empty\":\"\",\"new_name\":\"ok\",\"count\":3}"
    @test JSON.json(row; omit_null=true, omit_empty=true) == "{\"new_name\":\"ok\",\"count\":3}"
    @test JSON.json(row; style=UppercaseKeys(), omit_null=true, omit_empty=true) ==
        "{\"NEW_NAME\":\"ok\",\"COUNT\":3}"
end

@enum JsonFruit Apple Orange

struct ClosedStyle <: JSON.JSONStyle end
struct FloatRationalStyle <: JSON.JSONStyle end
JSON.lower(::FloatRationalStyle, x::Rational) = float(x)
JSON.applyany(::ClosedStyle, f, k, v) = throw(ArgumentError("closed"))

# An IO that records the size of each write the JSON writer hands it.
struct WriteSizes <: IO
    bytes::Vector{UInt8}
    sizes::Vector{Int}
end
Base.write(io::WriteSizes, b::UInt8) = (push!(io.bytes, b); push!(io.sizes, 1); 1)
function Base.unsafe_write(io::WriteSizes, p::Ptr{UInt8}, n::UInt)
    append!(io.bytes, unsafe_wrap(Array, p, n))
    push!(io.sizes, Int(n))
    return Int(n)
end

@testset "JSON.json" begin

@testset "Basics" begin
    @test JSON.json(nothing) == "null"
    @test JSON.json(true) == "true"
    @test JSON.json(false) == "false"
    # test the JSON output of a bunch of numbers
    @test JSON.json(0) == "0"
    @test JSON.json(1) == "1"
    @test JSON.json(1.0) == "1.0"
    @test JSON.json(1.0f0) == "1.0"
    @test JSON.json(1.0f1) == "10.0"
    @test JSON.json(1.0f-1) == "0.1"
    @test JSON.json(1.0f-2) == "0.01"
    @test JSON.json(1.0f-3) == "0.001"
    @test JSON.json(1.0f-4) == "0.0001"
    @test JSON.json(1.0f-5) == "1.0e-5"
    @test JSON.json(-1) == "-1"
    @test JSON.json(-1.0) == "-1.0"
    @test JSON.json(typemin(Int64)) == "-9223372036854775808"
    @test JSON.json(typemax(Int64)) == "9223372036854775807"
    @test JSON.json(BigInt(1)) == "1"
    @test JSON.json(BigInt(1) << 100) == "1267650600228229401496703205376"
    @test JSON.json(BigInt(-1)) == "-1"
    @test JSON.json(BigInt(-1) << 100) == "-1267650600228229401496703205376"
    # a long BigInt is converted by GMP, not one quadratic-cost digit at a time
    long = parse(BigInt, "-1" * "7"^99_999)
    @test JSON.json(long) == string(long)
    @test @allocated(JSON.json(long)) < 10_000_000
    # a BigFloat keeps all its digits; `parse` returns one for numbers beyond Float64's range
    @test JSON.json(big"1.5") == "1.5"
    @test JSON.json(big(pi)) == string(big(pi))
    for x in (big"1e-7" / 3, big"123456.5", -big"1.5e400", BigFloat(2; precision=1000) / 3)
        @test parse(BigFloat, JSON.json(x); precision=precision(x)) == x
    end
    beyond = JSON.parse("[1.5e400,-2e999]")
    @test JSON.parse(JSON.json(beyond)) == beyond
    @test_throws ArgumentError JSON.json(BigFloat(Inf))
    @test JSON.json(BigFloat[NaN, Inf, -Inf]; allownan=true) == "[NaN,Infinity,-Infinity]"
    @test JSON.json(typemin(UInt64)) == "0"
    @test JSON.json(typemax(UInt64)) == "18446744073709551615"
    @test_throws ArgumentError JSON.json(NaN)
    @test_throws ArgumentError JSON.json(Inf)
    @test_throws ArgumentError JSON.json(-Inf)
    @test JSON.json(NaN; allownan=true) == "NaN"
    @test JSON.json(Inf; allownan=true) == "Infinity"
    @test JSON.json(-Inf; allownan=true) == "-Infinity"
    # custom nan or inf strings
    @test JSON.json(NaN; allownan=true, nan="nan") == "nan"
    @test JSON.json(Inf; allownan=true, inf="inf") == "inf"
    @test JSON.json(-Inf; allownan=true, ninf="-inf") == "-inf"
    # test the JSON output of a bunch of strings
    @test JSON.json("") == "\"\""
    @test JSON.json("a") == "\"a\""
    @test JSON.json("a\"b") == "\"a\\\"b\""
    @test JSON.json("a\\b") == "\"a\\\\b\""
    @test JSON.json("a\b") == "\"a\\b\""
    @test JSON.json("a\f") == "\"a\\f\""
    # test the JSON output of a bunch of strings with unicode characters
    @test JSON.json("\u2200") == "\"∀\""
    @test JSON.json("\u2200\u2201") == "\"∀∁\""
    @test JSON.json("\u2200\u2201\u2202") == "\"∀∁∂\""
    @test JSON.json("\u2200\u2201\u2202\u2203") == "\"∀∁∂∃\""
    # test the JSON output of a bunch of arrays
    @test JSON.json(Int[]) == "[]"
    @test JSON.json(Int[1]) == "[1]"
    @test JSON.json(Int[1, 2]) == "[1,2]"
    @test JSON.json((1, 2)) == "[1,2]"
    @test JSON.json(Set([2])) == "[2]"
    @test JSON.json([1, nothing, "hey", 3.14, true, false]) == "[1,null,\"hey\",3.14,true,false]"
    # test the JSON output of a bunch of dicts/namedtuples
    @test JSON.json(Dict{Int, Int}()) == "{}"
    @test JSON.json(Dict{Int, Int}(1 => 2)) == "{\"1\":2}"
    @test JSON.json((a = 1, b = 2)) == "{\"a\":1,\"b\":2}"
    @test JSON.json((a = nothing, b=2, c="hey", d=3.14, e=true, f=false)) == "{\"a\":null,\"b\":2,\"c\":\"hey\",\"d\":3.14,\"e\":true,\"f\":false}"
    # test Vector{Pair} serializes as object, not array
    @test JSON.json(Pair{String, Int}[]) == "{}"
    @test JSON.json([:a => 1, :b => 2]) == "{\"a\":1,\"b\":2}"
    @test JSON.json(["x" => "value", "y" => 42]) == "{\"x\":\"value\",\"y\":42}"
    @test JSON.json([1 => "one", 2 => "two"]) == "{\"1\":\"one\",\"2\":\"two\"}"
    # test Vector{Pair} in nested structures
    @test JSON.json(Dict("data" => [:x => 1, :y => 2])) == "{\"data\":{\"x\":1,\"y\":2}}"
    # empty Vector{Union{}} is an array, not an object (Union{} <: Pair), see #499
    @test JSON.json(Union{}[]) == "[]"
    @test JSON.json([Union{}[]]) == "[[]]"
    @test JSON.json(Dict("a" => Union{}[])) == "{\"a\":[]}"
    @test JSON.json(Union{}[]; pretty=true) == "[]"
    # non-Vector AbstractVector{Union{}} too (JSON3.Array{Union{}} is one of these)
    @test JSON.json(view(Union{}[], 1:0)) == "[]"
    # StructUtils.Selectors.List (what selector syntax returns) is always written as an array
    @test JSON.json(StructUtils.Selectors.List(Int[1, 2])) == "[1,2]"
    @test JSON.json(StructUtils.Selectors.List(Any[1, "a", nothing])) == "[1,\"a\",null]"
    @test JSON.json(StructUtils.Selectors.List(Any[])) == "[]"
    @test JSON.json(StructUtils.Selectors.List(Union{}[])) == "[]"
    @test JSON.json(StructUtils.Selectors.List(Union{Int, Missing}[1, missing])) == "[1,null]"
    @test JSON.json(StructUtils.Selectors.List([:a => 1])) == "[{\"a\":1}]"
    @test JSON.json(StructUtils.Selectors.List(Pair{Symbol, Any}[:a => 1])) == "[{\"a\":1}]"
    @test JSON.json([StructUtils.Selectors.List(Int[1])]) == "[[1]]"
    @test JSON.json(JSON.lazy("""{"a":[{"b":1},{"b":"x"}]}""")[~, :b]) == "[1,\"x\"]"
    # test the JSON output of nested array/objects
    @test JSON.json([1, [2, 3], [4, [5, 6]]]) == "[1,[2,3],[4,[5,6]]]"
    @test JSON.json(Dict{Int, Any}(1 => Dict{Int, Any}(2 => Dict{Int, Any}(3 => 4)))) == "{\"1\":{\"2\":{\"3\":4}}}"
    # now a mix of arrays and objects
    @test JSON.json([1, Dict{Int, Any}(2 => Dict{Int, Any}(3 => 4))]) == "[1,{\"2\":{\"3\":4}}]"
    @test JSON.json(Dict{Int, Any}(1 => [2, Dict{Int, Any}(3 => 4)])) == "{\"1\":[2,{\"3\":4}]}"
    # test undefined elements of an array
    arr = Vector{String}(undef, 3)
    arr[1] = "a"
    arr[3] = "b"
    @test JSON.json(arr) == "[\"a\",null,\"b\"]"
    # test custom struct writing
    # defined in the test/struct.jl file
    a = A(1, 2, 3, 4)
    @test JSON.json(a) == "{\"a\":1,\"b\":2,\"c\":3,\"d\":4}"
    x = LotsOfFields("1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20", "21", "22", "23", "24", "25", "26", "27", "28", "29", "30", "31", "32", "33", "34", "35")
    @test JSON.json(x) == "{\"x1\":\"1\",\"x2\":\"2\",\"x3\":\"3\",\"x4\":\"4\",\"x5\":\"5\",\"x6\":\"6\",\"x7\":\"7\",\"x8\":\"8\",\"x9\":\"9\",\"x10\":\"10\",\"x11\":\"11\",\"x12\":\"12\",\"x13\":\"13\",\"x14\":\"14\",\"x15\":\"15\",\"x16\":\"16\",\"x17\":\"17\",\"x18\":\"18\",\"x19\":\"19\",\"x20\":\"20\",\"x21\":\"21\",\"x22\":\"22\",\"x23\":\"23\",\"x24\":\"24\",\"x25\":\"25\",\"x26\":\"26\",\"x27\":\"27\",\"x28\":\"28\",\"x29\":\"29\",\"x30\":\"30\",\"x31\":\"31\",\"x32\":\"32\",\"x33\":\"33\",\"x34\":\"34\",\"x35\":\"35\"}"
    # test custom struct writing with custom field names
    x = L(1, "george", 33.3)
    @test JSON.json(x) == "{\"id\":1,\"firstName\":\"george\",\"rate\":33.3}"
    # test custom struct writing with undef fields
    x = UndefGuy()
    x.id = 10
    @test JSON.json(x) == "{\"id\":10,\"name\":null}"
    # test structs with circular references
    x = CircularRef(11, nothing)
    x.self = x
    @test JSON.json(x) == "{\"id\":11,\"self\":null}"
    # test lowering
    x = K(123, missing)
    @test JSON.json(x) == "{\"id\":123,\"value\":null}"
    x = UUID(typemax(UInt128))
    @test JSON.json(x) == "\"ffffffff-ffff-ffff-ffff-ffffffffffff\""
    @test JSON.json(:a) == "\"a\""
    @test JSON.json(apple) == "\"apple\""
    @test JSON.json('a') == "\"a\""
    @test JSON.json('∀') == "\"∀\""
    @test JSON.json(v"1.2.3") == "\"1.2.3\""
    @test JSON.json(r"1.2.3") == "\"1.2.3\""
    @test JSON.json(Date(2023, 2, 23)) == "\"2023-02-23\""
    @test JSON.json(DateTime(2023, 2, 23, 12, 34, 56)) == "\"2023-02-23T12:34:56\""
    @test JSON.json(Time(12, 34, 56)) == "\"12:34:56\""
    # test field-specific lowering
    x = ThreeDates(Date(2023, 2, 23), DateTime(2023, 2, 23, 12, 34, 56), Time(12, 34, 56))
    @test JSON.json(x) == "{\"date\":\"2023_02_23\",\"datetime\":\"2023/02/23 12:34:56\",\"time\":\"12/34/56\"}"
    # test matrix writing
    @test JSON.json([1 2; 3 4]) == "[[1,3],[2,4]]"
    @test JSON.json((a=[1 2; 3 4],)) == "{\"a\":[[1,3],[2,4]]}"
    # singleton writing
    @test JSON.json(C()) == "\"C()\""
    # module writing
    @test JSON.json(JSON) == "\"JSON\""
    # function writing
    @test JSON.json(JSON.json) == "\"json\""
    # SimpleVector writing
    @test JSON.json(Core.svec(1, 2, 3)) == "[1,2,3]"
    # DataType writing
    @test JSON.json(Float64) == "\"Float64\""
    @test JSON.json(Union{Missing, Float64}) == "\"Union{Missing, Float64}\""
    # LogLevel writing
    @test JSON.json(Logging.Info) == "\"Info\""
    @test JSON.json(Logging.LogLevel(1)) == "\"LogLevel(1)\""
    # multidimensional arrays
    # "[[1.0],[2.0]]" => (1, 2)
    m = Matrix{Float64}(undef, 1, 2)
    m[1] = 1
    m[2] = 2
    @test JSON.json(m) == "[[1.0],[2.0]]"
    # "[[1.0,2.0]]" => (2, 1)
    m = Matrix{Float64}(undef, 2, 1)
    m[1] = 1
    m[2] = 2
    @test JSON.json(m) == "[[1.0,2.0]]"
    # "[[[1.0]],[[2.0]]]" => (1, 1, 2)
    m = Array{Float64}(undef, 1, 1, 2)
    m[1] = 1
    m[2] = 2
    @test JSON.json(m) == "[[[1.0]],[[2.0]]]"
    # "[[[1.0],[2.0]]]" => (1, 2, 1)
    m = Array{Float64}(undef, 1, 2, 1)
    m[1] = 1
    m[2] = 2
    @test JSON.json(m) == "[[[1.0],[2.0]]]"
    # "[[[1.0,2.0]]]" => (2, 1, 1)
    m = Array{Float64}(undef, 2, 1, 1)
    m[1] = 1
    m[2] = 2
    @test JSON.json(m) == "[[[1.0,2.0]]]"

    m = Array{Float64}(undef, 1, 2, 3)
    m[1] = 1
    m[2] = 2
    m[3] = 3
    m[4] = 4
    m[5] = 5
    m[6] = 6
    @test JSON.json(m) == "[[[1.0],[2.0]],[[3.0],[4.0]],[[5.0],[6.0]]]"
    # 0-dimensional array
    m = Array{Float64,0}(undef)
    m[1] = 1.0
    @test JSON.json(m) == "1.0"
    # JSON.json forms
    io = IOBuffer()
    JSON.json(io, missing)
    @test String(take!(io)) == "null"
    @test JSON.json(Vector{UInt8}, missing) == b"null"
    fname, io = mktemp()
    close(io)
    JSON.json(fname, missing)
    @test read(fname, String) == "null"
    rm(fname)
    @testset "pretty output" begin
        @test JSON.json([1, 2, 3], pretty=4) == "[\n    1,\n    2,\n    3\n]"
        @test JSON.json([1, 2, 3], pretty=true) == "[\n  1,\n  2,\n  3\n]"
        @test JSON.json([1, 2, 3], pretty=0) == "[1,2,3]"
        # empty object/array
        @test JSON.json([], pretty=true) == "[]"
        @test JSON.json(Dict(), pretty=true) == "{}"
        # several levels of nesting
        @test JSON.json([1, [2, 3], [4, [5, 6]]], pretty=true) == "[\n  1,\n  [\n    2,\n    3\n  ],\n  [\n    4,\n    [\n      5,\n      6\n    ]\n  ]\n]"
        # several levels of nesting with a mix of nulls, numbers, strings, booleans, empty objects, arrays, etc.
        @test JSON.json([1, [2, 3], [4, [5, 6]], nothing, "hey", 3.14, true, false, Dict(), []], pretty=true) == "[\n  1,\n  [\n    2,\n    3\n  ],\n  [\n    4,\n    [\n      5,\n      6\n    ]\n  ],\n  null,\n  \"hey\",\n  3.14,\n  true,\n  false,\n  {},\n  []\n]"
        # JSON.jl pre-1.0 compat
        io = IOBuffer()
        JSON.print(io, [1, 2, 3], 2)
        @test String(take!(io)) == "[\n  1,\n  2,\n  3\n]"
        @test JSON.json([1, 2, 3], 2) == "[\n  1,\n  2,\n  3\n]"
        # inline_limit tests
        @test JSON.json([1, 2]; pretty=2, inline_limit=3) == "[1,2]"
        @test JSON.json([1, 2, 3]; pretty=2, inline_limit=3) == "[\n  1,\n  2,\n  3\n]"
    end
    # non-Integer/AbstractFloat but <: Real output
    @test_throws MethodError JSON.json(CustomNumber(3.14))
    JSON.tostring(x::CustomNumber) = string(x.x)
    @test JSON.json(CustomNumber(3.14)) == "3.14"
    # an exponent's sign is valid JSON number text, not a reason to quote it
    @test JSON.json(ExponentNumber("1.5e+300")) == "1.5e+300"
    @test JSON.json(ExponentNumber("+1.5")) == "\"+1.5\""
    # https://github.com/JuliaIO/JSON.jl/issues/440
    @test JSON.json(1 + 2im) == "{\"re\":1,\"im\":2}"
    @test JSON.parse(JSON.json(1.0 + 2.0im), ComplexF64) == 1.0 + 2.0im
    # jsonlines output
    @test JSON.json([1, 2, 3]; jsonlines=true) == "1\n2\n3\n"
    # jsonlines output with pretty not allowed
    @test_throws ArgumentError JSON.json([1, 2, 3]; jsonlines=true, pretty=true)
    # jsonlines each line is an object
    @test JSON.json([(a=1, b=2), (a=3, b=4)]; jsonlines=true) == "{\"a\":1,\"b\":2}\n{\"a\":3,\"b\":4}\n"
    # jsonlines with empty array
    @test JSON.json([]; jsonlines=true) == "\n"
    # each line's nested arrays and objects are ordinary JSON: commas between members, brackets
    lines = Any[[1, [2, 3]], Dict("a" => Any[1, Dict("b" => [])]), (x=[(y=1,), (y=2,)], z=nothing), Any[], "s"]
    expected = "[1,[2,3]]\n{\"a\":[1,{\"b\":[]}]}\n{\"x\":[{\"y\":1},{\"y\":2}],\"z\":null}\n[]\n\"s\"\n"
    @test JSON.json(lines; jsonlines=true) == expected
    @test String(JSON.json(Vector{UInt8}, lines; jsonlines=true)) == expected
    @test sprint(io -> JSON.json(io, lines; jsonlines=true, bufsize=4)) == expected
    @test JSON.json(lines; jsonlines=true, omit_null=true) == replace(expected, ",\"z\":null" => "")
    # jsonlines not allowed on objects
    @test_throws ArgumentError JSON.json((a=1, b=2); jsonlines=true)
    # circular reference tracking
    a = Any[1, 2, 3]
    push!(a, a)
    @test JSON.json(a) == "[1,2,3,null]"
    a = (a=1,)
    x = [a, a, a]
    @test JSON.json(x) == "[{\"a\":1},{\"a\":1},{\"a\":1}]"
    a = CircularRef(1, nothing)
    a.self = a
    x = [a, a, a]
    @test JSON.json(x) == "[{\"id\":1,\"self\":null},{\"id\":1,\"self\":null},{\"id\":1,\"self\":null}]"
    # custom key function
    @test_throws ArgumentError JSON.json(Dict(Point(1, 2) => "hi"))
    StructUtils.lowerkey(::JSON.JSONStyle, p::Point) = "$(p.x)_$(p.y)"
    @test JSON.json(Dict(Point(1, 2) => "hi")) == "{\"1_2\":\"hi\"}"
    x = JSONText("[1,2,3]")
    @test JSONText(x) === x
    @test JSON.json(x) == "[1,2,3]"
    @test JSON.json((a=1, b=nothing)) == "{\"a\":1,\"b\":null}"
    @test JSON.json((a=1, b=nothing); omit_null=true) == "{\"a\":1}"
    @test JSON.json((a=1, b=nothing); omit_null=false) == "{\"a\":1,\"b\":null}"
    @test JSON.json((a=1, b=[]); omit_empty=true) == "{\"a\":1}"
    @test JSON.json((a=1, b=[]); omit_empty=false) == "{\"a\":1,\"b\":[]}"
    @testset "All string-like types as keys" begin
        date = Dates.DateTime(1970)
        @test JSON.json([
            UUID(0) => "uuid",
            'c' => "char",
            v"0.0.1" => "ver",
            Apple => "Enum 1",
            Orange => "Enum 2",
            date => "date"
        ]) == """{"00000000-0000-0000-0000-000000000000":"uuid","c":"char","0.0.1":"ver","Apple":"Enum 1","Orange":"Enum 2","1970-01-01T00:00:00":"date"}"""
    end

    @testset "Sentinel overrides" begin
        @test JSON.json(JSON.Null()) == "null"
        @test_throws ArgumentError JSON.json(JSON.Omit())
        @test JSON.json((a=1, b=JSON.Null()); omit_null=true) == "{\"a\":1,\"b\":null}"
        @test JSON.json((a=JSON.Omit(), b=JSON.Null())) == "{\"b\":null}"
        @test JSON.json((a=JSON.Omit(), b=2); omit_null=false) == "{\"b\":2}"
        @test JSON.json([JSON.Omit(), 1, JSON.Omit(), 2]) == "[1,2]"
        @test JSON.json([JSON.Omit(), JSON.Omit()]) == "[]"
        x = SentinelOverrides(1, JSON.Null(), nothing, JSON.Omit())
        @test JSON.json(x) == "{\"id\":1,\"forced\":null}"
        @test JSON.json(x; omit_null=false) == "{\"id\":1,\"forced\":null,\"passthrough\":null}"
    end
    # custom style overload
    # Rational lowers to its num/den pair by default, so it round-trips exactly
    @test JSON.json(1//3) == "{\"num\":1,\"den\":3}"
    @test JSON.json(3//4) == "{\"num\":3,\"den\":4}"
    @test JSON.json(-1//3) == "{\"num\":-1,\"den\":3}"
    # ...and a custom style can still override that back to a float
    JSON.lower(::CustomJSONStyle, x::Rational) = float(x)
    @test JSON.json(1//3; style=CustomJSONStyle()) == "0.3333333333333333"
    # @omit_null and @omit_empty
    @test JSON.json(OmitNull(1, nothing)) == "{\"id\":1}"
    @test JSON.json(OmitNull(1, nothing); omit_null=false) == "{\"id\":1,\"name\":null}"
    @test JSON.json(OmitEmpty(1, nothing, [])) == "{\"id\":1}"
    @test JSON.json(OmitEmpty(1, "abc", []); omit_empty=false) == "{\"id\":1,\"value\":\"abc\",\"values\":[]}"
    # float_style and float_precision
    @test JSON.json(Float64(π); float_style=:fixed, float_precision=2) == "3.14"
    @test JSON.json(Float64(π); float_style=:exp, float_precision=2) == "3.14e+00"
    @test_throws ArgumentError JSON.json(Float64(π); float_style=:fixed, float_precision=0)
    @test_throws ArgumentError JSON.json(Float64(π); float_style=:fixed, float_precision=-1)
    @test_throws ArgumentError JSON.json(Float64(π); float_style=:exp, float_precision=0)
    io = IOBuffer()
    @test_throws ArgumentError JSON.json(io, Float64(π); float_style=:fixed, float_precision=0)
    @test_throws ArgumentError JSON.json(Float64(π); float_style=:not_a_style)
end

@testset "JSON.json(Vector{UInt8}, x) matches JSON.json(x)" begin
    for x in Any[nothing, true, 2, -1.5, "a\"b\\c\u00e9", :sym, [1, 2, 3], (1, "a"), Dict("a" => 1, "b"=>nothing)]
        for kw in ((;), (; pretty=true), (; omit_null=true))
            @test JSON.json(Vector{UInt8}, x; kw...)::Vector{UInt8} == codeunits(JSON.json(x; kw...))
        end
    end
end

@testset "Enhanced @omit_null and @omit_empty macros" begin
    # Test structs for new macro functionality

    # Test case 1: Apply @omit_null to existing struct
    struct ExistingStruct1
        id::Int
        name::Union{Nothing, String}
        value::Union{Nothing, Int}
    end
    @omit_null ExistingStruct1

    # Test case 2: Apply @omit_empty to existing struct
    struct ExistingStruct2
        id::Int
        items::Vector{String}
        data::Dict{String, Int}
    end
    @omit_empty ExistingStruct2

    # Test case 3: Chaining with StructUtils.@defaults macro
    @omit_null @defaults struct ChainedStruct1
        id::Int = 1
        name::Union{Nothing, String} = nothing
    end

    @omit_empty @defaults struct ChainedStruct2
        id::Int = 1
        items::Vector{String} = String[]
    end

    # Test case 4: Complex type expressions
    struct ParametricStruct{T}
        id::Int
        value::Union{Nothing, T}
    end
    @omit_null ParametricStruct{String}  # Apply to specific parametric type

    struct SimpleStruct
        id::Int
        name::Union{Nothing, String}
    end
    @omit_null SimpleStruct

    # Tests for case 1: Apply to existing struct
    @test JSON.json(ExistingStruct1(1, nothing, nothing)) == "{\"id\":1}"
    @test JSON.json(ExistingStruct1(1, "test", 42)) == "{\"id\":1,\"name\":\"test\",\"value\":42}"
    @test JSON.json(ExistingStruct1(1, nothing, nothing); omit_null=false) == "{\"id\":1,\"name\":null,\"value\":null}"

    @test JSON.json(ExistingStruct2(1, String[], Dict{String, Int}())) == "{\"id\":1}"
    @test JSON.json(ExistingStruct2(1, ["test"], Dict("key" => 1))) == "{\"id\":1,\"items\":[\"test\"],\"data\":{\"key\":1}}"
    @test JSON.json(ExistingStruct2(1, String[], Dict{String, Int}()); omit_empty=false) == "{\"id\":1,\"items\":[],\"data\":{}}"

    # Tests for case 3: Chained macros with @defaults
    @test JSON.json(ChainedStruct1()) == "{\"id\":1}"  # Uses default constructor from @defaults
    @test JSON.json(ChainedStruct1(2, "test")) == "{\"id\":2,\"name\":\"test\"}"

    @test JSON.json(ChainedStruct2()) == "{\"id\":1}"  # Uses default constructor from @defaults  
    @test JSON.json(ChainedStruct2(2, ["test"])) == "{\"id\":2,\"items\":[\"test\"]}"

    # Tests for case 4: Complex types
    @test JSON.json(ParametricStruct{String}(1, nothing)) == "{\"id\":1}"
    @test JSON.json(ParametricStruct{String}(1, "test")) == "{\"id\":1,\"value\":\"test\"}"

    @test JSON.json(SimpleStruct(1, nothing)) == "{\"id\":1}"
    @test JSON.json(SimpleStruct(1, "test")) == "{\"id\":1,\"name\":\"test\"}"

    # Test error cases
    @test_throws LoadError eval(:(@omit_null 123))
    @test_throws LoadError eval(:(@omit_empty "not_a_type"))
end

@testset "@omit_null/@omit_empty parametric types" begin
    # Test that @omit_null on parametric struct definition works for all instantiations
    @omit_null struct OmitNullParametric{T}
        id::Int
        value::Union{Nothing, T}
    end

    # Should work for any type parameter, not just a specific one
    @test JSON.json(OmitNullParametric{String}(1, nothing)) == "{\"id\":1}"
    @test JSON.json(OmitNullParametric{String}(1, "test")) == "{\"id\":1,\"value\":\"test\"}"
    @test JSON.json(OmitNullParametric{Int}(1, nothing)) == "{\"id\":1}"
    @test JSON.json(OmitNullParametric{Int}(1, 42)) == "{\"id\":1,\"value\":42}"
    @test JSON.json(OmitNullParametric{Float64}(1, nothing)) == "{\"id\":1}"
    @test JSON.json(OmitNullParametric{Float64}(1, 3.14)) == "{\"id\":1,\"value\":3.14}"

    # Verify omit_null can be overridden at callsite
    @test JSON.json(OmitNullParametric{String}(1, nothing); omit_null=false) == "{\"id\":1,\"value\":null}"

    # Test that @omit_empty on parametric struct definition works for all instantiations
    @omit_empty struct OmitEmptyParametric{T}
        id::Int
        items::Vector{T}
    end

    @test JSON.json(OmitEmptyParametric{String}(1, String[])) == "{\"id\":1}"
    @test JSON.json(OmitEmptyParametric{String}(1, ["a", "b"])) == "{\"id\":1,\"items\":[\"a\",\"b\"]}"
    @test JSON.json(OmitEmptyParametric{Int}(1, Int[])) == "{\"id\":1}"
    @test JSON.json(OmitEmptyParametric{Int}(1, [1, 2, 3])) == "{\"id\":1,\"items\":[1,2,3]}"

    # Verify omit_empty can be overridden at callsite
    @test JSON.json(OmitEmptyParametric{String}(1, String[]); omit_empty=false) == "{\"id\":1,\"items\":[]}"

    # Test chaining @omit_null with @defaults on parametric type
    @omit_null @defaults struct ChainedParametric{T}
        id::Int = 0
        value::Union{Nothing, T} = nothing
    end

    @test JSON.json(ChainedParametric{String}()) == "{\"id\":0}"
    @test JSON.json(ChainedParametric{Int}()) == "{\"id\":0}"
    @test JSON.json(ChainedParametric{String}(1, "test")) == "{\"id\":1,\"value\":\"test\"}"
end

@testset "Buffered IO" begin
    # Helper function to create large test data
    function create_large_object(size::Int)
        return Dict{String, Any}(
            "large_array" => collect(1:size),
            "nested_data" => Dict{String, Any}(
                "strings" => ["test_string_$i" for i in 1:div(size, 10)],
                "numbers" => [i * 3.14159 for i in 1:div(size, 10)],
                "booleans" => [i % 2 == 0 for i in 1:div(size, 10)]
            ),
            "metadata" => Dict{String, Any}(
                "size" => size,
                "type" => "test_data",
                "description" => "Large test object for buffered IO testing" * "x"^100
            )
        )
    end

    @testset "Basic buffered IO functionality" begin
        # Test with small buffer size (512 bytes)
        test_data = create_large_object(100)
        
        # Test writing to IOBuffer with small buffer
        io1 = IOBuffer()
        JSON.json(io1, test_data; bufsize=512)
        result1 = String(take!(io1))
        
        # Test writing to IOBuffer with default buffer size
        io2 = IOBuffer()
        JSON.json(io2, test_data)
        result2 = String(take!(io2))
        
        # Results should be identical regardless of buffer size
        @test result1 == result2
        
        # Test writing to IOBuffer with very large buffer
        io3 = IOBuffer()
        JSON.json(io3, test_data; bufsize=1024*1024)  # 1MB buffer
        result3 = String(take!(io3))
        
        @test result1 == result3
        
        # Verify the JSON can be parsed back correctly
        parsed = JSON.parse(result1)
        @test parsed["large_array"] == collect(1:100)
        @test parsed["metadata"]["size"] == 100
    end

    @testset "Buffer size boundary conditions" begin
        # Create data that will test buffer boundaries
        test_data = create_large_object(500)
        expected_result = JSON.json(test_data)
        
        # Test with various buffer sizes around typical JSON size
        buffer_sizes = [64, 128, 256, 512, 1024, 2048, 4096, 8192]
        
        for bufsize in buffer_sizes
            io = IOBuffer()
            JSON.json(io, test_data; bufsize=bufsize)
            result = String(take!(io))
            @test result == expected_result
        end
    end

    @testset "Multiple flush scenarios" begin
        # Create data large enough to trigger multiple flushes
        large_data = create_large_object(2000)
        
        # Test with very small buffer to force multiple flushes
        io = IOBuffer()
        JSON.json(io, large_data; bufsize=256)
        result_small_buf = String(take!(io))
        
        # Compare with large buffer (no flushes)
        io2 = IOBuffer()
        JSON.json(io2, large_data; bufsize=1024*1024)
        result_large_buf = String(take!(io2))
        
        @test result_small_buf == result_large_buf
        
        # Verify correctness by parsing
        parsed = JSON.parse(result_small_buf)
        @test length(parsed["large_array"]) == 2000
        @test parsed["metadata"]["size"] == 2000
    end

    @testset "Array and object combinations with buffering" begin
        # Test mix of arrays and objects that might cross buffer boundaries
        mixed_data = [
            Dict("id" => i, "data" => collect((i-1)*10+1:i*10), "metadata" => "item_$i" * "x"^50)
            for i in 1:100
        ]
        
        buffer_sizes = [128, 512, 2048]
        expected = JSON.json(mixed_data)
        
        for bufsize in buffer_sizes
            io = IOBuffer()
            JSON.json(io, mixed_data; bufsize=bufsize)
            result = String(take!(io))
            @test result == expected
        end
    end

    @testset "String escaping with buffering" begin
        # Test strings that require escaping across buffer boundaries
        strings_with_escaping = [
            "String with \"quotes\" and \\backslashes\\",
            "String with\nnewlines\tand\ttabs",
            "Unicode string: 🌟🚀💻🔥⭐",
            "Mixed content: \"Hello\\nWorld\"\t🌍",
            "Very long string: " * "A"^1000 * " with \" quotes \" and \\ backslashes \\"
        ]
        
        test_data = Dict("strings" => strings_with_escaping)
        expected = JSON.json(test_data)
        
        # Test with small buffer that will split escaped sequences
        io = IOBuffer()
        JSON.json(io, test_data; bufsize=64)
        result = String(take!(io))
        @test result == expected
        
        # Verify by parsing back
        parsed = JSON.parse(result)
        @test parsed["strings"] == strings_with_escaping
    end

    @testset "Pretty printing with buffering" begin
        test_data = create_large_object(50)
        
        # Test pretty printing with different buffer sizes
        buffer_sizes = [256, 1024, 4096]
        
        for bufsize in buffer_sizes
            # Pretty printing with 2 spaces
            io1 = IOBuffer()
            JSON.json(io1, test_data; pretty=2, bufsize=bufsize)
            result1 = String(take!(io1))
            
            # Compare with reference (large buffer)
            io2 = IOBuffer()
            JSON.json(io2, test_data; pretty=2, bufsize=1024*1024)
            result2 = String(take!(io2))
            
            @test result1 == result2
            
            # Ensure it's actually pretty printed
            @test contains(result1, "\n")
            @test contains(result1, "  ")  # indentation
        end
    end

    @testset "Delimiters at the end of a write buffer" begin
        # '[' and 'true' exactly fill the buffer, so the buffer is flushed
        # before the separator after 'true' is written.
        io = IOBuffer()
        JSON.json(io, [true]; bufsize=5)
        @test String(take!(io)) == "[true]"

        rows = [(name="λ", active=true), (name="a\n\"", active=false)]
        for opts in ((;), (; pretty=2), (; jsonlines=true)), bufsize in 1:16
            JSON.json(io, rows; opts..., bufsize)
            @test take!(io) == JSON.json(Vector{UInt8}, rows; opts...)
        end
    end

    @testset "Streaming keeps the write buffer near bufsize" begin
        # Values of irregular length often end exactly at the end of the buffer.
        values = [isodd(i) ? i : string(i) for i in 1:20_000]
        for opts in ((;), (; pretty=2), (; jsonlines=true))
            io = WriteSizes(UInt8[], Int[])
            JSON.json(io, values; opts..., bufsize=64)
            @test io.bytes == JSON.json(Vector{UInt8}, values; opts...)
            @test maximum(io.sizes) <= 2 * 64
        end
    end

    @testset "Edge cases and error conditions" begin
        # Test with minimal buffer size
        simple_data = Dict("key" => "value")
        
        # Very small buffer (smaller than a single JSON element)
        io = IOBuffer()
        JSON.json(io, simple_data; bufsize=8)
        result = String(take!(io))
        @test result == "{\"key\":\"value\"}"
        
        # Test with empty data
        io = IOBuffer()
        JSON.json(io, Dict{String,Any}(); bufsize=32)
        result = String(take!(io))
        @test result == "{}"
        
        # Test with array
        io = IOBuffer()
        JSON.json(io, Int[]; bufsize=32)
        result = String(take!(io))
        @test result == "[]"
    end

    @testset "File writing with buffering" begin
        # Test writing to actual file with different buffer sizes
        test_data = create_large_object(300)
        expected = JSON.json(test_data)
        
        temp_files = String[]
        
        try
            for (i, bufsize) in enumerate([512, 2048, 8192])
                filename = tempname() * ".json"
                push!(temp_files, filename)
                
                # Write with specific buffer size
                open(filename, "w") do io
                    JSON.json(io, test_data; bufsize=bufsize)
                end
                
                # Read back and verify
                content = read(filename, String)
                @test content == expected
                
                # Parse to verify correctness
                parsed = JSON.parse(content)
                @test parsed["large_array"][1] == 1
                @test parsed["large_array"][end] == 300
            end
        finally
            # Clean up temp files
            for filename in temp_files
                isfile(filename) && rm(filename)
            end
        end
    end

    @testset "JSONLines with buffering" begin
        # Test JSONLines format with buffering
        data = [
            Dict("id" => i, "value" => "item_$i", "data" => collect(1:i))
            for i in 1:20
        ]
        
        buffer_sizes = [128, 512, 2048]
        expected = JSON.json(data; jsonlines=true)
        
        for bufsize in buffer_sizes
            io = IOBuffer()
            JSON.json(io, data; jsonlines=true, bufsize=bufsize)
            result = String(take!(io))
            @test result == expected
            
            # Verify each line is valid JSON
            lines = split(strip(result), '\n')
            @test length(lines) == 20
            for (i, line) in enumerate(lines)
                parsed_line = JSON.parse(line)
                @test parsed_line["id"] == i
            end
        end
    end

    @testset "Circular references with buffering" begin
        # Test circular reference handling with small buffers
        a = Any[1, 2, 3]
        push!(a, a)  # circular reference
        
        buffer_sizes = [64, 256, 1024]
        expected = "[1,2,3,null]"  # circular ref becomes null
        
        for bufsize in buffer_sizes
            io = IOBuffer()
            JSON.json(io, a; bufsize=bufsize)
            result = String(take!(io))
            @test result == expected
        end
    end

    @testset "Test pre-1.0 compat for object Tuple keys" begin
        @test JSON.json(Dict(("a", "b") => 1)) == "{\"(\\\"a\\\", \\\"b\\\")\":1}"
    end
end

@testset "sort_keys" begin
    # default (nothing): Dict keys are sorted, Object and other AbstractDicts preserve iteration order
    @test JSON.json(Dict("c" => 3, "a" => 1, "b" => 2)) == "{\"a\":1,\"b\":2,\"c\":3}"
    obj = JSON.Object("c" => 3, "a" => 1, "b" => 2)
    @test JSON.json(obj) == "{\"c\":3,\"a\":1,\"b\":2}"
    ordered = Issue447OrderedDict([:b => 2, :a => 1])
    @test JSON.json(ordered) == "{\"b\":2,\"a\":1}"

    # sort_keys=true: all AbstractDicts sorted, including Object
    @test JSON.json(Dict("c" => 3, "a" => 1, "b" => 2); sort_keys=true) == "{\"a\":1,\"b\":2,\"c\":3}"
    @test JSON.json(obj; sort_keys=true) == "{\"a\":1,\"b\":2,\"c\":3}"
    @test JSON.json(ordered; sort_keys=true) == "{\"a\":1,\"b\":2}"

    # sort_keys=false: no sorting for any AbstractDict
    @test JSON.json(obj; sort_keys=false) == "{\"c\":3,\"a\":1,\"b\":2}"
    @test JSON.json(ordered; sort_keys=false) == "{\"b\":2,\"a\":1}"

    # empty dict
    @test JSON.json(Dict{String,Any}()) == "{}"
    @test JSON.json(Dict{String,Any}(); sort_keys=true) == "{}"

    # single key
    @test JSON.json(Dict("only" => 42)) == "{\"only\":42}"

    # nested dicts are sorted recursively by default
    @test JSON.json(Dict("z" => Dict("b" => 2, "a" => 1), "a" => 3)) == "{\"a\":3,\"z\":{\"a\":1,\"b\":2}}"

    # arrays are not affected, but dicts inside arrays are sorted
    @test JSON.json([Dict("b" => 2, "a" => 1), Dict("d" => 4, "c" => 3)]) == "[{\"a\":1,\"b\":2},{\"c\":3,\"d\":4}]"

    # Symbol keys (lowered to strings via lowerkey, sorted as strings)
    @test JSON.json(Dict(:zebra => 1, :apple => 2)) == "{\"apple\":2,\"zebra\":1}"

    # Integer keys (lowered to strings, sorted lexicographically as strings)
    @test JSON.json(Dict(3 => "c", 1 => "a", 2 => "b")) == "{\"1\":\"a\",\"2\":\"b\",\"3\":\"c\"}"

    # nested Object inside Dict: Dict sorted, Object preserves order (default)
    @test JSON.json(Dict("z" => JSON.Object("b" => 2, "a" => 1), "a" => 3)) == "{\"a\":3,\"z\":{\"b\":2,\"a\":1}}"
    # with sort_keys=true, both are sorted
    @test JSON.json(Dict("z" => JSON.Object("b" => 2, "a" => 1), "a" => 3); sort_keys=true) == "{\"a\":3,\"z\":{\"a\":1,\"b\":2}}"

    # sort_keys + pretty printing
    @test JSON.json(Dict("c" => 3, "a" => 1, "b" => 2); pretty=true) == "{\n  \"a\": 1,\n  \"b\": 2,\n  \"c\": 3\n}"

    # sort_keys + omit_null
    @test JSON.json(Dict("c" => nothing, "a" => 1, "b" => 2); omit_null=true) == "{\"a\":1,\"b\":2}"

    # sort_keys does not affect structs (struct field order is deterministic)
    @test JSON.json(A(1, 2, 3, 4); sort_keys=true) == "{\"a\":1,\"b\":2,\"c\":3,\"d\":4}"

    # sort_keys does not affect arrays
    @test JSON.json([3, 1, 2]; sort_keys=true) == "[3,1,2]"

    # sort_keys does not affect NamedTuples (field order is deterministic)
    @test JSON.json((z=1, a=2); sort_keys=true) == "{\"z\":1,\"a\":2}"

    # deeply nested mixed structures
    deep = Dict("z" => [Dict("b" => Dict("d" => 4, "c" => 3), "a" => 1)], "m" => 2)
    @test JSON.json(deep) == "{\"m\":2,\"z\":[{\"a\":1,\"b\":{\"c\":3,\"d\":4}}]}"

    # IO path
    io = IOBuffer()
    JSON.json(io, Dict("c" => 3, "a" => 1, "b" => 2))
    @test String(take!(io)) == "{\"a\":1,\"b\":2,\"c\":3}"

    # file path
    fname = tempname()
    JSON.json(fname, Dict("c" => 3, "a" => 1))
    @test read(fname, String) == "{\"a\":1,\"c\":3}"
    rm(fname)

    # sort_keys + jsonlines (dicts inside array should be sorted)
    @test JSON.json([Dict("b" => 2, "a" => 1), Dict("d" => 4, "c" => 3)]; jsonlines=true) == "{\"a\":1,\"b\":2}\n{\"c\":3,\"d\":4}\n"

    # sort_keys + buffered IO (small buffer forces flushes)
    io = IOBuffer()
    large = Dict(string(Char('a' + i)) => i for i in 0:25)
    JSON.json(io, large; bufsize=64)
    result = String(take!(io))
    parsed_keys = [m.match for m in eachmatch(r"\"([a-z])\"", result)]
    @test parsed_keys == sort(parsed_keys)

    # keys are converted once, and values are not looked up again (a scan per key in an Object)
    ints = Dict{Int,Float64}(k => k * 1.5 for k in 0:99)
    @test JSON.json(ints) == "{" * join(("\"$k\":$(k * 1.5)" for k in sort(0:99; by=string)), ",") * "}"
    @test @allocated(JSON.json(ints)) < 30_000
    big = JSON.parse("{" * join(("\"k$i\":$i" for i in 40_000:-1:1), ",") * "}")
    @test JSON.json(big; sort_keys=true) == "{" * join(("\"k$i\":$i" for i in sort(1:40_000; by=i -> "k$i")), ",") * "}"
    @test @elapsed(JSON.json(big; sort_keys=true)) < 1
end

@testset "jsonlines keeps the custom style for nested values" begin
    @test JSON.json([Dict("a" => 1//4)]; style=FloatRationalStyle()) == "[{\"a\":0.25}]"
    @test JSON.json([Dict("a" => 1//4)]; style=FloatRationalStyle(), jsonlines=true) == "{\"a\":0.25}\n"
end

@testset "Any-valued containers write each parse type directly; others take applyany" begin
    v = Any[1, 1.5, "s", true, nothing, missing, Any[1], JSON.Object{String,Any}("a" => 1), Dict{String,Any}("b" => 2), BigInt(1), BigFloat(1)]
    @test JSON.json(v) == "[1,1.5,\"s\",true,null,null,[1],{\"a\":1},{\"b\":2},1,1.0]"
    @test JSON.json(Dict{String,Any}("a" => Any[missing])) == "{\"a\":[null]}"
    @test JSON.json(Pair{String,Any}["a" => 1, "b" => nothing]) == "{\"a\":1,\"b\":null}"
    s = "{\"i\":1,\"a\":[1.5,\"x\",null,{\"b\":[true]}]}"
    @test JSON.json(JSON.parse(s)) == s
    # any other element type lowers through `applyany`, which a style can close off
    @test JSON.json(Any[Int8(1), (a=1,)]) == "[1,{\"a\":1}]"
    @test JSON.json(Dict{String,Any}("z" => Int8(1), "a" => (b=1,)); sort_keys=true) == "{\"a\":{\"b\":1},\"z\":1}"
    # the parse produces `Int64` on every platform, so the literal is written as one (`Int32` on x86 would take `applyany`)
    @test JSON.json(Any[Int64(1), "x"]; style=ClosedStyle()) == "[1,\"x\"]"
    @test_throws ArgumentError JSON.json(Any[Int8(1)]; style=ClosedStyle())
    @test_throws ArgumentError JSON.json(Dict{String,Any}("z" => Int8(1)); style=ClosedStyle(), sort_keys=true)
    # outputs far past the initial size guess grow the buffer correctly
    strs = fill("y"^1000, 5000)
    @test JSON.json(strs) == "[" * join(("\"" * x * "\"" for x in strs), ",") * "]"
end

@testset "nested Any-valued containers are written without an allocation each" begin
    s = "[" * join(("{\"a\":[$i,{\"b\":[null,\"x\"]}],\"c\":{\"d\":1.5}}" for i in 1:1000), ",") * "]"
    for dicttype in (JSON.Object{String,Any}, Dict{String,Any})
        x = JSON.parse(s; dicttype)
        @test JSON.parse(JSON.json(x; sort_keys=false); dicttype) == x
        # a recursive write that isn't compiled statically boxes the closure for each container
        @test @allocations(JSON.json(x; sort_keys=false)) < 100
    end
    # the closure's call has one method, so writing a value of unknown type infers as `nothing`
    # and no element's result is checked for an `EarlyReturn` at run time
    WC = JSON.WriteClosure{JSON.WriteOptions{typeof(JSON.JSONWriteStyle())}, true, Nothing}
    @test Base.return_types(JSON.applyany, (typeof(JSON.JSONWriteStyle()), WC, Int, Any)) == [Nothing]
end

@testset "LazyValue is written as its materialized value" begin
    for s in ("{\"a\":1}", "[1,{\"b\":2}]", "\"s\"", "1", "1.5", "true", "null", "[]", "{}",
              "{\"a\":{\"b\":[true,null,\"x\",{\"c\":[]}]}}")
        x = JSON.lazy(s)
        @test JSON.json(x) == s
        @test sprint(JSON.print, x) == s
        @test JSON.json([x]) == "[$s]"
        @test JSON.json(x, 2) == JSON.json(x[], 2)
    end
    @test JSON.json(JSON.lazy("{\"a\":[1]}"), 2) == "{\n  \"a\": [\n    1\n  ]\n}"
    # escaped keys are decoded, then escaped again only where JSON requires it
    @test JSON.json(JSON.lazy("{\"a\\u0041\":1}")) == "{\"aA\":1}"
    @test JSON.json(JSON.lazy("{\"q\\\"k\":\"v\\n\"}")) == "{\"q\\\"k\":\"v\\n\"}"
    # nested lazy values are materialized before the omit checks
    @test JSON.json((a=JSON.lazy("null"), b=1); omit_null=true) == "{\"b\":1}"
end

@testset "writer edge cases" begin
    # strings whose code units aren't bytes are written as UTF-8
    s = "a€\"\n😀é"
    @test JSON.json(UTF16Str(s)) == JSON.json(s)
    @test JSON.json(Dict(UTF16Str("é") => [UTF16Str(s), UTF16Str("")])) == "{\"é\":[$(JSON.json(s)),\"\"]}"
    # a float_precision too large to size the buffer is rejected, not written past its end
    @test_throws ArgumentError JSON.json(1.5; float_style=:exp, float_precision=typemax(Int))
    @test_throws ArgumentError JSON.json([1.5]; float_style=:fixed, float_precision=typemax(Int) - 307)
    @test JSON.json(0.5; float_style=:fixed, float_precision=1_000_000) == "0.5" * "0"^999_999
    # a 0-dim array is written as its lowered element
    @test JSON.json(fill(missing)) == "null"
    @test JSON.json(fill(1//3)) == "{\"num\":1,\"den\":3}"
    @test JSON.json(fill([1 2; 3 4])) == "[[1,3],[2,4]]"
    @test JSON.json((a=fill(missing),)) == "{\"a\":null}"
    # inline_limit leaves unsized iterators pretty-printed
    @test JSON.json((x for x in 1:5 if isodd(x)); pretty=2, inline_limit=4) == "[\n  1,\n  3,\n  5\n]"
    # omit_empty drops empty matrices and sets
    @test JSON.json((m=zeros(0, 0), m2=zeros(2, 0), s=Set{Int}(), m3=zeros(0, 2)); omit_empty=true) == "{\"m3\":[[],[]]}"
    # the omit macros don't need `JSON` in scope
    @test JSON.json(OmitMacroScope.Documented(nothing)) == "{}"
    @test JSON.json(OmitMacroScope.Empties(Int[])) == "{}"
    @test occursin("A documented struct.", string(@doc OmitMacroScope.Documented))
    # `tostring` text that isn't a JSON number is written as a string
    for t in ("1.", ".5", "01", "1e", "1e+", "-", "1-2", "", "+1", "0x1", "1.5e+3x")
        @test JSON.json([ExponentNumber(t)]) == "[\"$t\"]"
    end
    for t in ("0", "-0", "10", "-1.25E-3", "0.0e0", "1e+300")
        @test JSON.json([ExponentNumber(t)]) == "[$t]"
    end
    # strings and numbers skip the cycle check; containers still break cycles
    str, n = "x", big(1)
    a = Any[str, n, Any[str, n]]
    push!(a, a)
    @test JSON.json(a) == "[\"x\",1,[\"x\",1],null]"
end

@testset "Julia code and method objects are written as strings (#565)" begin
    # walking their fields crashed the process on Julia 1.12 and 1.13
    m = first(methods(sin))
    ci = only(code_lowered(sin, (Float64,)))
    ip = Base.InterpreterIP(ci, 1, Main)
    tn = Base.unwrap_unionall(Vector).name
    for x in (m, ci, ip, tn, GlobalRef(Base, :sin), GlobalRef(Base, :sin).binding)
        @test JSON.json(x) == JSON.json(string(x))
    end
    @test JSON.json(GlobalRef(Base, :sin)) == "\"Base.sin\""
    ex = Meta.lower(Main, :(f(x) = 1))
    @test JSON.json(ex) == "{\"head\":\"thunk\",\"args\":[$(JSON.json(string(ex.args[1])))]}"
    # the backtrace a log record carries for `exception=(err, catch_backtrace())`
    bt = Union{Ptr{Nothing}, Base.InterpreterIP}[Ptr{Nothing}(1), ip]
    @test JSON.json(bt) == "[$(JSON.json(string(bt[1]))),$(JSON.json(string(ip)))]"
    st = stacktrace()
    @test JSON.json(st) == JSON.json(map(string, st))
    @test JSON.json(Dict(m => 1)) == "{$(JSON.json(string(m))):1}"
end

struct FastIntRow
    i8::Int8
    i16::Int16
    i32::Int32
    i64::Int64
    u8::UInt8
    u16::UInt16
    u32::UInt32
    u64::UInt64
    b::Bool
    n::Nothing
    f32::Float32
    f64::Float64
end

struct FastMixedRow
    id::Int64
    name::String
    note::Union{Nothing, String}
    score::Union{Nothing, Float64}
    rank::Union{Nothing, UInt8}
    active::Bool
end

struct FastLoweredRow
    id::Int
    label::String
end
StructUtils.lower(::JSON.JSONStyle, x::FastLoweredRow) = (id = x.id, lowered = x.label)

struct FastAlternatingLower
    id::Int
    wrap::Bool
end
StructUtils.lower(::JSON.JSONStyle, x::FastAlternatingLower) = x.wrap ? (wrapped = x.id, extra = "0123456789"^20) : x

struct PartialRecord
    name::String
    PartialRecord() = new()
end

struct CustomFields
    value::Int
end
function StructUtils.applyeach(st::JSON.JSONStyle, f, x::CustomFields)
    f("skipped", JSON.Omit())
    x.value > 0 && f("line\nkey", [x.value])
    x.value > 0 && f(uppercase(StructUtils.lowerkey(st, :value)), x.value)
    return nothing
end

struct SkipRow
    id::Int
end
StructUtils.lower(::JSON.JSONStyle, x::SkipRow) = x.id < 0 ? JSON.Omit() : x

@testset "fast struct writer, integer LUT, and json_into!" begin
    # Integer LUT covers boundaries and every digit-count tier.
    for T in (Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64)
        for v in (typemin(T), typemax(T), zero(T), one(T))
            @test JSON.json(v) == string(v)
        end
    end
    for p in 0:18
        v = Int64(10)^p
        @test JSON.json(v) == string(v)
        @test JSON.json(v - 1) == string(v - 1)
        @test JSON.json(-v) == string(-v)
        @test JSON.json(-(v - 1)) == string(-(v - 1))
    end
    for v in (UInt64(10)^19 - 1, UInt64(10)^19, typemax(UInt64) - 1, typemax(UInt64))
        @test JSON.json(v) == string(v)
    end

    # Wider integers use the general writer and can outgrow the initial buffer.
    for v in (typemin(Int128), typemax(Int128), typemax(UInt128))
        expected = string(v)
        @test JSON.json(v) == expected
        buf = UInt8[0xaa]
        pos = JSON.json_into!(buf, 2, v)
        @test buf[1] == 0xaa
        @test String(buf[2:pos-1]) == expected
        io = IOBuffer()
        JSON.json(io, v; bufsize=1)
        @test String(take!(io)) == expected
    end

    # Signed and unsigned boundaries in records and vectors.
    rmin = FastIntRow(typemin(Int8), typemin(Int16), typemin(Int32), typemin(Int64),
        typemin(UInt8), typemin(UInt16), typemin(UInt32), typemin(UInt64),
        false, nothing, Float32(-1.25), -3.5)
    rmax = FastIntRow(typemax(Int8), typemax(Int16), typemax(Int32), typemax(Int64),
        typemax(UInt8), typemax(UInt16), typemax(UInt32), typemax(UInt64),
        true, nothing, Float32(0.0), 1.5e20)
    expected_min = "{\"i8\":-128,\"i16\":-32768,\"i32\":-2147483648,\"i64\":-9223372036854775808,\"u8\":0,\"u16\":0,\"u32\":0,\"u64\":0,\"b\":false,\"n\":null,\"f32\":-1.25,\"f64\":-3.5}"
    @test JSON.json(rmin) == expected_min
    @test String(JSON.json(Vector{UInt8}, rmin)) == expected_min
    @test JSON.json([rmin, rmax]) == "[" * JSON.json(rmin) * "," * JSON.json(rmax) * "]"
    @test JSON.json(FastIntRow[]) == "[]"
    @test String(JSON.json(Vector{UInt8}, FastIntRow[])) == "[]"

    # Non-finite floats in fast struct fields still throw ArgumentError unless allownan=true.
    rnan = FastIntRow(0, 0, 0, 0, 0, 0, 0, 0, false, nothing, Float32(0), NaN)
    rinf = FastIntRow(0, 0, 0, 0, 0, 0, 0, 0, false, nothing, Inf32, 0.0)
    @test_throws ArgumentError JSON.json(rnan)
    @test_throws ArgumentError JSON.json(rinf)
    @test_throws ArgumentError JSON.json([rmin, rnan])
    @test occursin("\"f64\":NaN", JSON.json(rnan; allownan=true))

    # Nullable and String fields (including escaping) in fast general path.
    m1 = FastMixedRow(1, "alice", nothing, nothing, nothing, true)
    m2 = FastMixedRow(2, "bob \"quote\"\nline", "hello", 9.5, UInt8(7), false)
    @test JSON.json(m1) == "{\"id\":1,\"name\":\"alice\",\"note\":null,\"score\":null,\"rank\":null,\"active\":true}"
    @test JSON.json(m2) == "{\"id\":2,\"name\":\"bob \\\"quote\\\"\\nline\",\"note\":\"hello\",\"score\":9.5,\"rank\":7,\"active\":false}"
    @test JSON.json([m1, m2]) == "[" * JSON.json(m1) * "," * JSON.json(m2) * "]"
    @test String(JSON.json(Vector{UInt8}, [m1, m2])) == JSON.json([m1, m2])

    # Custom StructUtils.lower is honored on both single structs and Vector elements.
    lr = FastLoweredRow(42, "ok")
    @test JSON.json(lr) == "{\"id\":42,\"lowered\":\"ok\"}"
    @test JSON.json([lr]) == "[{\"id\":42,\"lowered\":\"ok\"}]"
    alt = [FastAlternatingLower(1, true), FastAlternatingLower(2, false), FastAlternatingLower(3, true)]
    @test JSON.json(alt) == "[{\"wrapped\":1,\"extra\":\"$("0123456789"^20)\"},{\"id\":2,\"wrap\":false},{\"wrapped\":3,\"extra\":\"$("0123456789"^20)\"}]"

    # Special NamedTuple field names that require JSON escaping.
    nt_esc = NamedTuple{(Symbol("a\"b"), Symbol("c\nd"))}((1, "x"))
    @test JSON.json(nt_esc) == "{\"a\\\"b\":1,\"c\\nd\":\"x\"}"

    # json_into! writes directly into a caller-owned buffer, grows as needed, and supports offset/kwargs.
    buf = Vector{UInt8}(undef, 4)
    pos = JSON.json_into!(buf, 1, m1)
    @test String(copy(view(buf, 1:pos-1))) == JSON.json(m1)
    pos2 = JSON.json_into!(buf, pos, m2)
    @test String(copy(view(buf, pos:pos2-1))) == JSON.json(m2)
    # Zero allocations on a pre-sized buffer for fast structs and vectors of structs.
    bigbuf = Vector{UInt8}(undef, 4096)
    rows = [m1, m2]
    JSON.json_into!(bigbuf, 1, m1)
    JSON.json_into!(bigbuf, 1, rmin)
    JSON.json_into!(bigbuf, 1, rows)
    @test (@allocated JSON.json_into!(bigbuf, 1, m1)) == 0
    @test (@allocated JSON.json_into!(bigbuf, 1, rmin)) == 0
    @test (@allocated JSON.json_into!(bigbuf, 1, rows)) == 0
    # Keyword options and bounds checks work on json_into!.
    p_pretty = JSON.json_into!(bigbuf, 1, (a=1, b=nothing); omit_null=true)
    @test String(copy(view(bigbuf, 1:p_pretty-1))) == "{\"a\":1}"
    for bad in (-1, 0, length(bigbuf) + 2, typemax(Int))
        @test_throws BoundsError JSON.json_into!(bigbuf, bad, m1)
    end
    @test_throws ArgumentError JSON.json_into!(bigbuf, 1, bigbuf)

    # Compare compact output to the streaming writer, including its field
    # visitation and handling of undefined and omitted values.
    partial = Vector{FastMixedRow}(undef, 2)
    partial[2] = m2
    skipped = SkipRow.([-1, 1, -2, 2, -3])
    @test JSON.json(skipped) == "[{\"id\":1},{\"id\":2}]"
    @test JSON.json(CustomFields(0)) == "{}"
    @test JSON.json(CustomFields(1)) == "{\"line\\nkey\":[1],\"VALUE\":1}"
    @test StructUtils.lowerkey(JSON.JSONWriteStyle(), :id) === "id"
    @test JSON.json(Dict(:id => 1)) == "{\"id\":1}"
    @test JSON.json(PARENT_ROWS) == "[{\"parent\":null}]"
    @test JSON.json(PartialRecord()) == "{\"name\":null}"
    for x in (partial, PartialRecord(), CustomFields(1), skipped, alt, rmax,
              Union{}[], [m1, m2], [rmin, rmax], view(rows, 1:2), nt_esc)
        io = IOBuffer()
        JSON.json(io, x; bufsize=1)
        expected = take!(io)
        @test JSON.json(Vector{UInt8}, x) == expected
        out = UInt8[0xaa]
        n = JSON.json_into!(out, 2, x)
        @test out[1] == 0xaa
        @test out[2:n-1] == expected
    end
    out = UInt8[]
    n = JSON.json_into!(out, 1, rows; pretty=true, omit_null=true)
    @test String(out[1:n-1]) == JSON.json(rows; pretty=true, omit_null=true)
    @test_throws ArgumentError JSON.json_into!(out, 1, JSON.Omit())
end

@testset "escape_html option" begin
    dangerous = "</script><img src=x onerror=alert(1)>&a\u2028b\u2029c"
    # Default leaves HTML characters unescaped.
    @test JSON.json(dangerous) == "\"</script><img src=x onerror=alert(1)>&a\u2028b\u2029c\""
    # escape_html=true escapes <, >, &, U+2028, and U+2029 in both keys and values.
    escaped_str = JSON.json(dangerous; escape_html=true)
    @test escaped_str == "\"\\u003c/script\\u003e\\u003cimg src=x onerror=alert(1)\\u003e\\u0026a\\u2028b\\u2029c\""
    @test JSON.parse(escaped_str) == dangerous

    obj = Dict("<key&>" => "</script>\u2028\u2029", "plain" => "hello")
    encoded = JSON.json(obj; escape_html=true)
    @test !occursin('<', encoded) && !occursin('>', encoded) && !occursin('&', encoded)
    @test !occursin('\u2028', encoded) && !occursin('\u2029', encoded)
    @test JSON.parse(encoded) == obj

    # Works with structs, IO streaming, json_into!, Vector{UInt8}, and jsonlines.
    io = IOBuffer()
    JSON.json(io, [(; html = "<b>a & b</b>")]; jsonlines=true, escape_html=true)
    @test String(take!(io)) == "{\"html\":\"\\u003cb\\u003ea \\u0026 b\\u003c/b\\u003e\"}\n"
    buf = Vector{UInt8}(undef, 8)
    n = JSON.json_into!(buf, 1, (; s = "<>&"); escape_html=true)
    @test String(buf[1:n-1]) == "{\"s\":\"\\u003c\\u003e\\u0026\"}"
    @test String(JSON.json(Vector{UInt8}, "<&>"; escape_html=true)) == "\"\\u003c\\u0026\\u003e\""
    for s in ("", "\n\t\"\\", "€—", "\u2028a\u2029", "a\u2028\u2029b", "\u2028"^20)
        data = Dict(s => s)
        JSON.json(io, data; escape_html=true, bufsize=1)
        output = String(take!(io))
        @test output == JSON.json(data; escape_html=true)
        @test JSON.parse(output) == data
    end
    # Non-U+2028/2029 3-byte UTF-8 sequences starting with 0xe2 (e.g. '€' = E2 82 AC, '—' = E2 80 94) stay intact.
    utf8_mix = "€—\u2028\u2029<"
    @test JSON.json(utf8_mix; escape_html=true) == "\"€—\\u2028\\u2029\\u003c\""
    @test JSON.parse(JSON.json(utf8_mix; escape_html=true)) == utf8_mix
end

end # @testset "JSON.json"
