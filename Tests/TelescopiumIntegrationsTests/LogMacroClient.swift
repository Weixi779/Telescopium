//
//  LogMacroClient.swift
//  TelescopiumIntegrationsTests
//
//  Created by weixi on 2026/12/02.
//  Copyright © 2026 Telescopium.
//

import Telescopium

// Compile-only regression for caller-side macro expansion with this file's single import.
private func logBufferReady() {
    let logger = Logger()
    logger.debug("buffer ready")
}
