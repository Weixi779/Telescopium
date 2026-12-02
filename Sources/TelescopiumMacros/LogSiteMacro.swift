//
//  LogSiteMacro.swift
//  TelescopiumMacros
//
//  Created by weixi on 2026/12/01.
//  Copyright © 2026 Telescopium.
//

import SwiftSyntax
import SwiftSyntaxMacros

struct LogSiteMacro: ExpressionMacro {
    static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext,
    ) throws -> ExprSyntax {
        guard let position = context.location(of: node, at: .afterLeadingTrivia, filePathMode: .fileID),
              let source = context.location(of: node, at: .afterLeadingTrivia, filePathMode: .filePath)
        else {
            throw MacroExpansionErrorMessage("Cannot locate the logging call site.")
        }
        return """
        ._macro(fileID: \(position.file), function: #function, line: \(position.line), column: \(position.column)) { logger, level, prefix, suffix in
            if let suffix {
                #sourceLocation(file: \(source.file), line: \(source.line))
                logger.log(level: level, "\\(prefix, privacy: .public)\\(suffix, privacy: .private)")
                #sourceLocation()
            } else {
                #sourceLocation(file: \(source.file), line: \(source.line))
                logger.log(level: level, "\\(prefix, privacy: .public)")
                #sourceLocation()
            }
        }
        """
    }
}
