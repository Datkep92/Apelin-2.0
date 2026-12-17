import Foundation
import TreeSitter
import TreeSitterC
import TreeSitterObjC
import TreeSitterSwift

// FORK-PERSONALISATION: tìm mã theo ký hiệu bằng tree-sitter (owner, 2026-12-18)

/// The declarations of one source file, read by a parser: what each is, what
/// it is called and the lines it covers. Locals inside a body are not listed.
enum SymbolOutline {
    struct Symbol: Encodable, Equatable {
        var path: String
        var line: Int
        var endLine: Int
        var kind: String
        var name: String
        /// The declaration's first line.
        var text: String
    }

    static let extensions: Set<String> = ["swift", "m", "mm", "h", "c", "cc", "cpp", "hpp"]

    /// The most symbols one file answers, so a generated file cannot flood.
    static let maximumPerFile = 2000

    private static let declarations: Set<String> = [
        // Swift
        "class_declaration", "protocol_declaration", "function_declaration", "protocol_function_declaration",
        "init_declaration", "property_declaration", "protocol_property_declaration", "typealias_declaration",
        "enum_entry", "subscript_declaration",
        // C and Objective-C
        "function_definition", "struct_specifier", "enum_specifier", "union_specifier", "type_definition",
        "preproc_def", "preproc_function_def", "class_interface", "class_implementation",
        "method_declaration", "method_definition",
    ]

    /// Nothing inside these is a member of anything.
    private static let bodies: Set<String> = ["function_body", "compound_statement", "computed_property", "lambda_literal"]

    /// The symbols of `source`, in file order; empty for a kind no grammar
    /// here reads. C++ is read as Objective-C, so only its C part is sure.
    static func symbols(in source: Data, path: String) -> [Symbol] {
        let pathExtension = (path as NSString).pathExtension.lowercased()
        guard extensions.contains(pathExtension), let parser = ts_parser_new() else { return [] }
        defer { ts_parser_delete(parser) }
        let language = switch pathExtension {
        case "swift": tree_sitter_swift()
        case "c": tree_sitter_c()
        default: tree_sitter_objc()
        }
        guard ts_parser_set_language(parser, language) else { return [] }
        let bytes = [UInt8](source)
        let tree = bytes.withUnsafeBufferPointer { buffer in
            buffer.withMemoryRebound(to: CChar.self) { text in
                ts_parser_parse_string(parser, nil, text.baseAddress, UInt32(text.count))
            }
        }
        guard let tree else { return [] }
        defer { ts_tree_delete(tree) }

        var found: [Symbol] = []
        // Depth first without recursion: a deeply nested file must not
        // overflow a worker's stack.
        var stack = [ts_tree_root_node(tree)]
        while let node = stack.popLast(), found.count < maximumPerFile {
            let kind = self.kind(of: node)
            if declarations.contains(kind), let entry = declaration(node, kind: kind, bytes: bytes, path: path) {
                found.append(entry)
            }
            if bodies.contains(kind) {
                continue
            }
            var index = ts_node_named_child_count(node)
            while index > 0 {
                index -= 1
                stack.append(ts_node_named_child(node, index))
            }
        }
        return found
    }

    private static func kind(of node: TSNode) -> String {
        ts_node_type(node).map { String(cString: $0) } ?? ""
    }

    private static func field(_ node: TSNode, _ name: String) -> TSNode? {
        let child = ts_node_child_by_field_name(node, name, UInt32(name.utf8.count))
        return ts_node_is_null(child) ? nil : child
    }

    private static func text(_ node: TSNode, _ bytes: [UInt8]) -> String {
        let start = Int(ts_node_start_byte(node))
        let end = min(Int(ts_node_end_byte(node)), bytes.count)
        return start < end ? String(decoding: bytes[start ..< end], as: UTF8.self) : ""
    }

    /// The identifier a declaration introduces: its `name`, else the end of
    /// its declarator chain, else its first identifier.
    private static func identifier(_ node: TSNode, _ bytes: [UInt8]) -> String? {
        if let named = field(node, "name") {
            return text(named, bytes)
        }
        if var declarator = field(node, "declarator") {
            while let inner = field(declarator, "declarator") {
                declarator = inner
            }
            return text(declarator, bytes)
        }
        for index in 0 ..< ts_node_named_child_count(node) {
            let child = ts_node_named_child(node, index)
            if kind(of: child).hasSuffix("identifier") {
                return text(child, bytes)
            }
        }
        return nil
    }

    private static func declaration(_ node: TSNode, kind: String, bytes: [UInt8], path: String) -> Symbol? {
        // `struct Foo x;` names a type, it does not declare one.
        if kind.hasSuffix("_specifier"), field(node, "body") == nil {
            return nil
        }
        guard let name = identifier(node, bytes), !name.isEmpty else { return nil }
        let header = text(node, bytes).prefix(while: { $0 != "\n" }).trimmingCharacters(in: .whitespaces)
        return Symbol(
            path: path,
            line: Int(ts_node_start_point(node).row) + 1,
            endLine: Int(ts_node_end_point(node).row) + 1,
            kind: kind,
            name: name,
            text: String(header.prefix(200)),
        )
    }
}
