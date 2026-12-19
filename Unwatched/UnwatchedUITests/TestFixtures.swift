//
//  TestFixtures.swift
//  UnwatchedUITests
//

import Foundation

enum TestFixtures {
    static func loadFileData(for fixture: String) throws -> Data {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "TestData")
        return try Data(contentsOf: directory.appending(path: fixture))
    }
}
