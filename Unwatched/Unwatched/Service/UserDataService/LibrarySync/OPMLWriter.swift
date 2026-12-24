//
//  OPMLWriter.swift
//  Unwatched
//

import Foundation

enum OPMLWriter {
    static func data(for feeds: [(title: String, link: URL?)]) -> Data {
        let outlines = feeds
            .compactMap { feed -> String? in
                guard let xmlUrl = feed.link.map({ escaped($0.absoluteString) }) else { return nil }
                let title = escaped(feed.title)
                return "    <outline text=\"\(title)\" title=\"\(title)\" type=\"rss\" xmlUrl=\"\(xmlUrl)\"/>"
            }
            .joined(separator: "\n")
        let opml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <opml version="1.1">
              <head><title>Subscriptions</title></head>
              <body>
            \(outlines)
              </body>
            </opml>
            """
        return Data(opml.utf8)
    }

    private static func escaped(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
