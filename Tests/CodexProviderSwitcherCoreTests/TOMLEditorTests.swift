import Testing
@testable import CodexProviderSwitcherCore

@Suite("TOML parser")
struct TOMLParserTests {
    @Test func parsesScalarsTablesAndArrays() throws {
        let doc = try TOMLDocument("""
        # comment
        a = "x" # trailing
        b = 1_000
        c = 3.5e2
        d = true
        e = 1979-05-27 07:32:00Z
        f = [1, 2,
          3, # inner comment
        ]
        g = { h = 'lit', i.j = 2 }
        k = \"\"\"
        multi \\
          line\"\"\"
        [t."quoted key".sub]
        x = 0x10
        [[arr]]
        n = 1
        [[arr]]
        n = 2
        """)
        #expect(doc.value(at: ["a"]) == .string("x"))
        #expect(doc.value(at: ["b"]) == .integer(1000))
        #expect(doc.value(at: ["c"]) == .float(350))
        #expect(doc.value(at: ["d"]) == .boolean(true))
        #expect(doc.value(at: ["e"]) == .datetime("1979-05-27 07:32:00Z"))
        #expect(doc.value(at: ["f"]) == .array([.integer(1), .integer(2), .integer(3)]))
        #expect(doc.value(at: ["g", "h"]) == .string("lit"))
        #expect(doc.value(at: ["g", "i", "j"]) == .integer(2))
        #expect(doc.value(at: ["k"]) == .string("multi line"))
        #expect(doc.tableOrigins[["t"]] == .implicit)
        #expect(doc.tableOrigins[["t", "quoted key", "sub"]] == .header)
        #expect(doc.tableOrigins[["g"]] == .inline)
        #expect(doc.tableOrigins[["arr"]] == .arrayElement)
        #expect(doc.value(at: ["arr"]) == .array([.table(table(["n": .integer(1)])), .table(table(["n": .integer(2)]))]))
    }

    @Test(arguments: [
        "a = 1\na = 2",
        "[t]\n[t]",
        "a = \"unterminated",
        "a.b = 1\n[a.b]",
        "a = 1 b = 2",
        "a = 01",
        "a = 1__0",
        "[t]\nx = 1\n[t.x]",
        "a = { b = 1 }\n[a]",
        "= 1",
    ])
    func rejectsInvalidDocuments(_ text: String) {
        #expect(throws: TOMLParseError.self) { try TOMLDocument(text) }
    }

    @Test func roundTripsTextExactly() throws {
        let text = "# keep me\r\nmodel = \"a\"   # note\r\n\r\n[x]\r\ny = [ 1 ,2 ]\r\n"
        #expect(try TOMLDocument(text).text == text)
    }

    private func table(_ values: KeyValuePairs<String, TOMLValue>) -> TOMLTable {
        var t = TOMLTable()
        for (k, v) in values { t.set(k, v) }
        return t
    }
}

@Suite("TOML editor")
struct TOMLEditorTests {
    @Test func replacesValueKeepingCommentsAndLayout() throws {
        var editor = try TOMLEditor(text: """
        # header comment
        model = "gpt-5.5"   # trailing comment
        model_provider = "openai"

        [mcp_servers.x]
        command = "y"

        """)
        try editor.set(["model"], string: "global.openai.gpt-6-sol")
        #expect(editor.text == """
        # header comment
        model = "global.openai.gpt-6-sol"   # trailing comment
        model_provider = "openai"

        [mcp_servers.x]
        command = "y"

        """)
    }

    @Test func removesOnlyTheTargetLine() throws {
        var editor = try TOMLEditor(text: "a = 1\nmodel = \"x\" # gone\nb = 2\n")
        try editor.remove(["model"])
        #expect(editor.text == "a = 1\nb = 2\n")
        // Removing a missing key is a no-op.
        try editor.remove(["model"])
        #expect(editor.text == "a = 1\nb = 2\n")
    }

    @Test func insertsRootKeyBeforeFirstTable() throws {
        var editor = try TOMLEditor(text: "a = 1\n\n# about t\n[t]\nx = 1\n")
        try editor.set(["web_search"], string: "disabled")
        #expect(editor.text == "a = 1\nweb_search = \"disabled\"\n\n# about t\n[t]\nx = 1\n")
    }

    @Test func insertsRootKeyIntoDocumentWithoutRootKeys() throws {
        var editor = try TOMLEditor(text: "# top\n\n# about t\n[t]\nx = 1\n")
        try editor.set(["model_provider"], string: "openai")
        #expect(editor.text == "# top\n\nmodel_provider = \"openai\"\n# about t\n[t]\nx = 1\n")
    }

    @Test func insertsIntoExistingHeaderSection() throws {
        var editor = try TOMLEditor(text: "[features]\njs_repl = false\n\n[other]\nk = 1\n")
        try editor.set(["features", "fast_mode"], rawValue: "true")
        #expect(editor.text == "[features]\njs_repl = false\nfast_mode = true\n\n[other]\nk = 1\n")
    }

    @Test func appendsNewTableWhenMissing() throws {
        var editor = try TOMLEditor(text: "model = \"x\"\n")
        try editor.set(["model_providers", "amazon-bedrock-runtime", "aws", "profile"], string: "dev")
        try editor.set(["model_providers", "amazon-bedrock-runtime", "aws", "region"], string: "us-west-2")
        #expect(editor.text == """
        model = "x"

        [model_providers.amazon-bedrock-runtime.aws]
        profile = "dev"
        region = "us-west-2"

        """)
    }

    @Test func extendsDottedTablesInTheirOwnSection() throws {
        var editor = try TOMLEditor(text: "features.js_repl = false\n\n[t]\nx = 1\n")
        try editor.set(["features", "fast_mode"], rawValue: "true")
        #expect(editor.text == "features.js_repl = false\nfeatures.fast_mode = true\n\n[t]\nx = 1\n")
    }

    @Test func refusesToEditInlineTables() throws {
        var editor = try TOMLEditor(text: "features = { fast_mode = true }\n")
        #expect(throws: TOMLEditError.self) { try editor.set(["features", "fast_mode"], rawValue: "false") }
        #expect(throws: TOMLEditError.self) { try editor.remove(["features", "fast_mode"]) }
        #expect(throws: TOMLEditError.self) { try editor.set(["features", "other"], rawValue: "false") }
    }

    @Test func refusesInvalidRawValues() throws {
        var editor = try TOMLEditor(text: "")
        #expect(throws: TOMLEditError.self) { try editor.set(["a"], rawValue: "not valid") }
        #expect(throws: TOMLEditError.self) { try editor.set(["a"], rawValue: "1\nb = 2") }
    }

    @Test func handlesEmptyDocumentAndMissingTrailingNewline() throws {
        var empty = try TOMLEditor(text: "")
        try empty.set(["model_provider"], string: "openai")
        #expect(empty.text == "model_provider = \"openai\"\n")

        var noNewline = try TOMLEditor(text: "[t]\nx = 1")
        try noNewline.set(["t", "y"], rawValue: "2")
        #expect(noNewline.text == "[t]\nx = 1\ny = 2\n")
    }

    @Test func preservesCRLF() throws {
        var editor = try TOMLEditor(text: "a = 1\r\n[t]\r\nx = 1\r\n")
        try editor.set(["b"], rawValue: "2")
        #expect(editor.text == "a = 1\r\nb = 2\r\n[t]\r\nx = 1\r\n")
    }

    @Test func serializesValuesForSnapshots() throws {
        let doc = try TOMLDocument("a = \"q\\\"x\"\nb = [1, 'y']\nc = { d = 1.0 }\n")
        #expect(doc.value(at: ["a"])?.tomlRepresentation == "\"q\\\"x\"")
        #expect(doc.value(at: ["b"])?.tomlRepresentation == "[1, \"y\"]")
        #expect(doc.value(at: ["c"])?.tomlRepresentation == "{ d = 1.0 }")
    }
}
