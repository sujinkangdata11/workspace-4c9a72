import Foundation

struct CoverDesign: Codable, Equatable, Sendable {
    var fontName = DesignLibrary.defaultFont.name
    var fontFile = DesignLibrary.defaultFont.file
    var titleImage = ""
    var boxStyle = "scallop"
    var backgroundStyle = "paper"
    var backgroundImage = ""
    var fontScale = 1.0
    var showDetails = true
}

struct CoverPlacement: Codable, Equatable, Identifiable, Sendable {
    var filename: String
    var x: Double
    var y: Double
    var scale: Double
    var rotation: Double
    var visible = true
    var id: String { filename }
}

struct StudioSettings: Codable, Sendable {
    var title = "My Clipart Collection"
    var coverTitle = "+50 illust clipart"
    var coverLayout: [CoverPlacement]?
    var coverDesign = CoverDesign()
    var detailPages: [DetailPage]?
    var width = 3000
    var padding = 0.05
    var removeBackground = true
    var preserveAlpha = true
    var landscape = true
    var perPage = 12
    var shop = ""
    var license = "Personal use only"
    var allowed = "Use in your personal projects\nCreate personal cards, gifts and decorations"
    var prohibited = "Do not resell or share the original files\nDo not sell as standalone clipart\nDo not claim the original artwork as your own"
    var palette = "rose"
    var style = ""
    var keywords = ""
    var customListingTitle = ""
    var createVideo = true
    var createMockups = true
    var downloadURL = ""

    init() {}
    enum CodingKeys: String, CodingKey {
        case title, coverTitle, coverLayout, coverDesign, detailPages, width, padding, removeBackground, preserveAlpha, landscape, perPage, shop, license, allowed, prohibited
        case palette, style, keywords, customListingTitle, createVideo, createMockups, downloadURL
    }
    // Old project manifests remain usable after adding sales-media options.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? title
        coverTitle = try c.decodeIfPresent(String.self, forKey: .coverTitle) ?? coverTitle
        coverLayout = try c.decodeIfPresent([CoverPlacement].self, forKey: .coverLayout)
        if let saved = try c.decodeIfPresent(CoverDesign.self, forKey: .coverDesign) { coverDesign = saved }
        else { coverDesign.boxStyle = "classic"; coverDesign.backgroundStyle = "stripes" }
        detailPages = try c.decodeIfPresent([DetailPage].self, forKey: .detailPages)
        width = try c.decodeIfPresent(Int.self, forKey: .width) ?? width
        padding = try c.decodeIfPresent(Double.self, forKey: .padding) ?? padding
        removeBackground = try c.decodeIfPresent(Bool.self, forKey: .removeBackground) ?? removeBackground
        preserveAlpha = try c.decodeIfPresent(Bool.self, forKey: .preserveAlpha) ?? preserveAlpha
        landscape = try c.decodeIfPresent(Bool.self, forKey: .landscape) ?? landscape
        perPage = try c.decodeIfPresent(Int.self, forKey: .perPage) ?? perPage
        shop = try c.decodeIfPresent(String.self, forKey: .shop) ?? shop
        license = try c.decodeIfPresent(String.self, forKey: .license) ?? license
        allowed = try c.decodeIfPresent(String.self, forKey: .allowed) ?? allowed
        prohibited = try c.decodeIfPresent(String.self, forKey: .prohibited) ?? prohibited
        palette = try c.decodeIfPresent(String.self, forKey: .palette) ?? palette
        style = try c.decodeIfPresent(String.self, forKey: .style) ?? style
        keywords = try c.decodeIfPresent(String.self, forKey: .keywords) ?? keywords
        customListingTitle = try c.decodeIfPresent(String.self, forKey: .customListingTitle) ?? customListingTitle
        createVideo = try c.decodeIfPresent(Bool.self, forKey: .createVideo) ?? createVideo
        createMockups = try c.decodeIfPresent(Bool.self, forKey: .createMockups) ?? createMockups
        downloadURL = try c.decodeIfPresent(String.self, forKey: .downloadURL) ?? downloadURL
    }
    func listingTitle(count: Int) -> String {
        let manual = customListingTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !manual.isEmpty { return String(manual.prefix(140)) }
        var parts = ["\(title.trimmingCharacters(in: .whitespacesAndNewlines)) Clipart Bundle"]
        if !style.isEmpty { parts.append(style) }
        if !keywords.isEmpty { parts.append(keywords) }
        parts.append("\(count) PNG Files")
        if removeBackground { parts.append("Transparent Background") }
        if license == "Commercial use allowed" { parts.append("Commercial Use") }
        var output = parts.joined(separator: ", ")
        while output.count > 140 && parts.count > 2 {
            parts.remove(at: parts.count - 2)
            output = parts.joined(separator: ", ")
        }
        return String(output.prefix(140))
    }
}
