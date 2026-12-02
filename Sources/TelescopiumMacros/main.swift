//
//  main.swift
//  TelescopiumMacros
//
//  Created by weixi on 2026/12/01.
//  Copyright © 2026 Telescopium.
//

import SwiftCompilerPlugin
import SwiftSyntaxMacros

private struct TelescopiumPlugin: CompilerPlugin {
    let providingMacros: [Macro.Type] = [LogSiteMacro.self]
}

try TelescopiumPlugin.main()
