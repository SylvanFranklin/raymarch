-- Run from the repository root with lua Tests/Lua/text.lua.
local function check(plugin, examples)
    local path = "staging/" .. plugin .. ".lua"
    local commands = dofile(path)
    local file = assert(io.open(path))
    local header = file:read("a"):match("^%-%-%[%[raymarch(.-)%]%]")
    file:close()
    local declared = {}
    for id in header:gmatch("%[commands%.([%w_]+)%]") do
        assert(type(commands[id]) == "function" and examples[id], plugin .. " missing " .. id)
        declared[id] = true
    end
    for id, example in pairs(examples) do
        assert(declared[id], plugin .. " did not declare " .. id)
        local value = commands[id](example[1])
        assert(value == example[2], ("%s:%s expected %q, got %q"):format(plugin, id, example[2], value))
    end
    for id, command in pairs(commands) do
        assert(declared[id], plugin .. " unexpected export " .. id)
        assert(type(command("")) == "string")
    end
    return commands
end

check("case", {
    snake = {"getHTTPServer 2", "get_http_server_2"},
    kebab = {"Title: déjà vu", "title-déjà-vu"},
    constant = {"sizeInBytes", "SIZE_IN_BYTES"},
    camel = {"root_path", "rootPath"},
    pascal = {"new ID", "NewId"},
})

check("lines", {
    sort = {"b\na\nb", "a\nb\nb"},
    unique = {"x\r\nx\r\ny\r\n", "x\ny\n"},
    reverse = {"a\n\nb", "b\n\na"},
    nonempty = {"\ta\n \t\n\nfoo", "\ta\nfoo"},
    number = {"a\rb\r", "1. a\n2. b\n"},
})

check("prose", {
    single_line = {"   hello \r\nworld ", "hello world"},
    unwrap = {"\n one\ntwo\n  \r\nthree\n", "one two\n\nthree"},
    straighten = {"“That’s it…”", '"That\'s it..."'},
    typeset = {"Hello... -- today", "Hello… — today"},
    trim_lines = {"\t a  \n  b\t \r\n", "a\nb\r\n"},
})

check("markdown", {
    quote = {"one\n\ntwo\n", "> one\n> \n> two"},
    tasks = {"x\n \r\ny", "- [ ] x\n- [ ] y"},
    code = {"`tick", "`` `tick ``"},
    fence = {"```\n", "````\n```\n````"},
    bold = {"bold", "**bold**"},
})

local html = check("html", {
    escape = {"<&>\"'", "&lt;&amp;&gt;&quot;&apos;"},
    unescape = {"&amp;lt;&#65;&#x1f680;&unknown;", "&lt;A🚀&unknown;"},
    paragraph = {"Me & you", "<p>Me &amp; you</p>"},
    list = {"a\n\nb>", "<ul>\n  <li>a</li>\n  <li>b&gt;</li>\n</ul>"},
    preformatted = {"<p>", "<pre><code>&lt;p&gt;</code></pre>"},
})
assert(html.unescape("&#xD800;&#1114112;") == "&#xD800;&#1114112;")

check("escapes", {
    shell = {"x'y $HOME", "'x'\\''y $HOME'"},
    json = {'x\n"\\', '"x\\u000a\\"\\\\"'},
    csv = {'x,"y"', '"x,""y"""'},
    regex = {"[a-z]+(x).", "\\[a-z\\]\\+\\(x\\)\\."},
    lua = {'a"b', '"a\\"b"'},
})

local paths = check("paths", {
    basename = {"/tmp/文件///", "文件"},
    parent = {"/a/b/", "/a"},
    stem = {"archive.tar.gz", "archive.tar"},
    extension = {".profile", ""},
    normalize = {"x/../../dir//./a", "../dir/a"},
})
assert(paths.parent("/a") == "/" and paths.parent("a") == ".")
assert(paths.normalize("/../") == "/" and paths.normalize("a/..") == ".")

local urls = check("urls", {
    encode = {"a/b + ~é", "a%2Fb%20%2B%20~%C3%A9"},
    decode = {"a+b%20%C3%A9", "a+b é"},
    clean = {"https://example.org/?UTM_term=b&x=2&fbclid=1#ref", "https://example.org/?x=2#ref"},
    base = {"https://example.org/p#?k", "https://example.org/p"},
    parameters = {"https://example.org/?k=one+two&k=x%26y#ref", "k = one two\nk = x&y"},
})
assert(urls.clean("a?utm_x=1#q") == "a#q")
assert(not pcall(urls.decode, "%FF"))

local unicode = check("unicode", {
    codepoints = {"A🚀", "U+0041 U+1F680"},
    from_codepoints = {"41 u+1f680", "A🚀"},
    bytes = {"A🚀", "41 F0 9F 9A 80"},
    from_bytes = {"41 f09f9a80", "A🚀"},
    utf16 = {"A🚀", "\\u0041\\uD83D\\uDE80"},
})
for _, token in ipairs({"U+D800", "110000", "1.2", "U+"}) do
    assert(not pcall(unicode.from_codepoints, token))
end
assert(not pcall(unicode.from_bytes, "8"))
assert(not pcall(unicode.from_bytes, "ff"))

check("counts", {
    words = {" \tHi\r\nthe world", "3"},
    characters = {"é🚀", "2"},
    bytes = {"é🚀", "6"},
    lines = {"one\r\n\r\nthree\rfour\n", "4"},
    frequency = {"b c c A", "2  c\n1  a\n1  b"},
})
